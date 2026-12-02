import 'package:collection/collection.dart';

import '../../../../boorus/booru/types.dart';
import '../../../../posts/post/types.dart';
import '../types/following_topic.dart';
import '../types/feed_history_end.dart';

typedef FeedSourcePageFetcher = Future<PostResult<Post>> Function(
  FollowingTopic source,
  int page,
);

class FeedHistorySession {
  FeedHistorySession({
    required List<FollowingTopic> sources,
    required List<Post> recent,
    required FeedSourcePageFetcher fetchPage,
    this.confirmExhaustion,
    this.onExhausted,
  }) : _cursors = [
         for (final (index, source) in sources.indexed)
           _FeedCursor(source, index, recent),
       ],
       _recent = List.unmodifiable(recent),
       _fetchPage = fetchPage,
       _knownIds = recent.map(_postIdentity).toSet(),
       _oldestRecent = recent.map((post) => post.createdAt).nonNulls.lastOrNull;

  final List<_FeedCursor> _cursors;
  final List<Post> _recent;
  final FeedSourcePageFetcher _fetchPage;
  final bool Function(FollowingTopic, int, PostResult<Post>)? confirmExhaustion;
  final Future<void> Function(FollowingTopic, FeedHistoryEnd)? onExhausted;
  final Set<String> _knownIds;
  final DateTime? _oldestRecent;
  final Map<int, PostResult<Post>> _loadedPages = {};
  final List<Post> _pendingPosts = [];
  final _sitePositions = <String, (int, int)>{};
  var _initialized = false;
  var recoveryRevision = 0;
  var _disposed = false;

  Set<String> get unavailableSourceIds => {
    for (final cursor in _cursors)
      if (cursor.failure != null) cursor.source.id,
  };

  bool get coverageIncomplete => unavailableSourceIds.isNotEmpty;

  Set<String> get exhaustedSourceIds => {
    for (final cursor in _cursors)
      if (cursor.confirmedEnd &&
          cursor.failure == null &&
          cursor.current == null)
        cursor.source.id,
  };

  bool get exhausted =>
      _cursors.isNotEmpty && exhaustedSourceIds.length == _cursors.length;

  void allowRecovery() {
    if (_disposed) return;
    recoveryRevision++;
    for (final cursor in _cursors) {
      if (cursor.failure != null) {
        cursor.hasMore = true;
        cursor.confirmedEnd = false;
      }
      cursor.failure = null;
    }
    for (final entry in _loadedPages.entries.toList()) {
      if (entry.key == 1) continue;
      if (entry.value.posts.isEmpty) {
        _loadedPages.remove(entry.key);
      } else {
        _loadedPages[entry.key] = entry.value.copyWith(hasMore: () => true);
      }
    }
  }

  void dispose() {
    _disposed = true;
    _pendingPosts.clear();
    _loadedPages.clear();
    _sitePositions.clear();
  }

  int comparePosts(Post left, Post right) {
    final dated = _compareDateAvailability(left, right);
    if (dated != 0) return dated;
    final a = _sitePositions[_postIdentity(left)];
    final b = _sitePositions[_postIdentity(right)];
    if (a != null || b != null) {
      if (a == null) return 1;
      if (b == null) return -1;
      final source = a.$1.compareTo(b.$1);
      return source == 0 ? a.$2.compareTo(b.$2) : source;
    }
    return compareFeedHistoryPosts(left, right);
  }

  Future<PostResult<Post>> load(int page) async {
    if (_disposed) throw StateError('Feed history session closed');
    if (_loadedPages[page] case final result?) return result;
    if (page == 1 && _recent.isNotEmpty) {
      return _loadedPages[page] = PostResult(
        posts: _recent,
        total: null,
        hasMore: _cursors.any(
          (cursor) => cursor.failure == null && cursor.hasMore,
        ),
      );
    }
    if (!_initialized) {
      _initialized = true;
      await _fillEmptyCursors();
    }
    final posts = _pendingPosts;
    while (posts.length < 50) {
      await _fillEmptyCursors();
      final available = _cursors
          .where((cursor) => cursor.current != null)
          .toList();
      if (available.isEmpty) break;
      available.sort((left, right) {
        final a = left.current!;
        final b = right.current!;
        final dated = _compareDateAvailability(a, b);
        if (dated != 0) return dated;
        return a.createdAt == null
            ? left.index.compareTo(right.index)
            : compareFeedHistoryPosts(a, b);
      });
      final cursor = available.first;
      final post = cursor.current!;
      cursor.offset++;
      final identity = _postIdentity(post);
      final date = post.createdAt;
      if (date == null) {
        final position = cursor.sitePosition++;
        final prior = _sitePositions[identity];
        if (prior == null || cursor.index < prior.$1) {
          _sitePositions[identity] = (cursor.index, position);
        }
      }
      if (_knownIds.add(identity) &&
          (date == null ||
              _oldestRecent == null ||
              !date.isAfter(_oldestRecent))) {
        posts.add(post);
      }
    }
    final result = PostResult<Post>(
      posts: List.unmodifiable(posts),
      total: null,
      hasMore: _cursors.any(
        (cursor) =>
            cursor.failure == null &&
            (cursor.hasMore || cursor.current != null),
      ),
    );
    posts.clear();
    return _loadedPages[page] = result;
  }

