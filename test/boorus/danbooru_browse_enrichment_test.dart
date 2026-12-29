import 'dart:async';

import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/post/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/votes/providers.dart';
import 'package:boorusama/boorus/danbooru/tags/_shared/tag_list_notifier.dart';
import 'package:boorusama/boorus/danbooru/users/user/providers.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/cache/persistent/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/search/types.dart';
import 'package:boorusama/core/debug/data.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/tags/configs/providers.dart';
import 'package:boorusama/core/tags/configs/src/tag_info.dart';
import 'package:boorusama/foundation/loggers/providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes/danbooru_api_transport.dart';
import '../support/fakes/memory_repositories.dart';

const _limit = 100;
const _site = 'https://browse.danbooru.test';

void main() {
  test('a replaced Browse query reuses its pending account lookup', () async {
    final fixture = _Fixture();
    final firstPage = fixture.page();
    await fixture.accountStarted.future.timeout(_Fixture.deadline);
    expect(await firstPage, [
      for (var index = 0; index < _limit; index++) 501 + index,
    ]);

    // Replacing a page must not cancel the auth-scoped startup future.
    fixture.replaceQuery();
    expect((await fixture.page('replacement'))?.first, 601);
    expect(
      fixture.paths.where((path) => path == '/profile.json'),
      hasLength(1),
    );
    expect(
      fixture.paths.where((path) => path == '/users/42.json'),
      hasLength(1),
    );
    expect(fixture.favorites, isEmpty);
    expect(fixture.votes, isEmpty);

    fixture.account.complete(fixtureDanbooruJson(fixture.user));
    await fixture.waitForEnrichmentOf(601);
    expect(fixture.favorites, [601]);
    expect(fixture.votes, [601]);
    expect(fixture.favorite(501), isNull);
    expect(fixture.vote(501), isNull);
  });

  test(
    'late favorite and vote responses cannot update a replaced query',
    () async {
      final fixture = _Fixture(holdFirstEnrichment: true);
      expect((await fixture.page())?.first, 501);
      fixture.account.complete(fixtureDanbooruJson(fixture.user));
      await fixture.firstEnrichmentStarted.future.timeout(_Fixture.deadline);

      // Advance only the generation here. The old response should still arrive
      // through Dio, so cancellation alone cannot make this test pass.
      fixture.replaceQuery(cancel: false);
      expect((await fixture.page('replacement'))?.first, 601);
      fixture.firstEnrichment.complete();
      await fixture.firstEnrichmentReceived.future.timeout(_Fixture.deadline);
      await Future<void>.delayed(Duration.zero);

      expect(fixture.favorite(501), isNull);
      expect(fixture.vote(501), isNull);
      expect(
        fixture.paths.where((path) => path == '/posts.json'),
        hasLength(2),
      );
      expect(
        fixture.paths.where((path) => path == '/users/42.json'),
        hasLength(1),
      );
      expect(fixture.favorites.where((id) => id == 501), hasLength(1));
      expect(fixture.votes.where((id) => id == 501), hasLength(1));
    },
  );

  test(
    'a failed optional user-self read leaves the admitted page usable',
    () async {
      final fixture = _Fixture();
      expect((await fixture.page())?.first, 501);

      final failedUser = expectLater(
        fixture.container.read(
          danbooruCurrentUserProvider(fixture.config.auth).future,
        ),
        throwsA(isA<DioException>()),
      );
      fixture.account.complete(ResponseBody.fromString('{}', 503));
      await failedUser;

      expect((await fixture.page('replacement'))?.first, 601);
      expect(
        fixture.paths.where((path) => path == '/users/42.json'),
        hasLength(1),
      );
      expect(fixture.favorites, isEmpty);
      expect(fixture.votes, isEmpty);
      expect(fixture.favorite(501), isNull);
      expect(fixture.vote(501), isNull);
    },
  );

  test('an unauthorized Posts response remains a listing error', () async {
    final fixture = _Fixture(postsStatus: 401);
    expect(await fixture.page(), isNull);
    expect(fixture.paths, ['/posts.json']);
  });

  test('an already-warm account reuses its resolved user-self data', () async {
    final fixture = _Fixture();
    fixture.account.complete(fixtureDanbooruJson(fixture.user));
    await fixture.container.read(
      danbooruCurrentUserProvider(fixture.config.auth).future,
    );

    expect((await fixture.page())?.first, 501);
    await fixture.waitForEnrichmentOf(501);
    expect(
      fixture.paths.where((path) => path == '/profile.json'),
      hasLength(1),
    );
    expect(
      fixture.paths.where((path) => path == '/users/42.json'),
      hasLength(1),
    );
    expect(fixture.favorites, [501]);
    expect(fixture.votes, [501]);
  });

  test(
    'optional tag cleanup preserves an edit made after page publication',
    () async {
      final fixture = _Fixture();
      expect((await fixture.page())?.first, 501);
      final editedTags = danbooruTagListProvider(fixture.config.auth);
      await fixture.container
          .read(editedTags.notifier)
          .setTags(
            501,
            addedTags: ['edited'],
          );
      final post = fixture.container.read(editedTags)[501];
      expect(post?.tags, contains('edited'));
      fixture.account.complete(fixtureDanbooruJson(fixture.user));
      await fixture.waitForEnrichmentOf(501);
      expect(fixture.container.read(editedTags)[501], same(post));
    },
  );

  test(
    'repository disposal revokes enrichment while user-self is pending',
    () async {
      final fixture = _Fixture();
      expect((await fixture.page())?.first, 501);
      await fixture.accountStarted.future.timeout(_Fixture.deadline);
      fixture.container.invalidate(
        danbooruPostRepoProvider(fixture.config.search),
      );
      final user = fixture.container.read(
        danbooruCurrentUserProvider(fixture.config.auth).future,
      );
      fixture.account.complete(fixtureDanbooruJson(fixture.user));
      await user;
      await Future<void>.delayed(Duration.zero);
      expect(fixture.favorites, isEmpty);
      expect(fixture.votes, isEmpty);
    },
  );
}

