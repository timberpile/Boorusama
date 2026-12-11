import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:booru_clients/pixiv.dart';
import 'package:boorusama/boorus/danbooru/posts/details/src/artist_avatar.dart';
import 'package:boorusama/boorus/pixiv/auth/auth_interceptor.dart';
import 'package:boorusama/boorus/pixiv/client_provider.dart';
import 'package:boorusama/boorus/pixiv/public_artist_avatar.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/cache/hive_persistent_cache_store.dart';
import 'package:boorusama/core/cache/persistent/providers.dart';
import 'package:boorusama/core/cache/persistent_cache_store.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../core/posts/details/progressive_image_test_utils.dart';
import '../support/fakes/memory_repositories.dart';

const _source = 'https://www.pixiv.net/en/artworks/42';
const _artworkPath = '/ajax/illust/42';
const _userPath = '/ajax/user/71';
const avatarUrl = 'https://i.pximg.net/user-profile/fixture-small.png';
const _largeUrl = 'https://i.pximg.net/user-profile/fixture-large.png';
const _authUrl = 'https://i.pximg.net/user-profile/fixture-auth.png';
const _runPublicProbe = bool.fromEnvironment('PIXIV_AVATAR_PUBLIC_PROBE');

void main() {
  if (_runPublicProbe) {
    _PublicProbeBinding();
  } else {
    TestWidgetsFlutterBinding.ensureInitialized();
  }

  test('public resolution wins even with a configured client', () async {
    final fixture = AvatarFixture();
    final config = _profile(1);
    final container = fixture.container(profiles: [config]);

    expect(
      await container.read(danbooruArtistAvatarsProvider).resolve('a', _source),
      targetPng,
    );
    expect(fixture.paths, [_artworkPath, _userPath, Uri.parse(_largeUrl).path]);
    expect(fixture.authProfiles, isEmpty);
    expect(fixture.store.keys.single, 'danbooru-pixiv-artist-avatar:a');
    expect(jsonDecode(fixture.store.get(fixture.store.keys.single)!), {
      'url': _largeUrl,
      'userId': 71,
      'large': true,
    });
  });

  test(
    'released cache store and existing image cache survive cold reopen',
    () async {
      final root = await Directory.systemTemp.createTemp('issue-194-');
      addTearDown(() => root.delete(recursive: true));
      Hive.init(root.path);
      var box = await Hive.openBox<String>('app_cache');
      final firstCache = DefaultImageCacheManager(
        cacheRootPathProvider: () => root.path,
      );
      try {
        await box.put('released-key', 'released-value');
        final fixture = AvatarFixture(
          store: HivePersistentCacheStore(box),
          images: firstCache,
        );
        expect(await fixture.service.resolve('a', _source), targetPng);
        expect(fixture.paths, hasLength(3));
      } finally {
        await firstCache.dispose();
        await box.close();
      }

      box = await Hive.openBox<String>('app_cache');
      final nextCache = DefaultImageCacheManager(
        cacheRootPathProvider: () => root.path,
      );
      try {
        final restarted = AvatarFixture(
          store: HivePersistentCacheStore(box),
          images: nextCache,
        );
        expect(await restarted.service.resolve('a', null), targetPng);
        expect(
          await restarted.service.resolve('a', 'https://another.test/post'),
          targetPng,
        );
        expect(await restarted.service.resolve('second_artist', null), isNull);
        expect(box.get('released-key'), 'released-value');
        expect(restarted.paths, isEmpty);
      } finally {
        await nextCache.dispose();
        await box.close();
      }
    },
  );

  test('deduplicates the same artist and runs at most two lookups', () async {
    final gate = Completer<void>();
    final twoStarted = Completer<void>();
    var running = 0;
    var peak = 0;
    final fixture = AvatarFixture(
      response: (request) async {
        if (request.uri.path.startsWith('/ajax/illust/')) {
          running++;
          if (running > peak) peak = running;
          if (running == 2 && !twoStarted.isCompleted) twoStarted.complete();
          await gate.future;
          running--;
        }
        return avatarResponse(request);
      },
    );
    final first = fixture.service.resolve('a', _source);
    final concurrent = fixture.service.resolve('a', _source);
    final noSource = fixture.service.resolve('a', null);
    final second = fixture.service.resolve('b', _source);
    final queued = fixture.service.resolve('c', _source);
    await twoStarted.future.timeout(const Duration(seconds: 5));
    expect(fixture.paths, [_artworkPath, _artworkPath]);
    gate.complete();
    expect(
      await Future.wait([first, concurrent, noSource, second, queued]),
      everyElement(targetPng),
    );
    expect(peak, 2);
    expect(fixture.paths.where((path) => path == _artworkPath), hasLength(3));
  });

  test(
    'missing or invalid sources do not prevent a later valid lookup',
    () async {
      final fixture = AvatarFixture();
      for (final source in [
        null,
        'https://pixiv.net.example.test/artworks/42',
        'https://www.pixiv.net:444/artworks/42',
        'https://www.pixiv.net/member_illust.php?illust_id=42&illust_id=43',
        'https://www.pixiv.net/users/71',
        'https://elsewhere.test/ https://www.pixiv.net/artworks/42',
      ]) {
        expect(
          await fixture.service.resolve('a', source),
          isNull,
          reason: source,
        );
      }
      expect(fixture.paths, isEmpty);
      expect(await fixture.service.resolve('a', _source), targetPng);
    },
  );

  test(
    'failed first artwork does not mask a concurrent valid source',
    () async {
      final fixture = AvatarFixture(
        response: (request) {
          if (request.uri.path == '/ajax/illust/41') return _status(404);
          return avatarResponse(request);
        },
      );
      final first = fixture.service.resolve(
        'a',
        'https://www.pixiv.net/artworks/41',
      );
      final next = fixture.service.resolve('a', _source);
      expect(await first, isNull);
      expect(await next, targetPng);
    },
  );

  test(
    'rejects CDN substitutes and redirects without following Location',
    () async {
      final fixture = AvatarFixture(
        response: (request) {
          if (request.uri.path == _userPath) {
            return _json({
              'image': 'https://i.pximg.net.example.test/user-profile/a.png',
              'imageBig': _largeUrl,
            });
          }
          if (request.uri.toString() == _largeUrl) {
            return _status(
              302,
              headers: {
                'location': ['https://other.test/avatar.png'],
              },
            );
          }
          return avatarResponse(request);
        },
      );
      expect(await fixture.service.resolve('a', _source), isNull);
      expect(fixture.paths, [
        _artworkPath,
        _userPath,
        Uri.parse(_largeUrl).path,
      ]);
      expect(fixture.store.keys, isEmpty);
      for (final bad in [
        'http://i.pximg.net/user-profile/a.png',
        'https://i.pximg.net:444/user-profile/a.png',
        'https://username@i.pximg.net/user-profile/a.png',
        'https://s.pximg.net/common/images/no_profile.png',
        'https://i.pximg.net/img-original/img/some-artwork.png',
      ]) {
        expect(pixivArtistAvatarUri(bad), isNull);
      }
    },
  );

  test(
    'keeps the verified small image when the larger image is invalid',
    () async {
      final fixture = AvatarFixture(
        response: (request) => request.uri.toString() == _largeUrl
            ? _status(200)
            : avatarResponse(request),
      );
      expect(await fixture.service.resolve('a', _source), portraitPng);
      expect(fixture.paths, [
        _artworkPath,
        _userPath,
        Uri.parse(_largeUrl).path,
        Uri.parse(avatarUrl).path,
      ]);
    },
  );

  test(
    'cold small fallback shares its cooldown with the source-free page',
    () async {
      var now = DateTime.utc(2026, 12, 11);
      var largeAvailable = false;
      final largePath = Uri.parse(_largeUrl).path;
      final fixture = AvatarFixture(
        response: (request) =>
            request.uri.toString() == _largeUrl && !largeAvailable
            ? _status(404)
            : avatarResponse(request),
      );
      await withClock(Clock(() => now), () async {
        expect(await fixture.service.resolve('a', _source), portraitPng);
        final cold = [
          _artworkPath,
          _userPath,
          largePath,
          Uri.parse(avatarUrl).path,
        ];
        expect(fixture.paths, cold);

        // ArtistIdentity opens without an artwork source and paints the warm cache.
        expect(await fixture.service.resolve('a', null), portraitPng);
        expect(fixture.paths, cold);
        now = now.add(const Duration(seconds: 59));
        largeAvailable = true;
        expect(await fixture.service.resolve('a', null), portraitPng);
        expect(fixture.paths, cold);

        now = now.add(const Duration(seconds: 1));
        expect(await fixture.service.resolve('a', null), targetPng);
        expect(fixture.paths, [...cold, _userPath, largePath]);
      });
    },
  );

  for (final hasCurrentJoiner in [false, true]) {
    test(
      'direct avatar admission after navigation with active joiner=$hasCurrentJoiner',
      () async {
        final started = Completer<void>();
        final metadata = Completer<ResponseBody>();
        final fixture = AvatarFixture(
          response: (request) {
            if (request.uri.path != _artworkPath) {
              return avatarResponse(request);
            }
            started.complete();
            return metadata.future;
          },
          authResponse: (_) => _authArtwork(),
        );
        final container = fixture.container(profiles: [_profile(1)]);
        final subscription = container.listen(
          danbooruArtistAvatarProvider((
            site: 'danbooru.donmai.us',
            artist: 'a',
            source: _source,
          )),
          (_, _) {},
        );
        await started.future.timeout(const Duration(seconds: 5));
        final service = container.read(danbooruArtistAvatarsProvider);
        final result = service.resolve(
          'a',
          hasCurrentJoiner ? 'https://www.pixiv.net/artworks/42' : null,
        );
        subscription.close();
        metadata.complete(_status(404));

        if (hasCurrentJoiner) {
          expect(await result, targetPng);
          expect(fixture.authProfiles, hasLength(1));
          expect(fixture.paths, [
            _artworkPath,
            _userPath,
            Uri.parse(_largeUrl).path,
          ]);
        } else {
          expect(await result, isNull);
          expect(fixture.authProfiles, isEmpty);
          expect(fixture.paths, [_artworkPath]);
          expect(fixture.store.keys, isEmpty);
        }
      },
    );
  }

  test('CDN failure falls back to one configured Pixiv account', () async {
    final fixture = AvatarFixture(
      response: (request) =>
          request.uri.toString() == avatarUrl ||
              request.uri.toString() == _largeUrl
          ? _status(404)
          : avatarResponse(request),
      authResponse: (request) => _authArtwork(),
    );
    final config = _profile(1);
    final container = fixture.container(profiles: [config, _profile(2)]);
    expect(
      await container.read(danbooruArtistAvatarsProvider).resolve('a', _source),
      portraitPng,
    );
    expect(fixture.authProfiles, [config.auth]);
    expect(fixture.paths, [
      _artworkPath,
      _userPath,
      Uri.parse(_largeUrl).path,
      Uri.parse(avatarUrl).path,
      Uri.parse(_authUrl).path,
    ]);
  });

  test(
    'legacy cache upgrades with the saved creator and never crosses sites',
    () async {
      final fixture = AvatarFixture();
      await seedLegacyAvatar(fixture, 'a', portraitPng);
      expect(
        await fixture.service.cached('a', site: 'danbooru.donmai.us'),
        portraitPng,
      );
      expect(
        await fixture.service.resolve('a', null, site: 'other.example'),
        isNull,
      );
      expect(await fixture.service.resolve('different_artist', null), isNull);
      final results = await Future.wait([
        fixture.service.resolve('a', null),
        fixture.service.resolve('a', _source),
      ]);
      expect(results, everyElement(targetPng));
      expect(fixture.paths, [_userPath, Uri.parse(_largeUrl).path]);
      expect(await fixture.service.resolve('a', null), targetPng);
      expect(fixture.paths, hasLength(2));
    },
  );

  test('failed legacy upgrade retains cached bytes and backs off', () async {
    final fixture = AvatarFixture(
      response: (request) => request.uri.toString() == _largeUrl
          ? _status(404)
          : avatarResponse(request),
    );
    await seedLegacyAvatar(fixture, 'a', portraitPng);
    expect(await fixture.service.resolve('a', null), portraitPng);
    expect(await fixture.service.resolve('a', _source), portraitPng);
    expect(fixture.paths, [_userPath, Uri.parse(_largeUrl).path]);
    expect(
      jsonDecode(fixture.store.get(fixture.store.keys.single)!)['url'],
      avatarUrl,
    );
  });

  test(
    'auth creator ID can find large public image before app API medium',
    () async {
      final fixture = AvatarFixture(
        response: (request) => request.uri.path == _artworkPath
            ? _status(404)
            : avatarResponse(request),
        authResponse: (_) => _authArtwork(),
      );
      final config = _profile(1);
      final container = fixture.container(profiles: [config]);
      expect(
        await container
            .read(danbooruArtistAvatarsProvider)
            .resolve('a', _source),
        targetPng,
      );
      expect(fixture.authProfiles, [config.auth]);
      expect(fixture.paths, [
        _artworkPath,
        _userPath,
        Uri.parse(_largeUrl).path,
      ]);
    },
  );

  test(
    'malformed public metadata falls back but removed profiles cannot win',
    () async {
      final authStarted = Completer<void>();
      final response = Completer<ResponseBody>();
      final fixture = AvatarFixture(
        response: (_) => _json({'userId': 'bad-id'}),
        authResponse: (request) {
          authStarted.complete();
          return response.future;
        },
      );
      final notifier = _Profiles([_profile(1)]);
      final container = fixture.container(notifier: notifier);
      final bytes = container
          .read(danbooruArtistAvatarsProvider)
          .resolve('a', _source);
      await authStarted.future.timeout(const Duration(seconds: 5));
      notifier.replace([_profile(2)]);
      response.complete(_authArtwork());
      expect(await bytes, isNull);
      expect(fixture.authProfiles, [_profile(1).auth]);
      expect(fixture.paths, [_artworkPath]);
      expect(fixture.store.length, 0);
    },
  );

  test('public denial and authenticated denial leave no association', () async {
    final fixture = AvatarFixture(
      response: (_) => _status(403),
      authResponse: (_) => _status(403),
    );
    final container = fixture.container(profiles: [_profile(1)]);
    expect(
      await container.read(danbooruArtistAvatarsProvider).resolve('a', _source),
      isNull,
    );
    expect(fixture.authProfiles, hasLength(1));
    expect(fixture.store.length, 0);
  });

  test(
    'artist failure expires and 429 cools down the entire public host',
    () async {
      var now = DateTime.utc(2026, 12, 8);
      var denied = true;
      final fixture = AvatarFixture(
        response: (request) => denied
            ? _status(
                429,
                headers: {
                  'retry-after': ['120'],
                },
              )
            : avatarResponse(request),
      );
      await withClock(Clock(() => now), () async {
        expect(await fixture.service.resolve('a', _source), isNull);
        expect(await fixture.service.resolve('a', _source), isNull);
        expect(await fixture.service.resolve('b', _source), isNull);
        expect(fixture.paths, [_artworkPath]);
        now = now.add(const Duration(seconds: 61));
        expect(await fixture.service.resolve('a', _source), isNull);
        expect(fixture.paths, [_artworkPath]);
        denied = false;
        now = now.add(const Duration(seconds: 61));
        expect(await fixture.service.resolve('a', _source), targetPng);
      });
    },
  );

  test(
    'expired optional session stays silent and a foreground caller can prompt',
    () async {
      final dio = Dio(
        BaseOptions(baseUrl: kPixivApiBaseUrl, followRedirects: false),
      );
      addTearDown(() => dio.close(force: true));
      dio.httpClientAdapter = _Adapter((_) => _status(401));
      var prompts = 0;
      var refreshes = 0;
      dio.interceptors.add(
        PixivAuthInterceptor(
          refreshToken: 'fixture-only',
          refresher: (_) {
            refreshes++;
            return Future.error(const PixivAuthException('fixture expired'));
          },
          onAuthFailed: () => prompts++,
        )..attach(dio),
      );
      Future<void> request() => dio.get<void>('/v1/illust/detail');

      await expectLater(
        withoutPixivLoginPrompt(request),
        throwsA(isA<DioException>()),
      );
      expect(prompts, 0);
      await expectLater(request(), throwsA(isA<DioException>()));
      await expectLater(request(), throwsA(isA<DioException>()));
      expect(prompts, 1);
      expect(refreshes, 1);
    },
  );

  if (_runPublicProbe) {
    test('public Pixiv artwork to decoded avatar probe', () async {
      final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 8)));
      addTearDown(() => dio.close(force: true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            // Record statuses only. The public probe prints no profile or media URL.
            final uri = response.requestOptions.uri;
            final step = uri.host == 'i.pximg.net'
                ? 'avatar-CDN'
                : uri.path.startsWith('/ajax/illust/')
                ? 'artwork'
                : 'creator';
            // ignore: avoid_print
            print('probe $step status=${response.statusCode}');
            handler.next(response);
          },
          onError: (error, handler) {
            // ignore: avoid_print
            print('probe transport type=${error.type.name}');
            handler.next(error);
          },
        ),
      );
      final resolver = DanbooruArtistAvatars(
        associations: MemoryPersistentCacheStore(),
        images: TestImageCache({}),
        web: PixivPublicArtistAvatar(dio),
        authenticated: (_, _) =>
            throw StateError('The public probe must stay anonymous'),
      );
      expect(
        await resolver.resolve(
          'public_probe',
          'https://www.pixiv.net/artworks/100412238',
        ),
        isNotNull,
        reason: 'artwork JSON, matched creator JSON, CDN, and Flutter codec',
      );
    });
  }
}

