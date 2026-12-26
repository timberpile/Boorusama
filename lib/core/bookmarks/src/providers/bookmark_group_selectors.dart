import 'package:foundation/performance.dart';

// Package imports:
import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';

// Project imports:
import '../../../local_media/local_media_reference.dart';
import '../../../posts/post/types.dart';
import '../types/bookmark.dart';
import '../types/bookmark_library_state.dart';
import '../types/bookmark_picker_request.dart';
import '../types/bookmark_record_fields.dart';
import '../types/bookmark_search_token.dart';
import '../types/bookmark_view.dart';
import 'bookmark_shuffle_provider.dart';

// Append choices so any existing ordinal consumers retain their meaning.
enum BookmarkSortType {
  newestUpload,
  oldestUpload,
  newest,
  oldest,
  random,
  scoreDescending,
  scoreAscending,
}

/// Transfer omits local-only sourceUrl, so imported records use portable origins.
String? bookmarkSourceHost(PostBookmark bookmark) =>
    bookmark.post.booruData is LocalMediaPostData
    ? LocalMediaReference.namespace
    : _bookmarkSourceHostFromUrl(bookmark.sourceUrl) ??
          _bookmarkSourceHostFromUrl(bookmark.post.origin.sourceHost);

/// Pixiv artwork links use the web host and Pixiv profiles use the apex host.
/// Group these hosts in the source filter without changing persisted identities.
String canonicalBookmarkSourceHost(String host) => switch (host.toLowerCase()) {
  'pixiv.net' || 'www.pixiv.net' => 'pixiv.net',
  _ => host,
};

String? _bookmarkSourceHostFromUrl(String source) {
  final host = Uri.tryParse(
    source.contains('://') ? source : 'https://$source',
  )?.host.toLowerCase();
  return host == null || host.isEmpty
      ? null
      : canonicalBookmarkSourceHost(host);
}

/// The source picker supplies hosts, independent of URL paths and ports.
bool bookmarkSourceMatchesHost(String source, String selectedHost) {
  if (source == LocalMediaReference.namespace ||
      selectedHost == LocalMediaReference.namespace) {
    return source == selectedHost;
  }
  final host = _bookmarkSourceHostFromUrl(source);
  final target = selectedHost.contains('://')
      ? _bookmarkSourceHostFromUrl(selectedHost)
      : canonicalBookmarkSourceHost(selectedHost.toLowerCase());
  return host != null && host == target;
}

/// Resolve dates once before sorting, rather than scanning groups in every
/// comparison. All uses current memberships: latest for Newest, earliest for
/// Oldest. Missing legacy dates retain their creation-time migration fallback.
Map<int, DateTime>? bookmarkMembershipDates({
  required BookmarkLibraryState state,
  required BookmarkView view,
  required BookmarkSortType sortType,
}) {
  if (sortType != BookmarkSortType.newest &&
      sortType != BookmarkSortType.oldest) {
    return null;
  }
  if (view.kind == BookmarkViewKind.group) {
    return state.groupsById[view.groupId]?.addedAt;
  }
  final oldest = sortType == BookmarkSortType.oldest;
  if (view.kind == BookmarkViewKind.subtree) {
    final projection = state.subtreeProjection(view.groupId!);
    return oldest ? projection.earliestAddedAt : projection.latestAddedAt;
  }
  final dates = <int, DateTime>{};
  for (final group in state.groups) {
    if (view.kind == BookmarkViewKind.all &&
        state.mirrors.isReceived(group.id)) {
      continue;
    }
    for (final id in group.bookmarkIds) {
      final date =
          group.addedAt[id] ??
          switch (state.byId[id]) {
            final record? => bookmarkCreatedAt(record),
            null => null,
          };
      if (date == null) continue;
      final previous = dates[id];
      if (previous == null ||
          (oldest ? date.isBefore(previous) : date.isAfter(previous))) {
        dates[id] = date;
      }
    }
  }
  return dates;
}