final class _Fixture {
  _Fixture({this.holdFirstEnrichment = false, this.postsStatus = 200}) {
    final profile = BooruConfig.defaultConfig(
      booruType: BooruType.danbooru,
      url: _site,
      customDownloadFileNameFormat: null,
    ).copyWith(login: 'alice', apiKey: 'fixture');
    config = BooruConfig.fromJson({
      ...profile.toJson(),
      'id': '00000000-0000-4000-8000-000000000224',
      'blacklistedTags': BlacklistConfigs(
        combinationMode: BlacklistCombinationMode.replace.id,
        blacklistedTags: '[]',
        enable: true,
      ).toJson(),
    });
    final logger = AppLogger();
    container = ProviderContainer(
      overrides: [
        danbooruDioProvider.overrideWith((ref, auth) {
          final transport = fixtureDanbooruDio(auth.url, respond);
          transport.dio.interceptors.add(
            InterceptorsWrapper(
              onResponse: (response, handler) {
                final request = response.requestOptions;
                if (holdFirstEnrichment &&
                    [
                      '/favorites.json',
                      '/post_votes.json',
                    ].contains(request.path) &&
                    (request.queryParameters['search[post_id]'] as String)
                        .startsWith('501')) {
                  if (++_firstBodiesReceived == 2) {
                    firstEnrichmentReceived.complete();
                  }
                }
                handler.next(response);
              },
            ),
          );
          ref.onDispose(transport.dispose);
          return transport.dio;
        }),
        favoriteRepoProvider.overrideWith(
          (ref, auth) => ref.watch(danbooruFavoriteRepoProvider(auth)),
        ),
        tagInfoProvider.overrideWithValue(
          const TagInfo(metatags: {}, defaultBlacklistedTags: {}, r18Tags: {}),
        ),
        persistentCacheStoreProvider.overrideWithValue(
          MemoryPersistentCacheStore(),
        ),
        loggerProvider.overrideWithValue(logger),
      ],
    );
    addTearDown(() {
      container.dispose();
      if (!account.isCompleted) account.complete(fixtureDanbooruJson(user));
      if (!firstEnrichment.isCompleted) firstEnrichment.complete();
      logger.dispose();
    });
  }

