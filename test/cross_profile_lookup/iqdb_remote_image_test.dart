import 'dart:async';
import 'dart:typed_data';

import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/cache/misc_data_store.dart';
import 'package:boorusama/core/content/content_access.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/posts/cross_profile_lookup/iqdb_remote_image.dart';
import 'package:boorusama/core/posts/cross_profile_lookup/bulk_lookup_search.dart';
import 'package:boorusama/core/posts/cross_profile_lookup/iqdb_lookup.dart';
import 'package:boorusama/core/posts/cross_profile_lookup/iqdb_signature.dart';
import 'package:boorusama/core/posts/cross_profile_lookup/providers.dart';
import 'package:boorusama/core/posts/cross_profile_lookup/types.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;

import '../support/fakes/memory_repositories.dart' show MemoryMiscDataStore;
import '../support/fakes/test_post.dart';
import 'providers_test.dart' show Profiles;

void main() {
  test('bulk IQDB follows conclusive misses and rejects ambiguous or revoked matches', () async {
    final sourceProfile = BooruConfig.fromJson({
      ...BooruConfig.defaultConfig(
        booruType: BooruType.danbooru,
        url: 'https://source.test',
        customDownloadFileNameFormat: null,
      ).toJson(),
      'id': '00000000-0000-4000-8000-000000000003',
    });
    final target = BooruConfig.fromJson({
      ...sourceProfile
          .copyWith(apiKey: 'fixture-key', login: 'fixture-login')
          .toJson(),
      'id': '00000000-0000-4000-8000-000000000004',
      'url': 'https://danbooru.donmai.us',
    });
    final access = ContentAccessContext.profile(
      config: sourceProfile,
      authEpoch: 1,
      policyEpoch: 1,
    );
    final source = TestPost(
      id: 41,
      md5: '0123456789abcdef0123456789abcdef',
      origin: postOriginFromConfig(sourceProfile),
      originalImageUrl: 'https://source.test/original.png',
    );
    final targetOrigin = postOriginFromConfig(target);
    final match = TestPost(id: 42, origin: targetOrigin, md5: source.md5);
    final runner = _ScriptedExact(source, targetOrigin);
    final media = _MediaAdapter(
      image.encodePng(image.Image(width: 8, height: 12)),
    );
    final dio = Dio()..httpClientAdapter = media;
    addTearDown(() => dio.close(force: true));
    var iqdbRequests = 0;
    var ambiguous = false;
    var current = true;
    final container = ProviderContainer(
      overrides: [
        booruConfigProvider.overrideWith(
          () => Profiles([sourceProfile, target]),
        ),
        miscDataStoreProvider.overrideWithValue(MemoryMiscDataStore()),
        contentAccessContextProvider.overrideWith(
          (_, key) => key == access.key ? access : null,
        ),
        contentPostVisibilityProvider.overrideWith(
          (_, _) => const AsyncData(true),
        ),
        dioForWidgetProvider.overrideWith((_, _) => dio),
        httpHeadersProvider.overrideWith((_, _) => const {}),
        crossProfileLookupSessionProvider.overrideWith((_, _) => runner),
        iqdbSearchProvider.overrideWithValue((_, _, _, _) async {
          iqdbRequests++;
          return [
            (profile: target, post: match, postId: '42', score: 95.0),
            if (ambiguous)
              (
                profile: target,
                post: TestPost(id: 43, origin: targetOrigin),
                postId: '43',
                score: 95.0,
              ),
          ];
        }),
      ],
    );
    addTearDown(container.dispose);
    final search = container.read(bulkLookupSearchProvider);
    Future<BulkLookupOutcome> run([CancelToken? token]) => search.find(
      (post: source, config: sourceProfile, access: access, saved: null),
      [
        (
          profile: target,
          methods: {
            PostLookupMatchKind.exactFile,
            PostLookupMatchKind.similarImage,
          },
        ),
      ],
      token ?? CancelToken(),
      iqdbThreshold: 90,
      profileCurrent: (profile) => profile != target || current,
      iqdbAllowed: () => true,
    );
    void expectUnresolved(BulkLookupOutcome outcome) {
      expect(outcome.matches, isEmpty);
      expect(outcome.incomplete, isTrue);
    }

    runner.posts = [match];
    expect((await run()).matches.single.method, PostLookupMatchKind.exactFile);
    runner.posts = [];
    runner.rateLimited = true;
    expectUnresolved(await run());
    expect(iqdbRequests, 0);

    runner.rateLimited = false;
    expect(
      (await run()).matches.single.method,
      PostLookupMatchKind.similarImage,
    );
    ambiguous = true;
    expectUnresolved(await run());

    current = false;
    expectUnresolved(await run());
    expect(iqdbRequests, 2);

    current = true;
    final started = media.holdNext = Completer<void>();
    final token = CancelToken();
    final pending = run(token);
    await started.future.timeout(const Duration(seconds: 10));
    token.cancel();
    try {
      await media.cancelled.future.timeout(const Duration(seconds: 5));
      expectUnresolved(await pending);
      expect(iqdbRequests, 2);
    } finally {
      media.release.complete();
    }
  });

  testWidgets(
    'remote IQDB uses scoped media transport and falls back to original',
    (tester) async {
      final config = BooruConfig.fromJson({
        ...BooruConfig.defaultConfig(
          booruType: BooruType.danbooru,
          url: 'https://danbooru.donmai.us',
          customDownloadFileNameFormat: null,
        ).toJson(),
        'id': '00000000-0000-4000-8000-000000000001',
      });
      final access = ContentAccessContext.profile(
        config: config,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final permitted = StateProvider<bool>((_) => true);
      final source = TestPost(
        id: 42,
        origin: postOriginFromConfig(config),
        sampleImageUrl: 'https://cdn.donmai.us/sample.jpg',
        originalImageUrl: 'https://cdn.donmai.us/original.png',
      );
      final png = image.encodePng(image.Image(width: 8, height: 12));
      final adapter = _MediaAdapter(png);
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final container = ProviderContainer(
        overrides: [
          contentAccessContextProvider.overrideWith(
            (ref, key) =>
                ref.watch(permitted) && key == access.key ? access : null,
          ),
          contentPostVisibilityProvider.overrideWith(
            (_, _) => const AsyncData(true),
          ),
          dioForWidgetProvider.overrideWith((_, _) => dio),
          httpHeadersProvider.overrideWith(
            (_, _) => {
              'Authorization': 'secret',
              'Cookie': 'secret',
              'Accept': 'image/*',
            },
          ),
        ],
      );
      addTearDown(container.dispose);
      final signature = await tester.runAsync(
        () => remoteIqdbSignature(container, source, access, () => false),
      );
      expect(signature, iqdbSignature(png));
      expect(adapter.requests.map((request) => request.uri.path), [
        '/sample.jpg',
        '/original.png',
      ]);
      for (final request in adapter.requests) {
        expect(request.uri.host, 'cdn.donmai.us');
        expect(request.headers, isNot(contains('Authorization')));
        expect(request.headers, isNot(contains('Cookie')));
        expect(request.headers['Accept'], 'image/*');
      }

      container.read(permitted.notifier).state = false;
      expect(
        await tester.runAsync(
          () => remoteIqdbSignature(container, source, access, () => false),
        ),
        isNull,
      );
      expect(adapter.requests, hasLength(2));
    },
  );
}

class _ScriptedExact extends CrossProfileLookupSession {
  _ScriptedExact(Post source, this.targetOrigin)
    : super(
        source: source,
        refreshSource: () async => null,
        lookup: (_) => throw UnsupportedError('Use the fake lookup'),
      );

  final PostOrigin targetOrigin;
  List<Post> posts = [];
  var rateLimited = false;

  @override
  Future<PostLookupResult> findMethod(
    BooruConfig target,
    PostLookupMatchKind method, {
    required int page,
    required PostLookupCancellation cancellation,
  }) async => rateLimited
      ? PostLookupFailed(
          ApiCooldownException(
            ApiQuotaKey.fromUri(Uri.parse(target.url)),
            DateTime.utc(2026, 11, 28),
          ),
        )
      : PostLookupPage(
          targetOrigin: targetOrigin,
          posts: posts,
          page: page,
          hasMore: false,
          hasFilteredMatches: false,
        );
}

class _MediaAdapter implements HttpClientAdapter {
  _MediaAdapter(this.png);
  final Uint8List png;
  final requests = <RequestOptions>[];
  Completer<void>? holdNext;
  final cancelled = Completer<void>();
  final release = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (holdNext case final started?) {
      holdNext = null;
      started.complete();
      await Future.any([
        release.future,
        cancelFuture!.then((_) => cancelled.complete()),
      ]);
    }
    if (options.uri.path == '/sample.jpg') {
      return ResponseBody.fromString('Missing sample', 404);
    }
    return ResponseBody.fromBytes(png, 200);
  }

  @override
  void close({bool force = false}) {}
}