List<PostBookmark> selectBookmarks({
  required BookmarkLibraryState state,
  required BookmarkView view,
  required List<String> selectedTags,
  required BookmarkSortType sortType,
  String? selectedBooruUrl,
  BookmarkShuffleState? shuffleState,
  Map<int, DateTime>? addedAt,
  Set<int>? availablePostIds,
}) {
  return performanceRecorder.measureSync(PerfOperation.bookmarkSelect, () {
    final groupIds = view.kind == BookmarkViewKind.all
        ? const <int>{}
        : state.bookmarkIdsForView(view);
    final inView = switch (view.kind) {
      BookmarkViewKind.all => state.localItems,
      BookmarkViewKind.group || BookmarkViewKind.subtree =>
        state.items
            .where(
              // Keep library order (including seeded shuffle input) without
              // normalizing every post's already indexed bookmark identity.
              (bookmark) =>
                  groupIds.contains(bookmark.id) &&
                  state.bookmarksById.containsKey(bookmark.id),
            )
            .toList(),
    };

    return filterBookmarks(
      bookmarks: availablePostIds == null
          ? inView
          : inView
                .where((bookmark) => availablePostIds.contains(bookmark.id))
                .toList(),
      selectedTags: selectedTags,
      sortType: sortType,
      selectedBooruUrl: selectedBooruUrl,
      shuffleState: shuffleState,
      addedAt:
          addedAt ??
          bookmarkMembershipDates(
            state: state,
            view: view,
            sortType: sortType,
          ),
    );
  }, items: state.items.length);
}

List<PostBookmark> selectBookmarkPreviews({
  required BookmarkLibraryState state,
  required BookmarkView view,
  required BookmarkSortType sortType,
  BookmarkShuffleState? shuffleState,
  Set<int>? availablePostIds,
}) {
  // Malformed rows retain the full selector's legacy behavior. All-view random
  // ordering still belongs to the full selector; group covers sample members.
  if ((sortType == BookmarkSortType.random &&
          view.kind == BookmarkViewKind.all) ||
      state.bookmarksById.length != state.items.length) {
    return selectBookmarks(
      state: state,
      view: view,
      selectedTags: const [],
      sortType: sortType,
      shuffleState: shuffleState,
      availablePostIds: availablePostIds,
    ).take(4).toList();
  }

  final groupIds = view.kind == BookmarkViewKind.all
      ? const <int>{}
      : state.bookmarkIdsForView(view);
  final candidates =
      switch (view.kind) {
        BookmarkViewKind.all => state.localItems,
        BookmarkViewKind.group || BookmarkViewKind.subtree =>
          groupIds
              .map((id) => state.bookmarksById[id])
              .whereType<PostBookmark>(),
      }.where(
        (bookmark) =>
            availablePostIds == null || availablePostIds.contains(bookmark.id),
      );
  return performanceRecorder.measureSync(
    PerfOperation.bookmarkSelect,
    () {
      if (sortType == BookmarkSortType.random) {
        return _sampleGroupPreviews(
          candidates,
          shuffleState?.seed ?? _defaultPreviewShuffle.seed!,
        );
      }
      final compare = _bookmarkComparator(
        sortType,
        addedAt: bookmarkMembershipDates(
          state: state,
          view: view,
          sortType: sortType,
        ),
      );
      final best = <PostBookmark>[];
      for (final candidate in candidates) {
        var index = 0;
        while (index < best.length && compare(best[index], candidate) <= 0) {
          index++;
        }
        if (index >= 4) continue;
        best.insert(index, candidate);
        if (best.length > 4) best.removeLast();
      }
      return best;
    },
    items: view.kind == BookmarkViewKind.all
        ? state.items.length
        : groupIds.length,
  );
}

// Keep unseeded group covers stable for this session, including after unrelated
// library publications. An explicit Shuffle supplies a new seed.
final _defaultPreviewShuffle = const BookmarkShuffleState().withNewShuffle();

List<PostBookmark> _sampleGroupPreviews(
  Iterable<PostBookmark> candidates,
  int seed,
) {
  final best = <({int rank, int id, PostBookmark bookmark})>[];
  for (final bookmark in candidates) {
    final id = bookmark.id;
    final rank = _previewRank(id, seed);
    // Once full, almost every later rank loses. Avoid walking all four entries
    // merely to reject it; insertion still handles the occasional better rank.
    if (best.length == 4 &&
        (rank > best.last.rank ||
            (rank == best.last.rank && id > best.last.id))) {
      continue;
    }
    var index = 0;
    while (index < best.length &&
        (best[index].rank < rank ||
            (best[index].rank == rank && best[index].id < id))) {
      index++;
    }
    if (index >= 4) continue;
    best.insert(index, (rank: rank, id: id, bookmark: bookmark));
    if (best.length > 4) best.removeLast();
  }
  return [for (final entry in best) entry.bookmark];
}