  static const deadline = Duration(seconds: 3);
  final bool holdFirstEnrichment;
  final int postsStatus;
  late final BooruConfig config;
  late final ProviderContainer container;
  var _token = CancelToken();
  var _generation = 0;
  final paths = <String>[];
  final favorites = <int>[];
  final votes = <int>[];
  final accountStarted = Completer<void>();
  final account = Completer<ResponseBody>();
  final firstEnrichmentStarted = Completer<void>();
  final firstEnrichment = Completer<void>();
  final firstEnrichmentReceived = Completer<void>();
  var _firstBodiesReceived = 0;

  Map<String, Object> get user => fixtureDanbooruProfile(42, 'alice');

  void replaceQuery({bool cancel = true}) {
    _generation++;
    if (cancel) _token.cancel();
    _token = CancelToken();
  }

  Future<List<int>?> page([String query = '']) async {
    final generation = _generation;
    final result = await runWithApiRequestContext(
      ApiRequestContext(
        cancelToken: _token,
        canStart: () => generation == _generation,
      ),
      () => container
          .read(danbooruPostRepoProvider(config.search))
          .getPosts(
            query,
            1,
            limit: _limit,
            options: DanbooruBrowseFetchOptions(
              isCurrent: () => true,
            ),
          )
          .run(),
    ).timeout(deadline);
    return result.fold(
      (_) => null,
      (page) => page.posts.map((post) => post.id).toList(),
    );
  }

  bool? favorite(int postId) =>
      container.read(favoriteStatusProvider((config.auth, postId)));

  Object? vote(int postId) =>
      container.read(danbooruPostVoteProvider((config.auth, postId)));

  Future<void> waitForEnrichmentOf(int id) async {
    final done = Completer<void>();
    void check() {
      if ((favorite(id) ?? false) && vote(id) != null && !done.isCompleted) {
        done.complete();
      }
    }

    final favoriteListener = container.listen(
      favoriteStatusProvider((config.auth, id)),
      (_, _) => check(),
    );
    final voteListener = container.listen(
      danbooruPostVoteProvider((config.auth, id)),
      (_, _) => check(),
    );
    try {
      check();
      await done.future.timeout(deadline);
    } finally {
      favoriteListener.close();
      voteListener.close();
    }
  }

  Future<ResponseBody> respond(RequestOptions request) async {
    paths.add(request.path);
    switch (request.path) {
      case '/posts.json':
        expect(request.queryParameters['limit'], _limit);
        expect(request.headers['authorization'], isNotNull);
        if (postsStatus != 200) {
          return ResponseBody.fromString('{}', postsStatus);
        }
        final id = request.queryParameters['tags'] == 'replacement' ? 601 : 501;
        return fixtureDanbooruJson([
          for (var index = 0; index < _limit; index++) {'id': id + index},
        ]);
      case '/profile.json':
        return fixtureDanbooruJson(user);
      case '/posts/501.json':
        return fixtureDanbooruJson({'id': 501, 'tag_string': 'edited'});
      case '/users/42.json':
        accountStarted.complete();
        return account.future;
      case '/favorites.json':
      case '/post_votes.json':
        final favorite = request.path == '/favorites.json';
        final ids = request.queryParameters['search[post_id]'] as String;
        final firstId = int.parse(ids.split(favorite ? ' ' : ',').first);
        (favorite ? favorites : votes).add(firstId);
        if (holdFirstEnrichment && firstId == 501) {
          if (favorites.contains(501) && votes.contains(501)) {
            firstEnrichmentStarted.complete();
          }
          await firstEnrichment.future;
        }
        return fixtureDanbooruJson([
          {'id': 7, 'post_id': firstId, 'user_id': 42, 'score': 1},
        ]);
      default:
        throw StateError('Unexpected fixture request ${request.path}');
    }
  }
}