  Future<void> _fillEmptyCursors() async {
    if (_disposed) throw StateError('Feed history session closed');
    final pending = _cursors
        .where(
          (cursor) =>
              cursor.hasMore &&
              cursor.current == null &&
              cursor.failure == null,
        )
        .toList();
    var next = 0;
    Future<void> worker() async {
      while (!_disposed && next < pending.length) {
        final cursor = pending[next++];
        try {
          final result = await _fetchPage(cursor.source, cursor.page);
          if (_disposed) return;
          final confirmed =
              confirmExhaustion?.call(cursor.source, cursor.page, result) ??
              false;
          if (result.posts.any(
            (post) =>
                post.createdAt == null &&
                post.origin.booruType != BooruType.rule34video,
          )) {
            throw StateError('History dates unavailable');
          }
          if (result.posts.isNotEmpty &&
              result.posts.every(
                (post) => cursor.seenSourceIds.contains(_postIdentity(post)),
              )) {
            throw StateError('History pagination did not advance');
          }
          cursor.posts = result.posts.toList();
          // Rule34Video listing order is the only chronology it supplies.
          if (cursor.posts.every((post) => post.createdAt != null)) {
            cursor.posts.sort(compareFeedHistoryPosts);
          }
          cursor.offset = 0;
          if (cursor.posts.isNotEmpty) {
            cursor.oldestIdentity = _postIdentity(cursor.posts.last);
          }
          cursor.hasMore = result.hasMore ?? result.posts.isNotEmpty;
          final boundary = cursor.source.historyEnd?.oldestPostIdentity;
          final reachedBoundary =
              boundary != null &&
              cursor.posts.any((post) => _postIdentity(post) == boundary);
          if (confirmed || reachedBoundary) {
            cursor.hasMore = false;
            cursor.confirmedEnd = true;
            if (confirmed) {
              await onExhausted?.call(
                cursor.source,
                FeedHistoryEnd(oldestPostIdentity: cursor.oldestIdentity),
              );
              if (_disposed) return;
            }
          } else if (confirmExhaustion != null &&
              (cursor.posts.isEmpty ||
                  !cursor.hasMore ||
                  (result.maxPage != null && cursor.page >= result.maxPage!))) {
            // A limit, filtered response or unknown stop is recoverable and
            // never masquerades as a persisted history end.
            throw StateError('History continuation unavailable');
          }
          if (cursor.posts.isEmpty) cursor.hasMore = false;
          cursor.seenSourceIds.addAll(result.posts.map(_postIdentity));
          cursor.page++;
        } catch (error, stackTrace) {
          if (_disposed) return;
          cursor.failure = (error, stackTrace);
        }
      }
    }

    await Future.wait([
      for (var index = 0; index < 3 && index < pending.length; index++)
        worker(),
    ]);
    if (_disposed) throw StateError('Feed history session closed');
  }
}

String _postIdentity(Post post) {
  final origin = post.origin;
  final site = origin.sourceHost.isEmpty
      ? 'profile:${origin.profileIdHint ?? origin.booruId}'
      : '${origin.booruType.id}:${origin.sourceHost}';
  return '$site:${post.id}';
}

class _FeedCursor {
  _FeedCursor(this.source, this.index, List<Post> recent) {
    final end = source.historyEnd;
    if (end != null &&
        (end.oldestPostIdentity == null ||
            recent.any(
              (post) => _postIdentity(post) == end.oldestPostIdentity,
            ))) {
      hasMore = false;
      confirmedEnd = true;
    }
  }

  final FollowingTopic source;
  final int index;
  var sitePosition = 0;
  var page = 1;
  var offset = 0;
  var hasMore = true;
  var confirmedEnd = false;
  String? oldestIdentity;
  final seenSourceIds = <String>{};
  List<Post> posts = const [];
  (Object, StackTrace)? failure;

  Post? get current => offset < posts.length ? posts[offset] : null;
}

int _compareDateAvailability(Post left, Post right) =>
    (left.createdAt == null ? 1 : 0).compareTo(right.createdAt == null ? 1 : 0);

/// Deterministic across sources with colliding numeric post IDs.
int compareFeedHistoryPosts(Post left, Post right) {
  final date = (right.createdAt ?? DateTime(1970)).compareTo(
    left.createdAt ?? DateTime(1970),
  );
  if (date != 0) return date;
  final id = right.id.compareTo(left.id);
  if (id != 0) return id;
  final site = left.origin.sourceHost.compareTo(right.origin.sourceHost);
  return site != 0
      ? site
      : left.origin.booruType.id.compareTo(right.origin.booruType.id);
}