int _previewRank(int id, int seed) {
  // Jenkins mixing with bounded shifts keeps native and Web integer behavior
  // identical. Rank by local ID so set iteration order cannot change covers.
  var hash = (id ^ seed) & 0x1fffffff;
  hash = (hash + ((hash & 0x0007ffff) << 10)) & 0x1fffffff;
  hash ^= hash >> 6;
  hash = (hash + ((hash & 0x03ffffff) << 3)) & 0x1fffffff;
  hash ^= hash >> 11;
  return (hash + ((hash & 0x00003fff) << 15)) & 0x1fffffff;
}

List<PostBookmark> filterBookmarks({
  required List<PostBookmark> bookmarks,
  required List<String> selectedTags,
  required BookmarkSortType sortType,
  String? selectedBooruUrl,
  BookmarkShuffleState? shuffleState,
  Map<int, DateTime>? addedAt,
}) {
  final sorted = matchingBookmarks(
    bookmarks: bookmarks,
    selectedTags: selectedTags,
    selectedBooruUrl: selectedBooruUrl,
  ).sorted(_bookmarkComparator(sortType, addedAt: addedAt));

  if (sortType != BookmarkSortType.random) return sorted;
  final activeShuffleState = shuffleState?.seed != null
      ? shuffleState!
      : BookmarkShuffleState.sessionDefault;
  return activeShuffleState.applyShuffleToList(
    sorted,
    key: (item) => ('post', item.localId).toString(),
  );
}

/// The same source/tag scope without sorting or shuffling, for summary counts.
Iterable<PostBookmark> matchingBookmarks({
  required Iterable<PostBookmark> bookmarks,
  required List<String> selectedTags,
  String? selectedBooruUrl,
}) {
  final filters = selectedTags
      .map(BookmarkSearchToken.parse)
      .where((token) => token.tag.isNotEmpty)
      .toList();
  bool matchesTags(PostBookmark bookmark) {
    final tags = bookmark.tags.map(canonicalBookmarkTag).toSet();
    return filters.every(
      (token) => tags.contains(token.tag) != token.isNegative,
    );
  }

  return selectedBooruUrl == null && selectedTags.isEmpty
      ? bookmarks
      : bookmarks.where(
          (bookmark) =>
              (selectedBooruUrl == null ||
                  bookmarkSourceMatchesHost(
                    bookmarkSourceHost(bookmark) ?? '',
                    selectedBooruUrl,
                  )) &&
              (filters.isEmpty || matchesTags(bookmark)),
        );
}

Comparator<PostBookmark> _bookmarkComparator(
  BookmarkSortType sortType, {
  Map<int, DateTime>? addedAt,
}) =>
    (a, b) => switch (sortType) {
      BookmarkSortType.newestUpload => _compareUploadDate(
        a,
        b,
        newestFirst: true,
      ),
      BookmarkSortType.oldestUpload => _compareUploadDate(
        a,
        b,
        newestFirst: false,
      ),
      BookmarkSortType.newest => _compareBookmarkDate(b, a, addedAt),
      BookmarkSortType.oldest => _compareBookmarkDate(a, b, addedAt),
      BookmarkSortType.random => 0,
      BookmarkSortType.scoreDescending => _compareScore(a, b, descending: true),
      BookmarkSortType.scoreAscending => _compareScore(a, b, descending: false),
    };

int _compareScore(PostBookmark a, PostBookmark b, {required bool descending}) {
  // Legacy bookmarks without score metadata already decode to zero. Do not
  // fetch posts to improve local sorting or rewrite their stored snapshots.
  final score = a.post.score.compareTo(b.post.score);
  if (score != 0) return descending ? -score : score;
  return a.id.compareTo(b.id);
}

int _compareBookmarkDate(
  PostBookmark a,
  PostBookmark b,
  Map<int, DateTime>? addedAt,
) {
  final byDate = (addedAt?[a.id] ?? a.createdAt).compareTo(
    addedAt?[b.id] ?? b.createdAt,
  );
  // Several imported bookmarks can share the clock/storage's time precision.
  // Local IDs retain their insertion order without inventing creation times.
  return byDate != 0 ? byDate : a.id.compareTo(b.id);
}