class _PublicProbeBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

class AvatarFixture {
  AvatarFixture({
    PersistentCacheStore? store,
    ImageCacheManager? images,
    FutureOr<ResponseBody> Function(RequestOptions)? response,
    this.authResponse,
  }) : store = store ?? MemoryPersistentCacheStore(),
       images = images ?? TestImageCache({}) {
    final dio = Dio()
      ..httpClientAdapter = _Adapter((request) {
        paths.add(request.uri.path);
        expect(request.uri.scheme, 'https');
        expect(['www.pixiv.net', 'i.pximg.net'], contains(request.uri.host));
        expect(request.followRedirects, isFalse);
        expect(request.headers['Referer'], kPixivImageReferer);
        expect(request.headers['Authorization'], isNull);
        expect(request.headers['Cookie'], isNull);
        return (response ?? avatarResponse)(request);
      });
    addTearDown(() => dio.close(force: true));
    web = PixivPublicArtistAvatar(dio);
    service = DanbooruArtistAvatars(
      associations: this.store,
      images: this.images,
      web: web,
      authenticated: (_, _) => Future.value(),
    );
  }

  final PersistentCacheStore store;
  final ImageCacheManager images;
  final FutureOr<ResponseBody> Function(RequestOptions)? authResponse;
  final paths = <String>[];
  final authProfiles = <BooruConfigAuth>[];
  late final PixivPublicArtistAvatar web;
  late final DanbooruArtistAvatars service;

