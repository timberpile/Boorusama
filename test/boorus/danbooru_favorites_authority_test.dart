import 'dart:async';
import 'dart:convert';

import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/src/data/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/post/src/providers.dart';
import 'package:boorusama/boorus/danbooru/users/user/providers.dart';
import 'package:boorusama/boorus/danbooru/users/user/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/cache/persistent/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/tags/configs/providers.dart';
import 'package:boorusama/core/tags/configs/src/tag_info.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes/danbooru_api_transport.dart';
import '../support/fakes/memory_repositories.dart';

const _site = 'https://favorites-origin.test';
const _otherSite = 'https://other-origin.test';
const _owner = 'fixture';
const _query = 'ordfav:$_owner';

void main() {
  test('A display fallback is never an authenticated User login', () async {
    final fixture = await _Fixture.start(warm: true);
    fixture.transport.selfName = null;
    final user = await fixture.container.read(
      danbooruCurrentUserProvider(fixture.config.auth).future,
    );
    expect(user!.name, 'User');
    expect(user.copyWith().matchesLogin('User'), isFalse);
  });
  test(
    'A cached identity for another login cannot seed an empty negative',
    () async {
      final fixture = await _Fixture.start(warm: true);
      fixture.transport.selfName = 'another';
      final notifier = fixture.container.read(
        favoritesProvider(fixture.config.auth).notifier,
      );
      await notifier.checkFavorites([51]);
      expect(fixture.status(51), isNull);
      expect(fixture.transport.favoriteRequests, isEmpty);
      fixture.transport.selfName = _owner.toUpperCase();
      final retry = fixture.container.read(
        danbooruRetryCurrentUserProvider(fixture.config.auth),
      );
      expect((await retry())?.id, 7);
      await notifier.checkFavorites([51]);
      expect(fixture.status(51), isFalse);
      expect(fixture.transport.favoriteRequests, ['GET']);
    },
  );
  for (final warm in [false, true]) {
    test(
      'proof-only failure before concurrent identity retry (warm: $warm)',
      () async {
        final fixture = await _Fixture.start(warm: warm, profileStatus: 401);
        final auth = fixture.config.auth;
        final container = fixture.container;
        final proof = container.read(danbooruFavoritesSelfProvider(auth));
        expect(await proof.verify(retryUnverified: false), isFalse);
        expect(await proof.verify(retryUnverified: false), isFalse);
        expect(fixture.transport.profileRequests, 1);
        expect(container.exists(danbooruCurrentUserProvider(auth)), isFalse);

        fixture.transport.profileStatus = 200;
        final retry = container.read(danbooruRetryCurrentUserProvider(auth));
        final users = await Future.wait([retry(), retry()]);
        expect(users.map((user) => user?.id), [7, 7]);
        expect(fixture.transport.profileRequests, warm ? 1 : 2);
        expect(
          fixture.transport.requests.where((r) => r.path == '/users/7.json'),
          hasLength(1),
        );
        expect(await proof.verify(retryUnverified: false), !warm);
        expect(await proof.verify(retryUnverified: true), isTrue);
        expect(fixture.transport.profileRequests, 2);
      },
    );
  }

  test(
    'Warm identity retry ignores a separately failed profile proof',
    () async {
      final f = await _Fixture.start(warm: true, profileStatus: 401);
      final auth = f.config.auth;
      f.transport.malformedSelf = true;
      await expectLater(
        f.container.read(danbooruUserProfileProvider(auth).future),
        throwsA(isA<DioException>()),
      );
      expect(
        await f.container.read(danbooruCurrentUserProvider(auth).future),
        isNull,
      );
      f.transport.malformedSelf = false;
      final retry = f.container.read(danbooruRetryCurrentUserProvider(auth));
      final users = await Future.wait([retry(), retry()]);
      expect(users.map((u) => u?.id), [7, 7]);
      expect(await f.proof(), isFalse);
      expect(f.transport.profileRequests, 1);
      expect(
        f.transport.requests.where((r) => r.path == '/users/7.json'),
        hasLength(2),
      );
    },
  );
  test('First cold identity retry recovers a proof-only failure', () async {
    final f = await _Fixture.start(profileStatus: 401);
    final auth = f.config.auth;
    final proof = f.container.read(danbooruFavoritesSelfProvider(auth));
    expect(await proof.verify(retryUnverified: false), isFalse);
    expect(f.container.exists(danbooruCurrentUserProvider(auth)), isFalse);
    expect(await f.proof(), isFalse);
    expect(f.transport.profileRequests, 1);
    final held = f.transport.holdProfile();
    final retry = f.container.read(danbooruRetryCurrentUserProvider(auth));
    final pending = Future.wait([retry(), retry()]);
    held.complete(fixtureDanbooruJson(fixtureDanbooruProfile(7, _owner)));
    expect((await pending).map((u) => u?.id), [7, 7]);
    expect(await f.proof(), isTrue);
    expect(f.transport.profileRequests, 2);
    expect(
      f.transport.requests.where((r) => r.path == '/users/7.json'),
      hasLength(1),
    );
  });
  for (final proofFirst in [true, false]) {
    test(
      'Concurrent cold retries share one replacement (proof first $proofFirst)',
      () async {
        final f = await _Fixture.start(profileStatus: 401);
        final auth = f.config.auth;
        await f.page(1);
        expect(await f.proof(), isFalse);
        final held = f.transport.holdProfile();
        final retry = f.container.read(danbooruRetryCurrentUserProvider(auth));
        Future<bool> verify() => f.container
            .read(danbooruFavoritesSelfProvider(auth))
            .verify(retryUnverified: true);
        final before = proofFirst ? verify() : retry();
        final identity = retry();
        final proof = verify();
        held.complete(fixtureDanbooruJson(fixtureDanbooruProfile(7, _owner)));
        await before;
        expect(await proof, isTrue);
        expect((await identity)?.id, 7);
        expect(f.transport.profileRequests, 2);
        expect(
          f.transport.requests.where((r) => r.path == '/users/7.json'),
          hasLength(1),
        );
        expect(await f.proof(), isTrue);
      },
    );
  }
  test(
    'Cold Retry repairs shared identity for an unrelated favorite lookup',
    () async {
      final f = await _Fixture.start(profileStatus: 401);
      final auth = f.config.auth;
      final identity = danbooruCurrentUserProvider(auth);
      expect(await f.page(1), [51]);
      expect(await f.proof(), isFalse);
      await expectLater(
        f.container.read(identity.future),
        throwsA(isA<DioException>()),
      );
      f.transport.profileStatus = 200;
      expect(await f.page(2), [52]);
      expect(f.transport.profileRequests, 1);
      expect(await f.page(1, retrySelfProof: true), [51]);
      expect(await f.proof(), isTrue);
      expect((await f.container.read(identity.future))?.id, 7);
      await f.container.read(favoritesProvider(auth).notifier).checkFavorites([
        999,
      ]);
      expect(f.status(999), isFalse);
      expect(f.transport.favoriteRequests, ['GET']);
      expect(f.transport.profileRequests, 2);
    },
  );

  for (final warm in [true, false]) {
    test(
      'Malformed self fails safely and Retry renews only self (warm $warm)',
      () async {
        final f = await _Fixture.start(warm: warm);
        final identity = danbooruCurrentUserProvider(f.config.auth);
        f.transport.malformedSelf = true;
        expect(await f.page(1), [51]);
        expect(await f.container.read(identity.future), isNull);
        expect(await f.proof(), isTrue);
        f.transport.malformedSelf = false;
        await f.page(2);
        expect(await f.container.read(identity.future), isNull);
        await f.page(1, retrySelfProof: true);
        expect((await f.container.read(identity.future))?.id, 7);
        expect(f.transport.profileRequests, 1);
        expect(
          f.transport.requests.where((r) => r.path == '/users/7.json'),
          hasLength(2),
        );
      },
    );
  }
  for (final (label, route) in [
    ('different authority', _Redirect.otherHost),
    ('different query and page', _Redirect.otherQuery),
    ('return to original URL', _Redirect.roundTrip),
  ]) {
    test('own Favorites renders without observing after $label', () async {
      final fixture = await _Fixture.start(redirect: route);
      fixture.seedNegative(51);

      expect(await fixture.page(1), [51]);

      final posts = fixture.transport.requests
          .where((request) => request.path == '/posts.json')
          .toList();
      expect(posts.first.authorized, isTrue);
      expect(posts.last, isNot(same(posts.first)));
      switch (route) {
        case _Redirect.otherHost:
          expect(posts.last.host, Uri.parse(_otherSite).host);
          expect(posts.last.authorized, isFalse);
        case _Redirect.otherQuery:
          expect(posts.last.tags, 'ordfav:other');
          expect(posts.last.page, '2');
        case _Redirect.roundTrip:
          expect(posts.last.host, posts.first.host);
          expect(posts.last.tags, posts.first.tags);
          expect(posts.last.page, posts.first.page);
          expect(posts.last.authorized, isFalse);
        case _Redirect.none:
          fail('Expected a redirect');
      }
      expect(fixture.status(51), isFalse);
    });
  }

  test(
    'warm public-only account metadata cannot authorize favorites',
    () async {
      final fixture = await _Fixture.start(warm: true, profileStatus: 401);
      fixture.seedNegative(51);

      expect(await fixture.page(1), [51]);
      expect(
        fixture.transport.requests.map((request) => request.path),
        contains('/users/7.json'),
      );
      expect(await fixture.proof(), isFalse);
      expect(fixture.status(51), isFalse);
    },
  );

  test('a listing without transport evidence remains renderable', () async {
    final fixture = await _Fixture.start(warm: true, interceptListing: true);

    expect(await fixture.page(1), [51]);

    expect(fixture.status(51), isNull);
    expect(fixture.transport.profileRequests, 0);
    expect(fixture.transport.favoriteRequests, isEmpty);
  });

  test('cold Favorites shares the authoritative profile request', () async {
    final fixture = await _Fixture.start();
    fixture.seedNegative(51);

    expect(await fixture.page(1), [51]);

    expect(await fixture.proof(), isTrue);
    expect(fixture.status(51), isTrue);
    expect(fixture.transport.profileRequests, 1);
    expect(fixture.transport.favoriteRequests, isEmpty);
  });

  test('an unavailable cold profile proof leaves the listing usable', () async {
    final fixture = await _Fixture.start(profileStatus: 401);

    expect(await fixture.page(1), [51]);

    expect(await fixture.proof(), isFalse);
    expect(fixture.status(51), isNull);
    expect(fixture.transport.profileRequests, 1);
  });

  test(
    'a self response after a cross-origin round trip cannot authorize',
    () async {
      final fixture = await _Fixture.start(warm: true, redirectProfile: true);

      expect(await fixture.page(1), [51]);

      expect(await fixture.proof(), isFalse);
      expect(fixture.status(51), isNull);
      final hops = fixture.transport.requests
          .where((request) => request.path == '/profile.json')
          .toList();
      expect(hops.map((hop) => hop.host), [
        Uri.parse(_site).host,
        Uri.parse(_otherSite).host,
        Uri.parse(_site).host,
      ]);
      expect(hops.map((hop) => hop.authorized), [true, false, false]);
    },
  );

  test(
    'warm Favorites renders two pages while one self check is pending',
    () async {
      final fixture = await _Fixture.start(warm: true);
      final held = fixture.transport.holdProfile();
      fixture.seedNegative(51);

      expect(await fixture.page(1), [51]);
      expect(await fixture.page(2), [52]);
      expect(fixture.status(51), isFalse);
      expect(fixture.status(52), isNull);
      expect(fixture.transport.profileRequests, 1);

      held.complete(fixtureDanbooruJson(fixtureDanbooruProfile(7, _owner)));
      expect(await fixture.proof(), isTrue);
      expect(fixture.status(51), isTrue);
      expect(fixture.status(52), isTrue);
      expect(await fixture.page(3), [53]);
      expect(fixture.status(53), isTrue);
      expect(fixture.transport.profileRequests, 1);
      expect(fixture.transport.favoriteRequests, isEmpty);
    },
  );

  for (final (label, profile) in [
    ('public fields only', {'id': 7, 'name': _owner}),
    (
      'incomplete self fields',
      {'id': 7, 'name': _owner, 'blacklisted_tags': ''},
    ),
    ('another account', fixtureDanbooruProfile(7, 'other')),
    ('missing name', fixtureDanbooruProfile(7, _owner)..remove('name')),
  ]) {
    test('warm Favorites renders without observing for $label', () async {
      final fixture = await _Fixture.start(warm: true, profile: profile);

      expect(await fixture.page(1), [51]);
      expect(await fixture.proof(), isFalse);
      expect(fixture.status(51), isNull);
      expect(fixture.transport.profileRequests, 1);
      expect(fixture.transport.favoriteRequests, isEmpty);
    });
  }

  test('an explicit refresh retries failed authority once', () async {
    final fixture = await _Fixture.start(warm: true, profileStatus: 401);

    expect(await fixture.page(1), [51]);
    expect(await fixture.proof(), isFalse);
    expect(fixture.status(51), isNull);
    fixture.transport.profileStatus = 200;

    expect(await fixture.page(2), [52]);
    expect(fixture.status(52), isNull);
    expect(fixture.transport.profileRequests, 1);

    expect(await fixture.page(1, retrySelfProof: true), [51]);
    expect(await fixture.proof(), isTrue);
    expect(fixture.status(51), isTrue);
    expect(fixture.transport.profileRequests, 2);
    expect(fixture.transport.favoriteRequests, isEmpty);
  });

  test(
    'a different API credential cannot use the existing self proof',
    () async {
      final fixture = await _Fixture.start(warm: true);
      final changed = fixture.config.copyWith(apiKey: 'offline-rotated');

      expect(await fixture.page(1), [51]);
      expect(await fixture.proof(), isTrue);
      expect(fixture.status(51), isTrue);

      expect(await fixture.page(1, using: changed), [51]);
      expect(await fixture.proof(using: changed), isFalse);
      expect(fixture.status(51, using: changed), isNull);
      expect(fixture.transport.profileRequests, 1);
      expect(fixture.changedTransport.profileRequests, 1);
    },
  );

  test(
    'newer mutation and revoked listing win while self proof is held',
    () async {
      final fixture = await _Fixture.start(warm: true);
      final held = fixture.transport.holdProfile();
      final favorites = fixture.container.read(
        favoritesProvider(fixture.config.auth).notifier,
      );
      favorites.observeFavorites({51: true}, favorites.beginRead());
      var current = true;

      expect(await fixture.page(1), [51]);
      expect(await fixture.page(2, isCurrent: () => current), [52]);
      expect(await fixture.page(3), [53]);
      expect(await favorites.remove(51), isTrue);
      current = false;

      held.complete(fixtureDanbooruJson(fixtureDanbooruProfile(7, _owner)));
      expect(await fixture.proof(), isTrue);
      expect(fixture.status(51), isFalse);
      expect(fixture.status(52), isNull);
      expect(fixture.status(53), isTrue);
      expect(fixture.transport.profileRequests, 1);
      expect(fixture.transport.favoriteRequests, ['DELETE']);
    },
  );
}