// Known upload dates always precede missing dates in both directions. A
// stable site+post-ID fallback avoids comparing unrelated sites' ID sequences.
int _compareUploadDate(
  PostBookmark a,
  PostBookmark b, {
  required bool newestFirst,
}) {
  final aDate = a.post.createdAt;
  final bDate = b.post.createdAt;
  if (aDate == null && bDate != null) return 1;
  if (aDate != null && bDate == null) return -1;
  if (aDate != null && bDate != null) {
    final byDate = aDate.compareTo(bDate);
    if (byDate != 0) return newestFirst ? -byDate : byDate;
  }

  final bySite = a.post.origin.sourceHost.compareTo(b.post.origin.sourceHost);
  if (bySite != 0) return newestFirst ? -bySite : bySite;

  final byPostId = a.post.id.compareTo(b.post.id);
  if (byPostId != 0) return newestFirst ? -byPostId : byPostId;

  return a.id.compareTo(b.id);
}

class BookmarkMembershipPresentation extends Equatable {
  const BookmarkMembershipPresentation({
    required this.isBookmarked,
    required this.namedGroupCount,
  });

  final bool isBookmarked;
  final int namedGroupCount;

  @override
  List<Object?> get props => [
    isBookmarked,
    namedGroupCount,
  ];
}

/// Received groups keep the record visible but never count as local saves.
Set<String> _localMemberships(
  BookmarkLibraryState state,
  Set<String> memberships,
) => state.mirrors.owners.isEmpty
    ? memberships
    : memberships.where((id) => !state.mirrors.isReceived(id)).toSet();

/// Only writable destinations count towards a saved indicator. The picker
/// still needs the original record, even when all memberships are received.
Set<String> selectLocalPickerMemberships(
  BookmarkLibraryState? library,
  BookmarkPickerRequest? request, {
  Set<String> ignoredGroups = const {},
}) {
  if (library == null || request == null) return const {};
  if (request case PostBookmarkPickerRequest(:final post)) {
    return _localPostMemberships(library, post).difference(ignoredGroups);
  }
  if (request case ContentGroupBookmarkPickerRequest(:final draft)) {
    final id = library.idByContent[draft.reference.identity];
    return id == null
        ? const {}
        : _localMemberships(library, library.membershipsForId(id));
  }
  final identity = request.collectionIdentity;
  if (identity == null) return const {};
  final saved = library.pools.firstWhereOrNull(
    (pool) => pool.identity == identity,
  );
  return _localMemberships(library, saved?.groupIds ?? const {});
}

Set<String> _localPostMemberships(BookmarkLibraryState state, Post post) {
  if (state.hasUnifiedRecords) {
    final saved = state.storedBookmarkForPost(post);
    return saved == null
        ? const {}
        : _localMemberships(state, state.membershipsForId(saved.id));
  }
  return _localMemberships(
    state,
    state.membershipsFor(BookmarkUniqueId.fromPost(post)),
  );
}

BookmarkMembershipPresentation selectBookmarkMembershipPresentation(
  BookmarkLibraryState state,
  BookmarkUniqueId bookmarkId, {
  Set<String>? groupMemberships,
}) {
  final memberships = _localMemberships(
    state,
    groupMemberships ?? state.membershipsFor(bookmarkId),
  );
  return BookmarkMembershipPresentation(
    isBookmarked: memberships.isNotEmpty,
    namedGroupCount: memberships.length,
  );
}

class BulkBookmarkMembershipCounts extends Equatable {
  const BulkBookmarkMembershipCounts({
    required this.selectedCount,
    required this.byGroupId,
  });

  final int selectedCount;
  final Map<String, int> byGroupId;

  @override
  List<Object?> get props => [selectedCount, byGroupId];
}

BulkBookmarkMembershipCounts selectBulkMembershipCounts(
  BookmarkLibraryState state,
  Iterable<BookmarkUniqueId> selection,
) {
  final selected = selection.toSet();
  final counts = <String, int>{};
  for (final bookmarkId in selected) {
    if (!state.bookmarksByUniqueId.containsKey(bookmarkId)) continue;
    final memberships = state.membershipsFor(bookmarkId);
    for (final groupId in memberships) {
      counts.update(groupId, (count) => count + 1, ifAbsent: () => 1);
    }
  }
  return BulkBookmarkMembershipCounts(
    selectedCount: selected.length,
    byGroupId: Map.unmodifiable(counts),
  );
}