  ProviderContainer container({
    List<BooruConfig> profiles = const [],
    BooruConfigNotifier? notifier,
  }) {
    final container = ProviderContainer(
      overrides: [
        persistentCacheStoreProvider.overrideWithValue(store),
        defaultImageCacheManagerProvider.overrideWithValue(images),
        pixivPublicArtistAvatarProvider.overrideWithValue(web),
        booruConfigProvider.overrideWith(() => notifier ?? _Profiles(profiles)),
        pixivClientProvider.overrideWith((ref, config) {
          authProfiles.add(config);
          final dio = Dio(
            BaseOptions(baseUrl: kPixivApiBaseUrl, followRedirects: false),
          )..httpClientAdapter = _Adapter(authResponse!);
          ref.onDispose(() => dio.close(force: true));
          return PixivClient(accessToken: 'fixture-bearer', dio: dio);
        }),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }
}

class _Profiles extends BooruConfigNotifier {
  _Profiles(List<BooruConfig> profiles) : super(initialConfigs: profiles);

  void replace(List<BooruConfig> profiles) => state = profiles;
}

BooruConfig _profile(int id) => BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.pixiv,
    url: 'https://www.pixiv.net',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '00000000-0000-4000-8000-00000000000$id',
  'apiKey': 'fixture-refresh-$id',
});

