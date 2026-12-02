// Package imports:
import 'package:equatable/equatable.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../../posts/post/types.dart';
import '../types/search_refresh.dart';

typedef SearchRefreshPageFetcher =
    Future<Either<SearchRefreshErrorKind, PostResult<Post>>> Function(
      int page,
      int limit,
    );

sealed class SearchScanResult extends Equatable {
  const SearchScanResult();
}

final class LoadedSearchSnapshot extends SearchScanResult {
  const LoadedSearchSnapshot(
    this.posts, {
    this.truncated = false,
    this.orderedWindow,
  });

  final List<Post> posts;
  final bool truncated;
  final OrderedSearchWindow? orderedWindow;

  @override
  List<Object?> get props => [posts, truncated, orderedWindow];
}

final class FailedSearchScan extends SearchScanResult {
  const FailedSearchScan(this.kind);

  final SearchRefreshErrorKind kind;

  @override
  List<Object?> get props => [kind];
}

class ChronologicalSearchScanner {
  ChronologicalSearchScanner({this.pageSize = 50})
    : assert(pageSize > 0, 'pageSize must be positive');

  final int pageSize;

  Future<SearchScanResult> scanOrderedWindow({
    required SearchRefreshPageFetcher fetchPage,
    required List<int>? previous,
    int? snapshotLimit,
  }) async {
    final prior = previous?.toSet();
    final posts = <int, Post>{};
    int? firstOverlap;
    var hasMore = false;

    const nativePageSize = 24;
    // Every advancing page contributes at least one post to a full snapshot.
    // The site's page size does not guarantee the number of usable cards.
    for (var page = 1; snapshotLimit != null || page <= 3; page++) {
      final result = await fetchPage(page, nativePageSize);
      final failure = result.fold<SearchRefreshErrorKind?>(
        (error) => error,
        (_) => null,
      );
      if (failure != null) return FailedSearchScan(failure);
      final chunk = result.fold(
        (_) => throw StateError('Unchecked search failure'),
        (data) => data,
      );
      final previousCount = posts.length;
      for (final post in chunk.posts) {
        if (prior?.contains(post.id) ?? false) firstOverlap ??= posts.length;
        posts.putIfAbsent(post.id, () => post);
      }
      hasMore = chunk.hasMore ?? false;
      if (!hasMore) break;
      if (snapshotLimit != null && previousCount == posts.length) {
        return const FailedSearchScan(SearchRefreshErrorKind.pagination);
      }
      final unreadComplete =
          page >= 3 || (prior?.isEmpty ?? true) || firstOverlap != null;
      if (unreadComplete &&
          (snapshotLimit == null || posts.length >= snapshotLimit)) {
        break;
      }
    }

    final gap =
        (prior?.isNotEmpty ?? false) &&
        firstOverlap == null &&
        posts.isNotEmpty;
    final newCount = prior == null || gap ? 0 : firstOverlap ?? posts.length;
    return LoadedSearchSnapshot(
      List.unmodifiable(posts.values),
      truncated: newCount > 0 && prior!.isEmpty && hasMore,
      orderedWindow: (
        ids: List.unmodifiable(posts.keys.take(50)),
        newCount: newCount,
        hasGap: gap,
      ),
    );
  }

  Future<SearchScanResult> scanSnapshot({
    required SearchRefreshPageFetcher fetchPage,
    int? requestLimit,
    int maxPages = 1,
  }) async {
    final limit = requestLimit ?? pageSize;
    if (limit < 1 || maxPages < 1) {
      throw ArgumentError(
        'Snapshot request limit and page count must be positive',
      );
    }
    final posts = <Post>[];
    final seenIds = <int>{};
    var truncated = false;
    for (var pageNumber = 1; pageNumber <= maxPages; pageNumber++) {
      final result = await fetchPage(pageNumber, limit);
      SearchRefreshErrorKind? failure;
      final page = result.fold<PostResult<Post>?>(
        (error) {
          failure = error;
          return null;
        },
        (value) => value,
      );
      if (failure case final error?) return FailedSearchScan(error);
      final chunk = page!;
      for (final post in chunk.posts.take(limit)) {
        if (post.createdAt == null) {
          return const FailedSearchScan(SearchRefreshErrorKind.unsupported);
        }
        if (seenIds.add(post.id)) posts.add(post);
      }
      // An unknown continuation on a full final page means the count is a
      // lower bound; never claim that the complete delta was enumerated.
      final mayContinue =
          chunk.posts.length >= limit &&
          (chunk.hasMore ?? true) &&
          (chunk.maxPage == null || pageNumber < chunk.maxPage!);
      if (pageNumber == maxPages && mayContinue) truncated = true;
      if (!mayContinue) break;
    }
    return LoadedSearchSnapshot(
      List.unmodifiable(posts),
      truncated: truncated,
    );
  }
}
