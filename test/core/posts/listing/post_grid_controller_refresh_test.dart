// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import 'package:boorusama/core/errors/types.dart';
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/post/types.dart';

import '../../../support/fakes/test_post.dart';

void main() {
  test(
    'bound Timeline keeps personal choice across pages and refresh',
    () async {
      final controller = PostGridController<Post>(
        fetcher: (page) => TaskEither.right(
          testPostResult([
            TestPost(id: page, tags: const {'family'}),
          ]),
        ),
        blacklistedTagsFetcher: () async => {'family'},
        mountedChecker: () => true,
        duplicateTracker: PostDuplicateTracker(),
        onError: fail,
        pageMode: PageMode.paginated,
      )..applyDisabledRules = (rules) => rules;
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.items, isEmpty);
      await controller.disableTag('family');
      await controller.jumpToPage(2);
      expect(controller.items.single.id, 2);
      await controller.goToPreviousPage();
      expect(controller.items.single.id, 1);
      await controller.enableTag('family');
      await controller.refresh();
      expect(controller.items, isEmpty);
    },
  );

  test(
    'initial paginated ordinal is used once, then refresh resets normally',
    () async {
      final pages = <int>[];
      final controller = PostGridController<Post>(
        fetcher: (page) {
          pages.add(page);
          return TaskEither.right(testPostResult([TestPost(id: page)]));
        },
        blacklistedTagsFetcher: () async => const {},
        mountedChecker: () => true,
        duplicateTracker: PostDuplicateTracker(),
        onError: (_) {},
        pageMode: PageMode.paginated,
        initialPage: 3,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.page, 3);
      await controller.refresh();
      expect(controller.page, 1);
      expect(pages, [3, 1]);
    },
  );

  test(
    'explicit refresh invalidates source while page navigation does not',
    () async {
      var invalidations = 0;
      final pages = <int>[];
      final controller = PostGridController<Post>(
        fetcher: (page) {
          pages.add(page);
          return TaskEither.right(testPostResult([TestPost(id: page)]));
        },
        blacklistedTagsFetcher: () async => const {},
        mountedChecker: () => true,
        duplicateTracker: PostDuplicateTracker(),
        onError: (_) {},
        pageMode: PageMode.paginated,
        onRefresh: () => invalidations++,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      await controller.jumpToPage(3);
      expect(invalidations, 1);
      expect(pages, [1, 3]);
      await controller.refresh(maintainPage: true);
      expect(invalidations, 2);
      expect(pages, [1, 3, 3]);
    },
  );

  test(
    'a retained refresh keeps results and pagination if the request fails',
    () async {
      final listing = _GatedListing(retainItemsOnRefresh: true);
      final controller = listing.controller;
      final initial = controller.refresh();
      listing.complete(0, [TestPost(id: 1)]);
      await initial;

      final refresh = controller.refresh();
      expect(controller.refreshing, isTrue);
      expect(controller.items.map((post) => post.id), [1]);
      expect(controller.count.value, 1);
      listing.fail(1);
      await refresh;

      expect(controller.items.map((post) => post.id), [1]);
      expect(controller.count.value, 1);
      expect(controller.hasLoadedPage, isTrue);
      expect(controller.errors.value, isNull);
      expect(controller.refreshError.value, isA<AppError>());

      final retry = controller.refresh();
      listing.complete(2, [TestPost(id: 2), TestPost(id: 3)]);
      await retry;
      expect(controller.items.map((post) => post.id), [2, 3]);
      expect(controller.count.value, 2);
      expect(controller.refreshError.value, isNull);
    },
  );

  test('a refresh requested mid-fetch replaces the stale result', () async {
    final listing = _GatedListing();
    final controller = listing.controller;

    final firstRefresh = controller.refresh();
    listing.query = 'dog';
    final queuedRefresh = controller.refresh();
    await _settle();
    expect(listing.fetches, ['cat']);

    listing.complete(0, [TestPost(id: 1)]);
    await _settle();
    expect(listing.fetches, ['cat', 'dog']);
    expect(controller.allItems, isEmpty);
    expect(controller.refreshing, isTrue);

    listing.complete(1, [TestPost(id: 2)]);
    await Future.wait([firstRefresh, queuedRefresh]);
    expect(controller.allItems.map((post) => post.id), [2]);
    expect(controller.refreshing, isFalse);
  });

  test('several mid-fetch refresh requests cause one extra fetch', () async {
    final listing = _GatedListing();
    final controller = listing.controller;

    final firstRefresh = controller.refresh();
    for (final query in ['dog', 'fox', 'owl']) {
      listing.query = query;
      unawaited(controller.refresh());
    }

    listing.complete(0, [TestPost(id: 1)]);
    await _settle();
    listing.complete(1, [TestPost(id: 4)]);
    await firstRefresh;

    expect(listing.fetches, ['cat', 'owl']);
    expect(controller.allItems.map((post) => post.id), [4]);
  });
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

/// A listing whose fetches stay pending until the test completes them.
final class _GatedListing {
  _GatedListing({bool retainItemsOnRefresh = false}) {
    controller = PostGridController<Post>(
      fetcher: (page) {
        final completer = Completer<Either<BooruError, PostResult<Post>>>();
        fetches.add(query);
        _pending.add(completer);
        return TaskEither(() => completer.future);
      },
      blacklistedTagsFetcher: () async => const {},
      mountedChecker: () => true,
      duplicateTracker: PostDuplicateTracker(),
      onError: (_) {},
      retainItemsOnRefresh: retainItemsOnRefresh,
    );
    addTearDown(controller.dispose);
  }

  late final PostGridController<Post> controller;
  final fetches = <String>[];
  final _pending = <Completer<Either<BooruError, PostResult<Post>>>>[];
  var query = 'cat';

  void complete(int fetch, List<Post> posts) =>
      _pending[fetch].complete(Either.of(testPostResult(posts)));

  void fail(int fetch) => _pending[fetch].complete(
    Either.left(
      AppError(
        type: AppErrorType.loadDataFromServerFailed,
        message: 'Fixture read failed',
      ),
    ),
  );
}