Future<void> seedLegacyAvatar(
  AvatarFixture fixture,
  String tag,
  Uint8List bytes,
) async {
  await fixture.store.put(
    'danbooru-pixiv-artist-avatar:$tag',
    jsonEncode({'url': avatarUrl, 'userId': 71}),
  );
  await fixture.images.saveFile(
    fixture.images.generateCacheKey('pixiv-artist-avatar:$avatarUrl'),
    bytes,
  );
}

ResponseBody avatarResponse(RequestOptions request) =>
    switch (request.uri.path) {
      _artworkPath => _json({'illustId': '42', 'userId': '71'}),
      _userPath => _json({
        'userId': '71',
        'image': avatarUrl,
        'imageBig': _largeUrl,
      }),
      _ => ResponseBody.fromBytes(
        request.uri.toString() == _largeUrl ? targetPng : portraitPng,
        200,
      ),
    };

ResponseBody _status(
  int status, {
  Map<String, List<String>> headers = const {},
}) => ResponseBody.fromString('unavailable', status, headers: headers);

ResponseBody _json(Object body) =>
    ResponseBody.fromString(jsonEncode({'error': false, 'body': body}), 200);

ResponseBody _authArtwork() => ResponseBody.fromString(
  jsonEncode({
    'illust': {
      'id': 42,
      'user': {
        'id': 71,
        'profile_image_urls': {'medium': _authUrl},
      },
    },
  }),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

class _Adapter implements HttpClientAdapter {
  const _Adapter(this.response);

  final FutureOr<ResponseBody> Function(RequestOptions) response;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => response(options);

  @override
  void close({bool force = false}) {}
}
