import 'package:boorusama/core/content/content_access.dart';
import 'package:boorusama/core/blacklists/session.dart';

import 'dart:async';

import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/listing/src/types/active_blacklist_count.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';

import '../../../support/fakes/test_post.dart';

void main() {
  test('native query replacement preserves reader pause until Reset', () async {
    final key = ContentAccessKey(
      engine: BooruType.danbooru,
      siteNamespace: 'a.example',
      authEpoch: 1,
      policyEpoch: 1,
    );
    final rows = [
      _post('a.example', {'cat'}),
    ];
    final controller = _controller(
      rows,
      tags: () async => {'cat'},
      counter: (posts, rules) async => countPostBlacklistMatches(posts, rules),
    );
    controller.applyDisabledRules = (tags) => tags;
    await controller.refresh();
    controller.synchronizeSession(
      key,
      const DisplayExceptions(paused: {'cat'}),
      {},
      true,
    );
    await controller.disableTag('cat');
    expect(controller.items.single.id, 42);
    rows[0] = TestPost(id: 43, origin: rows.first.origin, tags: const {'cat'});
    await controller.replaceQuery(
      filter: const PostMediaFilter(),
      retainedFilter: const PostMediaFilter(minimumSeconds: 1),
    );
    expect(controller.activeFilters.value, {'cat': false});
    expect(controller.items.single.id, 43);
    controller.synchronizeSession(key, const DisplayExceptions(), {}, false);
    await Future<void>.delayed(Duration.zero);
    expect(controller.items, isEmpty);
  });
  for (final holdUrls in [false, true]) {
    test(
      'append shares matching while waiting on ${holdUrls ? 'URLs' : 'matches'}',
      () async {
        final start = Completer<void>();
        final release = Completer<void>();
        var urlReads = 0;
        final batches = <List<int>>[];
        final controller = PostGridController<Post>(
          fetcher: (page) => TaskEither.right(
            PostResult<Post>(
              posts: [
                TestPost(id: page, tags: const {'cat'}),
                TestPost(
                  id: page + 2,
                  originalImageUrl: 'https://a.example/$page.jpg',
                ),
              ],
              total: 4,
            ),
          ),
          blacklistedTagsFetcher: () async => {'cat'},
          blacklistedUrlsFetcher: () async {
            if (++urlReads == 2 && holdUrls) {
              start.complete();
              await release.future;
              return {};
            }
            return urlReads > 1 ? {'https://a.example/2.jpg'} : {};
          },
          blacklistCounter: (posts, rules) async {
            batches.add([for (final post in posts) post.identity.$3]);
            if (!holdUrls && batches.length == 2) {
              start.complete();
              await release.future;
            }
            return countPostBlacklistMatches(posts, rules);
          },
          mountedChecker: () => true,
          duplicateTracker: PostDuplicateTracker<Post>(),
          onError: fail,
        );
        addTearDown(controller.dispose);
        await controller.refresh();
        final append = controller.fetchMore(immediately: true);
        await start.future;
        final off = controller.disableTag('cat');
        final on = controller.enableTag('cat');
        if (holdUrls) await on;
        release.complete();
        await Future.wait([off, on, append]);
        expect(batches, [
          [1, 3],
          [2, 4],
        ]);
        expect(controller.activeFilters.value, {'cat': true});
        expect(controller.items.map((post) => post.id), [3]);
        expect(controller.tagCounts.value['cat'], hasLength(2));
        expect(urlReads, holdUrls ? 3 : 2);
      },
    );
  }

  test('a shared matching failure can be retried', () async {
    final start = Completer<void>();
    final release = Completer<void>();
    var calls = 0;
    final controller = _controller(
      [
        _post('a.example', {'cat'}),
      ],
      counter: (posts, rules) async {
        if (++calls == 1) {
          start.complete();
          await release.future;
          throw StateError('failed matching');
        }
        return countPostBlacklistMatches(posts, rules);
      },
    );
    await controller.refresh();
    final first = controller.setBlacklistedTags({'cat'});
    await start.future;
    final toggle = controller.disableTag('cat');
    final failure = expectLater(Future.wait([first, toggle]), throwsStateError);
    release.complete();
    await failure;
    expect(calls, 1);
    await controller.enableTag('cat');
    expect(calls, 2);
    expect(controller.items, isEmpty);
    expect(controller.tagCounts.value['cat'], hasLength(1));
  });

  test('changed tags revoke in-flight matches of the same length', () async {
    final start = Completer<void>();
    final release = Completer<void>();
    final tags = {'cat'};
    var calls = 0;
    final controller = _controller(
      [_post('a.example', tags)],
      counter: (posts, rules) async {
        if (++calls == 1) {
          start.complete();
          await release.future;
        }
        return countPostBlacklistMatches(posts, rules);
      },
    );
    await controller.refresh();
    final first = controller.setBlacklistedTags({'cat', 'dog'});
    await start.future;
    tags
      ..clear()
      ..add('dog');
    await controller.disableTag('cat');
    release.complete();
    await first;
    await controller.enableTag('cat');
    expect(calls, 2);
    expect(controller.tagCounts.value.keys, ['dog']);
    expect(controller.items, isEmpty);
  });

  test(
    'disposal prevents pending matches from reading URLs or publishing',
    () async {
      final start = Completer<void>();
      final release = Completer<void>();
      var reads = 0;
      final controller = PostGridController<Post>(
        fetcher: (_) => TaskEither.right(
          testPostResult([
            TestPost(id: 1, tags: const {'cat'}),
          ]),
        ),
        blacklistedTagsFetcher: () async => {'cat'},
        blacklistedUrlsFetcher: () async {
          reads++;
          return {};
        },
        blacklistCounter: (posts, rules) async {
          start.complete();
          await release.future;
          return countPostBlacklistMatches(posts, rules);
        },
        mountedChecker: () => true,
        duplicateTracker: PostDuplicateTracker<Post>(),
        onError: fail,
      );
      final first = controller.refresh();
      await start.future;
      controller.dispose();
      release.complete();
      await first;
      expect(reads, 0);
      expect(controller.tagCounts.value, isEmpty);
    },
  );

  for (final (queued, replaceQuery, failFirst) in [
    (0, false, false),
    (0, true, false),
    (1, false, false),
    (1, true, false),
    (2, false, false),
    (2, false, true),
  ]) {
    test(
      'newer visibility survives refresh unless replacing query=$replaceQuery '
      '(queued=$queued, stale error=$failFirst)',
      () async {
        final start = Completer<void>();
        final release = Completer<void>();
        var page = 0;
        final batches = <List<int>>[];
        final controller = PostGridController<Post>(
          fetcher: (_) => TaskEither(() async {
            if (++page == 2) {
              start.complete();
              await release.future;
              if (failFirst) throw StateError('Superseded fetch failed');
            }
            return Either.of(
              testPostResult([
                TestPost(id: page, tags: const {'cat'}),
              ]),
            );
          }),
          blacklistedTagsFetcher: () async => {'cat'},
          blacklistCounter: (posts, rules) async {
            batches.add([for (final post in posts) post.identity.$3]);
            return countPostBlacklistMatches(posts, rules);
          },
          mountedChecker: () => true,
          duplicateTracker: PostDuplicateTracker<Post>(),
          onError: fail,
        );
        addTearDown(controller.dispose);
        await controller.refresh();
        Future<void> request() => replaceQuery
            ? controller.replaceQuery(
                filter: const PostMediaFilter(),
                retainedFilter: const PostMediaFilter(),
              )
            : controller.refresh();
        final refresh = queued == 0 ? request() : controller.refresh();
        await start.future;
        final pending = [refresh, if (queued > 0) request()];
        await controller.disableTag('cat');
        // A later request joins the same queued pass after the choice.
        if (queued > 1) pending.add(request());
        release.complete();
        await Future.wait(pending);
        final replacement = queued == 0 ? 2 : 3;
        expect(page, replacement);
        expect(batches, [
          [1],
          [replacement],
        ]);
        expect(controller.activeFilters.value, {'cat': replaceQuery});
        expect(controller.items.map((post) => post.id), [
          if (!replaceQuery) replacement,
        ]);
        expect(controller.tagCounts.value['cat']!.single.$3, replacement);
      },
    );
  }

  for (final enabled in [false, true]) {
    test('only new posts need matching with rules enabled=$enabled', () async {
      final batches = <List<int>>[];
      var hiddenUrls = <String>{};
      var replaced = false;
      final controller = PostGridController<Post>(
        fetcher: (page) => TaskEither.right(
          PostResult<Post>(
            posts: [
              if (page > 1) TestPost(id: 1),
              for (final id in [page * 2 - 1, page * 2])
                TestPost(
                  id: id,
                  originalImageUrl: 'https://a.example/$id.jpg',
                  tags: {if (id.isOdd && !replaced) 'cat' else 'dog'},
                ),
            ],
            total: 6,
          ),
        ),
        blacklistedTagsFetcher: () async => {if (enabled) 'cat'},
        blacklistedUrlsFetcher: () async => hiddenUrls,
        blacklistCounter: (posts, rules) async {
          batches.add([for (final post in posts) post.identity.$3]);
          return countPostBlacklistMatches(posts, rules);
        },
        mountedChecker: () => true,
        duplicateTracker: PostDuplicateTracker<Post>(),
        onError: fail,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      final first = controller.tagCounts.value;
      await controller.fetchMore(immediately: true);
      await controller.fetchMore(immediately: true);
      expect(controller.visibleCount, enabled ? 3 : 6);
      if (!enabled) {
        expect(batches, isEmpty);
        return;
      }
      expect(first['cat'], hasLength(1));
      expect(controller.tagCounts.value['cat'], hasLength(3));
      hiddenUrls = {'https://a.example/2.jpg'};
      await controller.disableTag('cat');
      expect(controller.visibleCount, 5);
      await controller.enableTag('cat');
      expect(controller.items.map((post) => post.id), [4, 6]);
      expect(batches, [
        [1, 2],
        [3, 4],
        [5, 6],
      ]);

      hiddenUrls = {};
      await controller.setBlacklistedTags({'dog'});
      expect(batches.last, [1, 2, 3, 4, 5, 6]);
      expect(controller.items.map((post) => post.id), [1, 3, 5]);
      replaced = true;
      await controller.refresh();
      expect(batches.last, [1, 2]);
      expect(controller.items, isEmpty);
      expect(controller.tagCounts.value['dog'], hasLength(2));
    });
  }

  test(
    'a changed tag set invalidates previously counted matches',
    () async {
      final tags = {'cat'};
      final controller = _controller(
        [_post('a.example', tags)],
        tags: () async => {'cat', 'dog'},
      );
      await controller.refresh();
      expect(controller.items, isEmpty);
      tags
        ..clear()
        ..add('dog');
      await controller.disableTag('cat');
      expect(controller.items, isEmpty);
      expect(controller.tagCounts.value.keys, ['dog']);
    },
  );

  test(
    'removal revokes a pending count snapshot before it can restore posts',
    () async {
      final started = Completer<void>();
      final newerCount = Completer<void>();
      final release = Completer<void>();
      var counts = 0;
      final controller = _controller(
        [
          _post('a.example', {'cat'}),
        ],
        counter: (posts, rules) async {
          final result = countPostBlacklistMatches(posts, rules);
          if (++counts == 1) {
            started.complete();
            await release.future;
          } else {
            newerCount.complete();
          }
          return result;
        },
      );
      await controller.refresh();
      final old = controller.setBlacklistedTags({'cat'});
      await started.future;
      controller.remove([42], (post) => post.id);
      await newerCount.future;
      release.complete();
      await old;
      expect(controller.items, isEmpty);
      expect(controller.tagCounts.value, isEmpty);
    },
  );

  test(
    'out-of-order count completion keeps only the latest rule snapshot',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      var calls = 0;
      final controller = _controller(
        [
          _post('a.example', {'cat'}),
        ],
        counter: (posts, rules) async {
          final result = countPostBlacklistMatches(posts, rules);
          if (++calls == 1) {
            started.complete();
            await release.future;
          }
          return result;
        },
      );
      await controller.refresh();
      final oldUpdate = controller.setBlacklistedTags({'cat'});
      await started.future;
      await controller.setBlacklistedTags({'dog'});
      release.complete();
      await oldUpdate;
      expect(controller.tagCounts.value, isEmpty);
      expect(controller.items, hasLength(1));
      expect(controller.activeFilters.value, {'dog': true});
    },
  );

  test(
    'late lazy blacklist read cannot overwrite a live rule update',
    () async {
      final oldRead = Completer<Set<String>>();
      final controller = _controller([
        _post('a.example', {'cat'}),
      ], tags: () => oldRead.future);
      final refresh = controller.refresh();
      await controller.setBlacklistedTags({'cat'});
      oldRead.complete({'dog'});
      await refresh;
      expect(controller.blacklistedTags, {'cat'});
      expect(controller.items, isEmpty);
    },
  );

  test(
    'live rules normalize spelling and preserve unchanged disabled rules',
    () async {
      final controller = _controller([
        _post('a.example', {'cat'}),
      ]);
      await controller.refresh();
      await controller.setBlacklistedTags({'CaT'});
      expect(controller.items, isEmpty);
      expect(controller.visibleHiddenTags.value, [
        (name: 'cat', count: 1, active: true),
      ]);
      await controller.disableTag('cat');
      await controller.setBlacklistedTags({'CAT', 'dog'});
      expect(controller.items, hasLength(1));
      expect(controller.activeFilters.value, {'cat': false, 'dog': true});
      await controller.setBlacklistedTags({'dog'});
      expect(controller.activeFilters.value, {'dog': true});
      expect(controller.visibleHiddenTags.value, isEmpty);
    },
  );

  for (final bothMatch in [false, true]) {
    test(
      'equal numeric IDs keep distinct source matches ($bothMatch)',
      () async {
        final controller = _controller([
          _post('a.example', {'cat'}),
          _post('b.example', {if (bothMatch) 'cat' else 'dog'}),
        ]);
        await controller.refresh();
        await controller.setBlacklistedTags({'cat'});
        expect(controller.allItems, hasLength(2));
        expect(controller.items, hasLength(bothMatch ? 0 : 1));
        expect(
          countActiveBlacklistPosts(
            controller.tagCounts.value,
            controller.activeFilters.value,
          ),
          bothMatch ? 2 : 1,
        );
        if (!bothMatch) {
          expect(controller.items.single.origin.sourceHost, 'b.example');
        }
        await controller.disableAllTags();
        expect(controller.items, hasLength(2));
        expect(
          countActiveBlacklistPosts(
            controller.tagCounts.value,
            controller.activeFilters.value,
          ),
          0,
        );
      },
    );
  }

  test('older filter completion cannot publish over newer rules', () async {
    final started = Completer<void>();
    final oldUrls = Completer<Set<String>>();
    var requests = 0;
    final controller = _controller(
      [
        _post('a.example', {'cat'}),
      ],
      urls: () {
        if (++requests == 2) {
          started.complete();
          return oldUrls.future;
        }
        return Future.value({});
      },
    );
    await controller.refresh();
    final oldUpdate = controller.setBlacklistedTags({'cat'});
    await started.future;
    await controller.setBlacklistedTags({'dog'});
    expect(controller.items, hasLength(1));
    oldUrls.complete({''});
    await oldUpdate;
    expect(controller.items, hasLength(1));
    expect(controller.activeFilters.value, {'dog': true});
  });
}

Post _post(String host, Set<String> tags) => TestPost(
  id: 42,
  tags: tags,
  origin: PostOrigin.fromSource(
    booruType: BooruType.danbooru,
    booruId: 0,
    source: 'https://$host',
  ),
);

PostGridController<Post> _controller(
  List<Post> posts, {
  Future<Set<String>> Function()? urls,
  Future<Set<String>> Function()? tags,
  PostBlacklistCounter? counter,
}) {
  final controller = PostGridController<Post>(
    fetcher: (_) =>
        TaskEither.right(PostResult(posts: posts, total: posts.length)),
    blacklistedTagsFetcher: tags ?? () async => {},
    blacklistCounter: counter,
    blacklistedUrlsFetcher: urls,
    mountedChecker: () => true,
    duplicateTracker: PostDuplicateTracker(
      mode: DuplicateCheckMode.originAndId,
    ),
    onError: (_) {},
  );
  addTearDown(controller.dispose);
  return controller;
}