class _Fixture {
  _Fixture(this.config, this.container, this.transport, this.changedTransport);

  static Future<_Fixture> start({
    bool warm = false,
    int profileStatus = 200,
    Map<String, Object>? profile,
    bool redirectProfile = false,
    bool interceptListing = false,
    _Redirect redirect = _Redirect.none,
  }) async {
    final config = BooruConfig.defaultConfig(
      booruType: BooruType.danbooru,
      url: _site,
      customDownloadFileNameFormat: null,
    ).copyWith(login: _owner, apiKey: 'offline-fixture');
    final cache = MemoryPersistentCacheStore();
    if (warm) {
      await cache.put(
        '_current_uid_${Uri.encodeComponent(config.url)}_$_owner',
        '7',
      );
    }

    final transport = _Transport(
      profileStatus,
      redirect,
      profile: profile,
      redirectProfile: redirectProfile,
    );
    final changedTransport = _Transport(401, _Redirect.none);
    final container = ProviderContainer(
      overrides: [
        danbooruDioProvider.overrideWith((ref, auth) {
          final adapter = auth == config.auth ? transport : changedTransport;
          final fixture = fixtureDanbooruDio(auth.url, adapter.respond);
          if (interceptListing) {
            fixture.dio.interceptors.add(
              InterceptorsWrapper(
                onRequest: (request, handler) {
                  if (request.path != '/posts.json') {
                    handler.next(request);
                    return;
                  }
                  handler.resolve(
                    Response(
                      requestOptions: request,
                      statusCode: 200,
                      data: [
                        {'id': 51},
                      ],
                    ),
                  );
                },
              ),
            );
          }
          ref.onDispose(fixture.dispose);
          return fixture.dio;
        }),
        favoriteRepoProvider.overrideWith(
          (ref, auth) => ref.watch(danbooruFavoriteRepoProvider(auth)),
        ),
        persistentCacheStoreProvider.overrideWithValue(cache),
        tagInfoProvider.overrideWithValue(
          const TagInfo(
            metatags: {},
            defaultBlacklistedTags: {},
            r18Tags: {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    return _Fixture(config, container, transport, changedTransport);
  }

  final BooruConfig config;
  final ProviderContainer container;
  final _Transport transport;
  final _Transport changedTransport;

  void seedNegative(int id) {
    final notifier = container.read(favoritesProvider(config.auth).notifier);
    notifier.observeFavorites({id: false}, notifier.beginRead());
  }

  bool? status(int id, {BooruConfig? using}) =>
      container.read(favoriteStatusProvider(((using ?? config).auth, id)));

  Future<bool> proof({BooruConfig? using}) {
    final requests = using == null ? transport : changedTransport;
    expect(requests.profileRequests, greaterThan(0));
    return container
        .read(danbooruFavoritesSelfProvider((using ?? config).auth))
        .verify(retryUnverified: false);
  }

  Future<List<int>> page(
    int number, {
    bool Function()? isCurrent,
    BooruConfig? using,
    bool retrySelfProof = false,
  }) async {
    final result = await container
        .read(danbooruPostRepoProvider((using ?? config).search))
        .getPosts(
          _query,
          number,
          limit: 2,
          options: DanbooruOwnFavoritesFetchOptions(
            owner: _owner,
            isCurrent: isCurrent ?? () => true,
            retrySelfProof: retrySelfProof,
          ),
        )
        .run();
    return result.fold(
      (error) => fail('The listing returned ${error.runtimeType}'),
      (data) => data.posts.map((post) => post.id).toList(),
    );
  }
}

enum _Redirect { none, otherHost, otherQuery, roundTrip }

typedef _Request = ({
  String host,
  String path,
  String? tags,
  String? page,
  bool authorized,
});

class _Transport {
  _Transport(
    this.profileStatus,
    this.redirect, {
    this.profile,
    this.redirectProfile = false,
  });

  int profileStatus;
  var malformedSelf = false;
  String? selfName = _owner;
  final Map<String, Object>? profile;
  final bool redirectProfile;
  final _Redirect redirect;
  final requests = <_Request>[];
  final favoriteRequests = <String>[];
  Completer<ResponseBody>? _heldProfile;

  int get profileRequests =>
      requests.where((request) => request.path == '/profile.json').length;

  Completer<ResponseBody> holdProfile() => _heldProfile = Completer();

  Future<ResponseBody> respond(RequestOptions options) async {
    final uri = options.uri;
    final request = (
      host: uri.host,
      path: uri.path,
      tags: uri.queryParameters['tags'],
      page: uri.queryParameters['page'],
      authorized: options.headers.keys.any(
        (name) => name.toLowerCase() == 'authorization',
      ),
    );
    requests.add(request);
    if (uri.path == '/favorites/51.json' && options.method == 'DELETE') {
      favoriteRequests.add(options.method);
      return fixtureDanbooruJson(null);
    }
    if (options.method != 'GET') fail('Unexpected mutation');

    switch (uri.path) {
      case '/posts.json':
        final hop = requests
            .where((request) => request.path == '/posts.json')
            .length;
        if (hop == 1) {
          final target = switch (redirect) {
            _Redirect.none => null,
            _Redirect.otherHost || _Redirect.roundTrip => Uri.parse(
              _otherSite,
            ).replace(path: uri.path, query: uri.query),
            _Redirect.otherQuery => uri.replace(
              queryParameters: {
                ...uri.queryParameters,
                'tags': 'ordfav:other',
                'page': '2',
              },
            ),
          };
          if (target != null) return _moved(target);
        }
        if (hop == 2 && redirect == _Redirect.roundTrip) {
          return _moved(
            Uri.parse(_site).replace(path: uri.path, query: uri.query),
          );
        }
        return _json([
          {
            'id': redirect == _Redirect.none
                ? 50 + int.parse(request.page!)
                : 51,
          },
        ]);
      case '/profile.json':
        if (redirectProfile && profileRequests <= 2) {
          final target = Uri.parse(profileRequests == 1 ? _otherSite : _site);
          return _moved(target.replace(path: uri.path));
        }
        if (_heldProfile case final held?) return held.future;
        return _json(
          profile ?? fixtureDanbooruProfile(7, _owner),
          status: profileStatus,
        );
      case '/users/7.json':
        if (malformedSelf) return _json([]);
        return _json({'id': 7, 'name': selfName});
      case '/post_votes.json':
        return _json([]);
      case '/favorites.json':
        favoriteRequests.add(options.method);
        return _json([]);
      default:
        fail('Unexpected fixture endpoint');
    }
  }
}

ResponseBody _json(Object payload, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(payload),
      status,
      headers: {
        'content-type': ['application/json'],
      },
    );

ResponseBody _moved(Uri target) => ResponseBody.fromString(
  '',
  302,
  headers: {
    'location': [target.toString()],
  },
);
