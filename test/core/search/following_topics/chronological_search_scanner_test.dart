import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/search/following_topics/src/refresh/chronological_search_scanner.dart';
import 'package:boorusama/core/search/following_topics/types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';

import 'topic_test_utils.dart';

void main() {
  final uploadedAt = DateTime.utc(2026, 9, 14);

  test(
    'ordered tracking counts lower IDs ahead of the previous window',
    () async {
      final pages = <int>[];
      final result = await ChronologicalSearchScanner().scanOrderedWindow(
        previous: [90, 80],
        fetchPage: (page, _) async {
          pages.add(page);
          return Either.right(
            [
              for (final id in (page == 1 ? [75, 95] : [95, 90, 83]))
                testSearchPost(id, null),
            ].toResult(hasMore: true),
          );
        },
      ) as LoadedSearchSnapshot;
      expect(pages, [1, 2]);
      expect(result.orderedWindow?.ids, [75, 95, 90, 83]);
      expect(result.orderedWindow?.newCount, 2);
      expect(result.orderedWindow?.hasGap, isFalse);
    },
  );

  test(
    'ordered tracking bounds the scan and rebaselines a lost window',
    () async {
      final pages = <int>[];
      final result = await ChronologicalSearchScanner().scanOrderedWindow(
        previous: [90],
        fetchPage: (page, _) async {
          pages.add(page);
          return Either.right(
            [testSearchPost(page, null)].toResult(hasMore: true),
          );
        },
      ) as LoadedSearchSnapshot;
      expect(pages, [1, 2, 3]);
      expect(result.orderedWindow?.ids, [1, 2, 3]);
      expect(result.orderedWindow?.newCount, 0);
      expect(result.orderedWindow?.hasGap, isTrue);
    },
  );

  test(
    'an ordered feed fills beyond overlap and handles failed continuations',
    () async {
      final scanner = ChronologicalSearchScanner();
      final pages = <int>[];
      final result = await scanner.scanOrderedWindow(
        previous: [100],
        snapshotLimit: 48,
        fetchPage: (page, _) async {
          pages.add(page);
          return Either.right(
            [
              for (var i = 0; i < 24; i++)
                testSearchPost(124 - page * 24 - i, null),
            ].toResult(hasMore: true),
          );
        },
      ) as LoadedSearchSnapshot;
      expect(pages, [1, 2]);
      expect(result.posts, hasLength(48));
      expect(result.orderedWindow?.newCount, 0);

      final incomplete = await scanner.scanOrderedWindow(
        previous: const [],
        snapshotLimit: 48,
        fetchPage: (page, _) async => page == 1
            ? Either.right([testSearchPost(40, null)].toResult(hasMore: true))
            : Either.left(SearchRefreshErrorKind.network),
      );
      expect(
        incomplete,
        const FailedSearchScan(SearchRefreshErrorKind.network),
      );
    },
  );

  test(
    'a feed fills across six short pages and stops if pagination repeats',
    () async {
      final scanner = ChronologicalSearchScanner();
      final pages = <int>[];
      Future<SearchScanResult> scan({required bool repeat}) =>
          scanner.scanOrderedWindow(
            previous: null,
            snapshotLimit: 48,
            fetchPage: (page, _) async {
              pages.add(page);
              final start = repeat && page == 5 ? 24 : (page - 1) * 8;
              return Either.right(
                [
                  for (var id = start + 1; id <= start + 8; id++)
                    testSearchPost(id, null),
                ].toResult(hasMore: page < 6),
              );
            },
          );

      final filled = await scan(repeat: false) as LoadedSearchSnapshot;
      expect(filled.posts, hasLength(48));
      expect(pages, [1, 2, 3, 4, 5, 6]);
      pages.clear();
      expect(
        await scan(repeat: true),
        const FailedSearchScan(SearchRefreshErrorKind.pagination),
      );
      expect(pages, [1, 2, 3, 4, 5]);
    },
  );

  for (final c in [
    (total: 2, hasMore: false, maxPage: null),
    (total: 50000, hasMore: true, maxPage: null),
    (total: 50000, hasMore: true, maxPage: 1),
  ]) {
    test(
      'loads one bounded snapshot for ${c.total} results with continuation ${c.hasMore} and cap ${c.maxPage}',
      () async {
        final requests = <(int, int)>[];
        final posts = [
          testSearchPost(2, uploadedAt),
          testSearchPost(1, uploadedAt),
        ];
        final result = await ChronologicalSearchScanner().scanSnapshot(
          fetchPage: (page, limit) async {
            requests.add((page, limit));
            return Either.right(
              PostResult(
                posts: posts,
                total: c.total,
                hasMore: c.hasMore,
                maxPage: c.maxPage,
              ),
            );
          },
        );
        expect(requests, [(1, 50)]);
        expect(result, LoadedSearchSnapshot(posts));
      },
    );
  }

  test(
    'limits processing when a server returns more than the requested budget',
    () async {
      final posts = [
        for (var id = 100; id > 0; id--) testSearchPost(id, uploadedAt),
        testSearchPost(0, null),
      ];
      final result = await ChronologicalSearchScanner().scanSnapshot(
        fetchPage: (_, _) async => Either.right(posts.toResult()),
      );
      expect((result as LoadedSearchSnapshot).posts.map((post) => post.id), [
        for (var id = 100; id > 50; id--) id,
      ]);
    },
  );

  test('uses a site limit and walks bounded full delta pages', () async {
    final seen = <(int, int)>[];
    final result = await ChronologicalSearchScanner().scanSnapshot(
      requestLimit: 100,
      maxPages: 3,
      fetchPage: (page, limit) async {
        seen.add((page, limit));
        final count = page == 3 ? 12 : 100;
        return Either.right(
          PostResult(
            total: null,
            posts: [
              for (var index = 0; index < count; index++)
                testSearchPost(1000 - ((page - 1) * 100 + index), uploadedAt),
            ],
            hasMore: page < 3,
          ),
        );
      },
    );
    expect(seen, [(1, 100), (2, 100), (3, 100)]);
    final posts = (result as LoadedSearchSnapshot).posts;
    expect(posts, hasLength(212));
    expect(posts.first.id, 1000);
    expect(posts.last.id, 789);
  });

  test('a later-page failure preserves the atomic snapshot contract', () async {
    final result = await ChronologicalSearchScanner().scanSnapshot(
      requestLimit: 100,
      maxPages: 3,
      fetchPage: (page, _) async => page == 1
          ? Either.right(
              PostResult(
                total: null,
                posts: [
                  for (var id = 200; id > 100; id--)
                    testSearchPost(id, uploadedAt),
                ],
                hasMore: true,
              ),
            )
          : Either.left(SearchRefreshErrorKind.network),
    );
    expect(result, const FailedSearchScan(SearchRefreshErrorKind.network));
  });

  test(
    'reports a lower bound when a full response is cut off by the budget',
    () async {
      final result = await ChronologicalSearchScanner().scanSnapshot(
        requestLimit: 2,
        fetchPage: (_, limit) async => Either.right(
          PostResult(
            total: null,
            posts: [
              testSearchPost(3, uploadedAt),
              testSearchPost(2, uploadedAt),
            ],
            hasMore: true,
          ),
        ),
      );
      expect((result as LoadedSearchSnapshot).truncated, isTrue);
    },
  );

  test('keeps distinct posts with equal timestamps in a snapshot', () async {
    final posts = [
      testSearchPost(2, uploadedAt),
      testSearchPost(1, uploadedAt),
    ];
    final result = await ChronologicalSearchScanner().scanSnapshot(
      fetchPage: (_, _) async =>
          Either.right([posts.first, ...posts].toResult()),
    );
    expect(result, LoadedSearchSnapshot(posts));
  });

  test('rejects a snapshot with an unknown upload time', () async {
    final result = await ChronologicalSearchScanner().scanSnapshot(
      fetchPage: (_, _) async =>
          Either.right([testSearchPost(1, null)].toResult()),
    );
    expect(result, const FailedSearchScan(SearchRefreshErrorKind.unsupported));
  });

  test('keeps site order when upload timestamps differ slightly', () async {
    final posts = [
      testSearchPost(2, uploadedAt),
      testSearchPost(1, uploadedAt.add(const Duration(seconds: 1))),
    ];
    expect(
      await ChronologicalSearchScanner().scanSnapshot(
        fetchPage: (_, _) async => Either.right(posts.toResult()),
      ),
      LoadedSearchSnapshot(posts),
    );
  });

  test('keeps posts with upload times in different timezones', () async {
    final posts = [
      testSearchPost(2, DateTime.parse('2026-09-14T12:00:00+02:00')),
      testSearchPost(1, DateTime.parse('2026-09-14T11:00:00+02:00')),
    ];
    expect(
      await ChronologicalSearchScanner().scanSnapshot(
        fetchPage: (_, _) async => Either.right(posts.toResult()),
      ),
      LoadedSearchSnapshot(posts),
    );
  });

  test('accepts an empty snapshot without requesting later pages', () async {
    var calls = 0;
    final result = await ChronologicalSearchScanner().scanSnapshot(
      fetchPage: (_, _) async {
        calls++;
        return Either.right(PostResult.empty());
      },
    );
    expect(calls, 1);
    expect(result, const LoadedSearchSnapshot([]));
  });

  test('returns a failed fetch without a usable snapshot', () async {
    expect(
      await ChronologicalSearchScanner().scanSnapshot(
        fetchPage: (_, _) async => Either.left(SearchRefreshErrorKind.network),
      ),
      const FailedSearchScan(SearchRefreshErrorKind.network),
    );
  });
}
