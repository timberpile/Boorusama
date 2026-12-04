import 'package:boorusama/core/boorus/booru/types.dart';

import 'dart:async';

import 'package:boorusama/boorus/danbooru/posts/favorites/src/favorites_page.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/errors/types.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';
import 'package:kurumi/material.dart';

import '../../support/fakes/test_post.dart';
import '../search/following_topics/following_topic_test_utils.dart';

void main() {
  testWidgets(
    'native filter changes retain the Favorites grid and its open menu',
    (
      tester,
    ) async {
      final config = BooruConfig.fromJson({
        ...BooruConfig.defaultConfig(
          booruType: BooruType.danbooru,
          url: 'https://danbooru.donmai.us',
          customDownloadFileNameFormat: null,
        ).toJson(),
        'id': testProfile.id,
      });
      final repo = _FavoritesRepository();
      final harness = FollowingTopicHarness(
        profiles: [config],
        overrides: [
          originAwarePostRepoProvider.overrideWith((_, _) => repo),
          currentReadOnlyBooruConfigProvider.overrideWithValue(config),
        ],
      );
      addTearDown(harness.dispose);
      await harness.pump(
        tester,
        const Scaffold(
          body: DanbooruFavoritesPageInternal(username: 'fixture'),
        ),
      );
      expect(repo.queries, ['ordfav:fixture']);
      repo.complete(0, [_post(1, 'jpg'), _post(2, 'png')]);
      await settle(tester);
      final grid = find.byWidgetPredicate((widget) => widget is PostGrid);
      final state = tester.state(grid);
      final controller = tester.widget<PostGrid>(grid).controller;
      final fileType = find.byKey(const ValueKey('timeline-media-filetype'));
      await tester.ensureVisible(fileType);
      await tester.tap(fileType);
      await tester.pumpAndSettle();
      await tester.tap(find.text('JPEG').hitTestable().last);
      await settle(tester);

      expect(controller.items.map((post) => post.id), [1]);
      expect(controller.hasMore, isFalse);
      expect(repo.queries.last, 'ordfav:fixture filetype:jpg');
      expect(tester.state(grid), same(state));
      expect(find.text('PNG').hitTestable(), findsOneWidget);
      await tester.tap(find.text('PNG').hitTestable());
      await settle(tester);
      repo.complete(1, [_post(77, 'jpg')]);
      await settle(tester);
      expect(repo.queries.last, 'ordfav:fixture filetype:jpg,png');
      expect(controller.items.map((post) => post.id), [1, 2]);
      repo.requests.last.complete(
        Either.left(
          UnknownError(
            error: StateError('Fixture is offline'),
            message: 'Fixture is offline',
          ),
        ),
      );
      await settle(tester);

      expect(tester.state(grid), same(state));
      expect(controller.items.map((post) => post.id), [1, 2]);
      expect(controller.hasMore, isFalse);
      expect(controller.refreshError.value, isNotNull);
      expect(find.text('PNG').hitTestable(), findsOneWidget);
      unawaited(controller.refresh(maintainPage: true));
      await settle(tester);
      expect(repo.queries.last, 'ordfav:fixture filetype:jpg,png');
      repo.complete(3, [_post(3, 'png'), TestPost(id: 4)]);
      await settle(tester);
      expect(controller.items.map((post) => post.id), [3, 4]);

      // Changing to All starts its own first page while the same menu remains.
      await tester.tap(find.text('All').hitTestable());
      await settle(tester);
      expect(repo.queries.last, 'ordfav:fixture');
      expect(repo.pages, everyElement(1));
      expect(find.text('PNG').hitTestable(), findsOneWidget);
      repo.complete(4, [_post(10, 'png')]);
      await settle(tester);
      expect(controller.items.map((post) => post.id), [10]);
      await tester.tap(find.text('GIF').hitTestable());
      await settle(tester);
      expect(repo.queries.last, 'ordfav:fixture filetype:gif');
      expect(find.byType(SliverPostGridPlaceHolder), findsOneWidget);
      expect(find.text('PNG').hitTestable(), findsOneWidget);
      repo.complete(5, []);
      await settle(tester);
      expect(controller.items, isEmpty);
      expect(tester.state(grid), same(state));
      expect(tester.takeException(), isNull);
    },
  );
}

Post _post(int id, String extension) =>
    TestPost(id: id)
        .withDetailFacts(PostDetailFacts(originalFormat: extension));

class _FavoritesRepository extends Fake implements PostRepository<Post> {
  final queries = <String>[];
  final pages = <int>[];
  final requests = <Completer<Either<BooruError, PostResult<Post>>>>[];

  @override
  PostsOrError<Post> getPosts(
    String tags,
    int page, {
    int? limit,
    PostFetchOptions? options,
  }) => TaskEither(() {
    queries.add(tags);
    pages.add(page);
    final response = Completer<Either<BooruError, PostResult<Post>>>();
    requests.add(response);
    return response.future;
  });

  void complete(int request, List<Post> posts) => requests[request].complete(
    Either.of(PostResult(posts: posts, total: posts.length, hasMore: false)),
  );
}
