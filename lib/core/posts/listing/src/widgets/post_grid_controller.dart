import '../../../../boorus/booru/types.dart';
import '../../../../blacklists/session.dart';

import 'package:dio/dio.dart';
import 'package:foundation/performance.dart';

// Dart imports:
import 'dart:async';
import 'dart:isolate';

// Flutter imports:
import 'package:flutter/foundation.dart';

// Project imports:
import '../../../../../foundation/platform.dart';
import '../../../../../foundation/utils/collection_utils.dart';
import '../../../../content/types.dart';
import '../../../../errors/types.dart';
import '../../../../http/client/coordination.dart';
import '../../../../http/client/types.dart';
import '../../../filter/types.dart';
import '../../../filter/src/types/gif_timing_projection.dart';
import '../../../filter/src/types/post_media_filter.dart';
import '../../../post/types.dart';
import '../types/page_mode.dart';
import '../types/timeline_continuation_controller.dart';
import '../types/timeline_post_grouping.dart';
import 'post_duplicate_checker.dart';

const _kFirstPage = 1;
const _kJumpStep = 1;

typedef ItemFetcher<T extends Post> = Future<PostResult<T>> Function(int page);
typedef ItemRefresher<T extends Post> = Future<PostResult<T>> Function();
typedef HiddenData = ({String name, int count, bool active});
typedef _BlacklistCounts = Map<String, Set<PostBlacklistIdentity>>;
typedef PostGridFetcher<T extends Post> = PostsOrErrorCore<T> Function(
  int page,
);

extension TagCountX<T> on Map<String, Set<T>> {
  int get totalNonDuplicatesPostCount => values.expand((e) => e).toSet().length;
}

/// The page arrived, but cannot be displayed until its filters are verified.
final class BlacklistVerificationError extends AppError {
  BlacklistVerificationError({required super.message})
    : super(type: AppErrorType.loadDataFromServerFailed);
}

class PostGridController<T extends Post> extends ChangeNotifier
    implements TimelineContinuationController {
  PostGridController({
    required this.fetcher,
    required this.blacklistedTagsFetcher,
    required this.mountedChecker,
    required PostDuplicateTracker<T> duplicateTracker,
    required this.onError,
    this.debounceDuration = const Duration(milliseconds: 500),
    PageMode pageMode = PageMode.infinite,
    this.blacklistedUrlsFetcher,
    this.requiredBlacklistedTags,
    this.forcedPageMode = false,
    this.initialPage,
    this.blacklistCounter,
    this.onRefresh,
    this.selectionKeysBuilder,
    this.hasUnresolvedMembers,
    this.initialFilterSelection = const {},
    this.retainItemsOnContinuationError = false,
    this.cancelRefreshRequests = false,
    this.retainItemsOnRefresh = false,
    GifTimingReader? readGifTiming,
  }) : _pageMode = pageMode,
       _duplicateTracker = duplicateTracker,
       _eventController = StreamController<PostControllerEvent>.broadcast() {
    if (readGifTiming != null) {
      _gifTimings = GifTimingProjection(readGifTiming, () {
        if (_disposed || !_visibleMediaFilter.filtersDuration) return;
        _publishVisibleItems();
        notifyListeners();
      });
    }
    if (initialPage != null) {
      _page = initialPage!;
      pageNotifier.value = initialPage!;
    }
  }

  /// Invalidates source caches for explicit refresh, but not page navigation.
  final VoidCallback? onRefresh;
  final List<Object> Function(List<T>)? selectionKeysBuilder;

  /// Bound only for collections. Unresolved slots cannot prove an exact count.
  final bool Function()? hasUnresolvedMembers;
  Iterable<T> Function()? collectionRulePosts;

  ({int count, bool partial})? get collectionCount {
    final unresolved = hasUnresolvedMembers;
    if (unresolved == null) return null;
    final indexed = pageMode == PageMode.paginated;
    final unknown = unresolved();
    if (indexed &&
        !unknown &&
        !hasLocalMediaFilter &&
        exactResultCount != null) {
      return (count: exactResultCount!, partial: false);
    }
    return (
      count: hasLocalMediaFilter ? visibleCount : total,
      partial: unknown || hasMore || (indexed && page > 1),
    );
  }

  final Map<String, bool> initialFilterSelection;
  final bool retainItemsOnContinuationError;
  final bool cancelRefreshRequests;
  final bool retainItemsOnRefresh;
  final int? initialPage;
  var _initialPagePending = true;
  final PostBlacklistCounter? blacklistCounter;
  // Share matching even before the latest filter can publish tagCounts.
  // Post fields are final but the tag set may be mutable.
  final _countedPosts = <({Post post, List<String> tags})>[];
  Future<_BlacklistCounts>? _matches;
  var _blacklistGeneration = 0;
  var _rulesRevision = 0;
  var _visibilityRevision = 0;

  final PostGridFetcher<T> fetcher;
  final grouping = TimelinePostGrouping();
  PageMode _pageMode;
  final Future<Set<String>> Function()? blacklistedUrlsFetcher;
  Set<String>? blacklistedTags;
  List<List<TagExpression>> _cachedParsedTags = [];
  final Future<Set<String>> Function() blacklistedTagsFetcher;
  final Future<Set<String>> Function()? requiredBlacklistedTags;
  final void Function(String message) onError;
  final bool Function() mountedChecker;
  List<T> _items = [];
  List<T> _filteredItems = [];
  List<T> _itemsBeforeMediaFilter = [];
  var _mediaFilter = const PostMediaFilter();
  PostMediaFilter? _retainedMediaFilter;
  GifTimingProjection? _gifTimings;

  PostMediaFilter get _visibleMediaFilter =>
      _retainedMediaFilter ?? _mediaFilter;
  bool get hasLocalMediaFilter => _visibleMediaFilter.isActive;

  bool projectsMediaFilter(PostMediaFilter applied) =>
      _visibleMediaFilter == applied;

  void setMediaFilter(
    PostMediaFilter filter, {
    PostMediaFilter? retainedFilter,
  }) {
    if (_disposed) return;
    final previous = _visibleMediaFilter;
    _mediaFilter = filter;
    _retainedMediaFilter = _replacingQuery ? retainedFilter : null;
    if (previous == _visibleMediaFilter) return;
    _setFilteringItems(_itemsBeforeMediaFilter);
    notifyListeners();
  }

  final PostDuplicateTracker<T> _duplicateTracker;

  int _page = _kFirstPage;
  var _hasMore = true;
  var _loading = false;
  var _manualContinuationRevision = 0;
  var _continuationDispatchRevision = 0;
  Completer<void>? _pendingFetchMore;
  bool Function()? _pendingFetchMoreCanStart;
  bool Function()? _pendingFetchMoreCanAdmit;
  var _refreshing = false;
  var _preserveSelectionOnRefresh = false;
  var _refreshPending = false;
  var _replacingQuery = false;
  var _pendingMaintainPage = false;
  var _pendingPreserveSelection = false;
  var _pendingInvalidateSource = false;
  var _pendingVisibilityRevision = 0;
  var _disposed = false;
  final _queuedRefreshWaiters = <Completer<void>>[];
  var _requestGeneration = 0;
  var _hasLoadedPage = false;
  var _total = 0;

  /// Reorder retained data without resetting the source page/cursor or filters.
  /// Callers must defer this while a viewer or selection depends on indices.
  bool reorderLoadedItems(Comparator<T> compare) {
    if (_disposed || loadingMore || refreshing) return false;
    final ordered = [..._items]..sort(compare);
    if (listEquals(ordered, _items)) return false;
    _items = ordered;
    _setFilteringItems([..._itemsBeforeMediaFilter]..sort(compare));
    notifyListeners();
    return true;
  }

  /// Reopen a failed history cursor without discarding loaded pages or selection.
  void resumeContinuation() {
    if (_disposed || _pageMode != PageMode.infinite || !_hasLoadedPage) return;
    _hasMore = true;
    notifyListeners();
  }

  Iterable<T> get items => _filteredItems;
  Iterable<T> get allItems => _items;
  @override
  bool get hasMore => _hasMore && !_replacingQuery;
  bool get replacingQuery => _replacingQuery;
  bool get loading => _loading;
  @override
  bool get loadingMore => _loading || (_debounceTimer?.isActive ?? false);
  @override
  int get manualContinuationRevision => _manualContinuationRevision;
  @override
  int get continuationDispatchRevision => _continuationDispatchRevision;
  @override
  bool get refreshing => _refreshing;
  bool get hasLoadedPage => _hasLoadedPage;
  bool get preserveSelectionOnRefresh => _preserveSelectionOnRefresh;
  int get page => pageNotifier.value;
  int get total => _total;
  int get visibleCount => _filteredItems.length;

  int? get exactResultCount => _exactResultCount;
  int? _exactResultCount;

  /// Identifies the current explicit refresh for query-wide observations.
  /// Page navigation and local filters keep the same identity.
  Object get refreshIdentity => _refreshIdentity;
  var _refreshIdentity = Object();

  final ValueNotifier<int?> count = ValueNotifier(null);
  final ValueNotifier<int?> maxPage = ValueNotifier(null);
  int? _pageSize;
  int? get pageSize => _pageSize;
  final ValueNotifier<bool> refreshingNotifier = ValueNotifier(false);
  final ValueNotifier<List<T>> itemsNotifier = ValueNotifier(const []);
  final ValueNotifier<int> pageNotifier = ValueNotifier(_kFirstPage);
  Timer? _debounceTimer;
  final Duration debounceDuration;
  @override
  PageMode get pageMode => _pageMode;

  /// A bound Timeline can restrict temporary exceptions to personal rules
  /// and keep the selection with the originating viewer occurrence.
  Set<String> Function(Set<String>)? applyDisabledRules;
  Set<String> Function(ContentAccessKey, Post)? displayExceptions;
  Listenable? displayChanges;
  Set<String> lockedBlacklistRules = const {};

  VoidCallback? resetSession;
  var canReset = false;
  DisplayExceptions? _exceptions;
  ContentAccessKey? _reader;
  int get hiddenCount => {
    for (final e in tagCounts.value.entries)
      for (final id in e.value)
        if (_hiddenBy(id, e.key)) id,
  }.length;

  bool _hiddenBy(PostBlacklistIdentity id, String rule) {
    final reader = _reader;
    if (reader == null) return activeFilters.value[rule] ?? true;
    if (reader.engine.id != id.$1 ||
        reader.siteNamespace != id.$2 ||
        lockedBlacklistRules.contains(rule)) {
      return true;
    }
    return (activeFilters.value[rule] ?? true) &&
        !(_exceptions?.posts[id.$3]?.contains(rule) ?? false);
  }

  void synchronizeSession(
    ContentAccessKey? reader,
    DisplayExceptions exceptions,
    Set<String> locked,
    bool reset,
  ) {
    if (_disposed ||
        (_reader == reader &&
            identical(_exceptions, exceptions) &&
            setEquals(lockedBlacklistRules, locked) &&
            canReset == reset)) {
      return;
    }
    _reader = reader;
    _exceptions = exceptions;
    lockedBlacklistRules = locked;
    canReset = reset;
    if (blacklistedTags == null) return;
    activeFilters.value = {
      for (final rule in blacklistedTags!)
        rule: locked.contains(rule) || !exceptions.paused.contains(rule),
    };
    unawaited(_filter());
  }

  void _selectRules(Map<String, bool> selection) {
    final disabled = applyDisabledRules?.call({
      for (final entry in selection.entries)
        if (!entry.value) entry.key,
    });
    activeFilters.value = disabled == null
        ? selection
        : {
            for (final rule in selection.keys) rule: !disabled.contains(rule),
          };
  }

  final activeFilters = ValueNotifier<Map<String, bool>>({});
  final tagCounts = ValueNotifier<Map<String, Set<PostBlacklistIdentity>>>({});
  final hasBlacklist = ValueNotifier(false);
  final visibleHiddenTags = ValueNotifier<List<HiddenData>>([]);
  final _errors = ValueNotifier<BooruError?>(null);
  final refreshError = ValueNotifier<BooruError?>(null);
  final continuationError = ValueNotifier<BooruError?>(null);
  CancelToken? _continuationToken;
  CancelToken? _refreshToken;
  @override
  ValueNotifier<BooruError?> get errors => _errors;
  final StreamController<PostControllerEvent> _eventController;
  Stream<PostControllerEvent> get events => _eventController.stream;
  final bool forcedPageMode;

  bool _isCurrentRequest(int generation) =>
      !_disposed &&
      mountedChecker() &&
      generation == _requestGeneration &&
      !_refreshPending;

  void _invalidateFetchMore() {
    _requestGeneration++;
    _continuationToken?.cancel();
    _continuationToken = null;
    if (!_disposed) continuationError.value = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    final pending = _pendingFetchMore;
    _pendingFetchMore = null;
    _pendingFetchMoreCanStart = null;
    _loading = false;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  void cancelContinuation() {
    if (_disposed || _pendingFetchMore == null) return;
    _invalidateFetchMore();
    notifyListeners();
  }

  Future<PostResult<T>> _fetchPosts(
    int page,
    int generation, {
    ValueNotifier<BooruError?>? errorTarget,
  }) async {
    final target = errorTarget ?? errors;
    if (_isCurrentRequest(generation)) target.value = null;
    final request = fetcher(page);
    final required = requiredBlacklistedTags;
    final admitted = required == null
        ? request
        : request.flatMap(
            (posts) =>
                tryFetchRemoteData(
                  fetcher: () async {
                    if (!_isCurrentRequest(generation)) return posts;
                    final tags = await required();
                    if (_isCurrentRequest(generation)) {
                      _setBlacklistRules(tags);
                    }
                    return posts;
                  },
                ).mapLeft(
                  (error) => switch (error) {
                    AppError(
                      type: AppErrorType.loadDataFromServerFailed,
                      :final message,
                    ) =>
                      BlacklistVerificationError(message: message),
                    _ => error,
                  },
                ),
          );
    final result = await admitted.run();
    return result.fold(
      (error) {
        if (_isCurrentRequest(generation)) target.value = error;
        return <T>[].toResult();
      },
      (value) => value,
    );
  }

  void _setBlacklistRules(Set<String> tags) {
    _cachedParsedTags = tags
        .map(
          (tag) => tag
              .trim()
              .split(RegExp(r'\s+'))
              .where((part) => part.isNotEmpty)
              .map(TagExpression.parse)
              .toList(),
        )
        .where((rule) => rule.isNotEmpty)
        .toList();
    final rules = _cachedParsedTags.map((rule) => rule.rawString).toSet();
    if (!setEquals(blacklistedTags, rules)) _resetMatches();
    blacklistedTags = rules;
    activeFilters.value = {
      for (final key in blacklistedTags!)
        key: _exceptions == null
            ? activeFilters.value[key] ?? initialFilterSelection[key] ?? true
            : lockedBlacklistRules.contains(key) ||
                  !_exceptions!.paused.contains(key),
    };
    _rulesRevision++;
  }

  Future<void> setBlacklistedTags(Set<String> tags) async {
    if (_disposed || !mountedChecker()) return;
    final normalized = tags
        .map(
          (tag) => tag
              .trim()
              .split(RegExp(r'\s+'))
              .where((part) => part.isNotEmpty)
              .map(TagExpression.parse)
              .rawString,
        )
        .where((rule) => rule.isNotEmpty)
        .toSet();
    if (setEquals(blacklistedTags, normalized)) return;
    _setBlacklistRules(normalized);
    await _filter();
  }

  Future<void> enableTag(String tag) async {
    if (_disposed || !mountedChecker()) return;
    _visibilityRevision++;
    final data = {...activeFilters.value};
    data[tag] = true;
    _selectRules(data);
    await _filter();
  }

  Future<void> disableTag(String tag) async {
    if (_disposed || !mountedChecker()) return;
    _visibilityRevision++;
    final data = {...activeFilters.value};
    data[tag] = false;
    _selectRules(data);
    await _filter();
  }

  Future<void> enableAllTags() async {
    if (_disposed || !mountedChecker()) return;
    _visibilityRevision++;
    _selectRules(activeFilters.value.map((key, value) => MapEntry(key, true)));
    await _filter();
  }

  Future<void> disableAllTags() async {
    if (_disposed || !mountedChecker()) return;
    _visibilityRevision++;
    final shown = visibleHiddenTags.value.map((e) => e.name).toSet();
    _selectRules(
      activeFilters.value.map(
        (key, value) => MapEntry(key, shown.contains(key) ? false : value),
      ),
    );
    await _filter();
  }

  Future<List<List<TagExpression>>> _getBlacklistedTags() async {
    if (blacklistedTags == null) {
      final revision = _rulesRevision;
      try {
        final tags = await blacklistedTagsFetcher();
        if (_disposed || !mountedChecker()) return [];
        // A late initial read cannot replace a live provider update.
        if (revision == _rulesRevision) _setBlacklistRules(tags);
      } on Exception catch (e) {
        if (!_disposed && mountedChecker()) {
          onError('Failed to fetch blacklisted tags: $e');
        }
      }
    }
    return _cachedParsedTags;
  }

  int _unchangedPrefix(List<T> posts) {
    if (_countedPosts.length > posts.length) return 0;
    for (var i = 0; i < _countedPosts.length; i++) {
      final previous = _countedPosts[i];
      final post = posts[i];
      if (!identical(post, previous.post) ||
          post.tags.length != previous.tags.length ||
          !post.tags.containsAll(previous.tags)) {
        return 0;
      }
    }
    return _countedPosts.length;
  }

  void _resetMatches() {
    _matches = null;
    _countedPosts.clear();
  }

  Future<_BlacklistCounts> _matchesFor(List<T> posts) {
    if (_cachedParsedTags.isEmpty) return Future.value({});
    final previous = _matches;
    final prefix = _unchangedPrefix(posts);
    if (previous != null &&
        prefix == posts.length &&
        prefix == _countedPosts.length) {
      return previous;
    }

    final pending = posts.skip(prefix);
    if (prefix == 0) _countedPosts.clear();
    for (final post in pending) {
      _countedPosts.add((post: post, tags: post.tags.toList(growable: false)));
    }
    final added = _count(pending, _cachedParsedTags, blacklistCounter);
    if (prefix == 0 || previous == null) return _matches = added;
    return _matches = Future.wait([previous, added]).then((results) {
      final before = results.first;
      return {
        ...before,
        for (final entry in results.last.entries)
          entry.key: {...?before[entry.key], ...entry.value},
      };
    });
  }

  Future<void> _filter({int? requestGeneration}) async {
    if (_disposed || !mountedChecker()) return;
    final generation = ++_blacklistGeneration;
    final rulesRevision = _rulesRevision;
    bool isCurrent() =>
        !_disposed &&
        mountedChecker() &&
        rulesRevision == _rulesRevision &&
        generation == _blacklistGeneration &&
        (requestGeneration == null || _isCurrentRequest(requestGeneration));
    final posts = _items.toList();
    activeFilters.value = {
      for (final rule in _cachedParsedTags)
        rule.rawString: activeFilters.value[rule.rawString] ?? true,
    };
    // Current rows take precedence over earlier facts for the same identity.
    // Only the rule panel sees other pages. Rendering stays page-local.
    final known = collectionRulePosts?.call();
    final identities = known == null
        ? null
        : posts.map(_blacklistIdentity).toSet();
    final matching = _matchesFor(
      known == null
          ? posts
          : [
              ...posts,
              for (final post in known)
                if (!identities!.contains(_blacklistIdentity(post))) post,
            ],
    );
    final _BlacklistCounts counts;
    try {
      counts = await matching;
    } catch (_) {
      if (identical(_matches, matching)) _resetMatches();
      if (!isCurrent()) return;
      rethrow;
    }
    if (!isCurrent()) return;
    final blacklistedUrls = blacklistedUrlsFetcher != null
        ? await blacklistedUrlsFetcher!()
        : const <String>{};
    if (!isCurrent()) return;
    tagCounts.value = counts;
    hasBlacklist.value =
        canReset ||
        activeFilters.value.containsValue(false) ||
        counts.values.any((matches) => matches.isNotEmpty);
    _setFilteringItems(
      _filterPosts(
        posts,
        counts,
        blacklistedUrls,
        _hiddenBy,
      ),
    );
    _updateVisibleHiddenTags();
    notifyListeners();
  }

  void _updateVisibleHiddenTags() {
    visibleHiddenTags.value = activeFilters.value.keys
        .map(
          (e) => (
            name: e,
            count: tagCounts.value[e]?.length ?? 0,
            active: activeFilters.value[e] ?? false,
          ),
        )
        .where((e) => e.count > 0 || !e.active)
        .toList();
  }

  void setPageMode(PageMode? newPageMode) {
    if (forcedPageMode) return;
    if (newPageMode == null || _pageMode == newPageMode) return;
    _pageMode = newPageMode;
    _hasMore = true;
    if (newPageMode == PageMode.infinite || retainItemsOnRefresh) {
      _clear();
    }
    if (newPageMode == PageMode.infinite) {
      _setPage(_kFirstPage);
    }
    // Reuse the refresh queue instead of starting a competing page request.
    _refresh(
      maintainPage: newPageMode == PageMode.paginated,
      invalidateSource: true,
    );
    notifyListeners();
  }

  Future<void> refresh({
    bool maintainPage = false,
    bool preserveSelection = false,
  }) {
    if (_disposed) return Future.value();
    _refreshIdentity = Object();
    return _refresh(
      maintainPage: maintainPage,
      preserveSelection: preserveSelection,
      invalidateSource: true,
    );
  }

  /// Keep matching retained cards while restarting at page one. The previous
  /// query's cursor stays disabled until the new first page commits.
  Future<void> replaceQuery({
    required PostMediaFilter filter,
    required PostMediaFilter retainedFilter,
  }) {
    if (_disposed) return Future.value();
    _replacingQuery = true;
    setMediaFilter(filter, retainedFilter: retainedFilter);
    errors.value = null;
    return refresh();
  }

  /// Loads a detached controller through the ordinary filtering pipeline.
  Future<void> prepareInitialPage({int additionalEmptyPages = 0}) async {
    if (_hasLoadedPage || _refreshing) {
      throw StateError('A prepared grid must start with a fresh controller');
    }
    await _refresh(maintainPage: false, invalidateSource: false);
    for (
      var i = 0;
      i < additionalEmptyPages &&
          _hasLoadedPage &&
          errors.value == null &&
          _hasMore &&
          items.isEmpty;
      i++
    ) {
      await fetchMore(immediately: true);
    }
    if (!_hasLoadedPage || errors.value != null || _disposed) {
      throw StateError('Unable to prepare the ordered grid');
    }
  }

  Future<void> _refresh({
    required bool maintainPage,
    bool preserveSelection = false,
    required bool invalidateSource,
    int? requestedPage,
  }) async {
    if (_disposed) return;
    var nextVisibilityRevision = _visibilityRevision;
    // Cancel a queued load and revoke every older request's publication rights.
    _refreshToken?.cancel();
    _invalidateFetchMore();
    _hasLoadedPage = false;
    if (_refreshing) {
      final alreadyPending = _refreshPending;
      _refreshPending = true;
      // Requests coalesce into one pass. Keep the first enqueue's revision
      // so later callers cannot erase a visibility choice made while waiting.
      if (!alreadyPending) _pendingVisibilityRevision = nextVisibilityRevision;
      _pendingMaintainPage = alreadyPending
          ? _pendingMaintainPage && maintainPage
          : maintainPage;
      _pendingPreserveSelection =
          _pendingPreserveSelection || preserveSelection;
      _pendingInvalidateSource = _pendingInvalidateSource || invalidateSource;
      final waiter = Completer<void>();
      _queuedRefreshWaiters.add(waiter);
      return waiter.future;
    }
    Object? lastPassError;
    StackTrace? lastPassStackTrace;
    try {
      var nextInvalidateSource = invalidateSource;
      var nextMaintainPage = maintainPage;
      var nextPreserveSelection = preserveSelection;
      var nextRequestedPage = requestedPage;
      do {
        _refreshPending = false;
        _pendingMaintainPage = false;
        _pendingPreserveSelection = false;
        _pendingInvalidateSource = false;
        try {
          await _performRefresh(
            visibilityAtStart: nextVisibilityRevision,
            invalidateSource: nextInvalidateSource,
            maintainPage: nextMaintainPage,
            preserveSelection: nextPreserveSelection,
            requestedPage: nextRequestedPage,
          );
          lastPassError = null;
          lastPassStackTrace = null;
        } catch (error, stackTrace) {
          lastPassError = error;
          lastPassStackTrace = stackTrace;
        }
        nextInvalidateSource = _pendingInvalidateSource;
        nextVisibilityRevision = _pendingVisibilityRevision;
        nextMaintainPage = _pendingMaintainPage;
        nextPreserveSelection = _pendingPreserveSelection;
        nextRequestedPage = null;
      } while (_refreshPending && !_disposed);
      for (final waiter in _queuedRefreshWaiters) {
        if (lastPassError == null) {
          waiter.complete();
        } else {
          waiter.completeError(lastPassError, lastPassStackTrace);
        }
      }
      if (lastPassError != null) {
        Error.throwWithStackTrace(lastPassError, lastPassStackTrace!);
      }
    } finally {
      _queuedRefreshWaiters.clear();
      if (_refreshing && !_disposed) {
        _setRefreshing(false);
        notifyListeners();
      } else {
        _refreshing = false;
      }
    }
  }

  Future<void> _performRefresh({
    required int visibilityAtStart,
    required bool invalidateSource,
    required bool maintainPage,
    required bool preserveSelection,
    int? requestedPage,
  }) async {
    if (_disposed || !mountedChecker()) return;
    final generation = _requestGeneration;
    final previousPage = _page;
    final useInitialPage =
        _initialPagePending && initialPage != null && initialPage! > 0;
    _initialPagePending = false;
    final page = switch ((_replacingQuery, _pageMode)) {
      (true, _) || (false, PageMode.infinite) => _kFirstPage,
      (false, PageMode.paginated) =>
        requestedPage ??
            (maintainPage || forcedPageMode || useInitialPage
                ? previousPage
                : _kFirstPage),
    };
    final keepItems =
        _replacingQuery ||
        (retainItemsOnRefresh &&
            _items.isNotEmpty &&
            (_pageMode == PageMode.infinite || page == previousPage));
    final token = cancelRefreshRequests ? CancelToken() : null;
    _refreshToken = token;
    _preserveSelectionOnRefresh = preserveSelection;
    try {
      _setRefreshing(
        true,
        showPlaceholders:
            !keepItems || (_replacingQuery && _filteredItems.isEmpty),
      );
      refreshError.value = null;
      _eventController.add(const PostControllerRefreshStarted());
      if (!keepItems) {
        _setPage(page);
        count.value = null;
        maxPage.value = null;
        _pageSize = null;
      }
      notifyListeners();
      if (invalidateSource) onRefresh?.call();
      final errorTarget = keepItems ? refreshError : null;
      final newItems = token == null
          ? await _fetchPosts(page, generation, errorTarget: errorTarget)
          : await runWithApiRequestContext(
              ApiRequestContext(
                requestClass: ApiRequestClass.userInitiated,
                replaySafety: ApiReplaySafety.safeRead,
                cancelToken: token,
                canStart: () => _isCurrentRequest(generation),
                allowCooldownRetry: false,
              ),
              () => _fetchPosts(page, generation, errorTarget: errorTarget),
            );
      if (!_isCurrentRequest(generation)) return;
      if (keepItems && refreshError.value != null) {
        _hasLoadedPage = !_replacingQuery;
        return;
      }
      // A choice made while fetching applies to replacement posts in this
      // query. Switching queries still starts with fresh visibility.
      _clear(
        keepVisible: keepItems,
        keepFilters:
            !_replacingQuery && visibilityAtStart != _visibilityRevision,
      );
      await _addAll(newItems.posts, generation);
      if (!_isCurrentRequest(generation)) return;
      // Retained cards keep their last committed cursor until replacement.
      if (keepItems) _setPage(page);
      _hasLoadedPage = errors.value == null;
      _replacingQuery = false;
      // The endpoint has applied the native predicates to the new page.
      final retainedFilter = _retainedMediaFilter;
      _retainedMediaFilter = null;
      if (retainedFilter != null && retainedFilter != _mediaFilter) {
        _setFilteringItems(_itemsBeforeMediaFilter);
      }
      _hasMore = _canLoadMore(newItems);
      _exactResultCount = newItems.exactResultCount;
      count.value = newItems.total;
      maxPage.value = newItems.maxPage;
      _pageSize = newItems.pageSize;
      _eventController.add(const PostControllerRefreshCompleted());
      notifyListeners();
    } finally {
      _refreshToken = null;
      _preserveSelectionOnRefresh = false;
    }
  }

  bool _canLoadMore(PostResult<T> result) {
    if (errors.value != null) return true;
    if (result.hasMore case final more?) return more;
    // A search-depth cap is an upper bound, not proof of more results.
    if (result.total case final knownTotal? when knownTotal >= 0) {
      if (knownTotal == 0 ||
          ((_pageMode == PageMode.infinite || _page == _kFirstPage) &&
              _items.length >= knownTotal)) {
        return false;
      }
    }
    if (result.maxPage case final last? when last >= 0) {
      return _page < last;
    }
    // A later paginated page cannot infer its source stride from retained posts.
    return result.posts.isNotEmpty;
  }

  /// [canStart] revalidates an automatic request after the debounce delay.
  /// Explicit continuation can join and promote a queued automatic request.
  @override
  Future<void> fetchMore({
    VoidCallback? onNoMoreData,
    bool Function()? canStart,
    bool Function()? canAdmit,
    bool immediately = false,
  }) {
    if (_disposed || _refreshing) return Future.value();
    if (_pendingFetchMore case final pending?) {
      if (canStart == null && _pendingFetchMoreCanStart != null) {
        _pendingFetchMoreCanStart = null;
        _pendingFetchMoreCanAdmit = null;
        _manualContinuationRevision++;
        notifyListeners();
      }
      return pending.future;
    }
    if (_loading || !hasMore || !(canStart?.call() ?? true)) {
      return Future.value();
    }
    // A successful empty filtered page may advance; a failed initial page may not.
    if (!_hasLoadedPage) return refresh(maintainPage: true);

    // An explicit continuation starts a new bounded layout-fill cycle.
    if (canStart == null) _manualContinuationRevision++;
    final generation = _requestGeneration;
    final keepsItems =
        retainItemsOnContinuationError && _pageMode == PageMode.infinite;
    final errorTarget = keepsItems ? continuationError : errors;
    final pending = _pendingFetchMore = Completer<void>();
    _pendingFetchMoreCanStart = canStart;
    _pendingFetchMoreCanAdmit = canAdmit;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(immediately ? Duration.zero : debounceDuration, () async {
      final previousPage = _page;
      final advancesDuringLoad = _pageMode == PageMode.infinite && !keepsItems;
      final page = _pageMode == PageMode.infinite
          ? previousPage + 1
          : previousPage;
      try {
        if (!_isCurrentRequest(generation) ||
            _refreshing ||
            !(_pendingFetchMoreCanStart?.call() ?? true)) {
          return;
        }
        final admit = _pendingFetchMoreCanAdmit;
        _pendingFetchMoreCanStart = null;
        _pendingFetchMoreCanAdmit = null;
        _continuationDispatchRevision++;
        _loading = true;
        if (advancesDuringLoad) _setPage(page);
        notifyListeners();
        final token = keepsItems || cancelRefreshRequests
            ? CancelToken()
            : null;
        _continuationToken = token;
        final newItems = token == null
            ? await _fetchPosts(page, generation)
            : await runWithApiRequestContext(
                ApiRequestContext(
                  requestClass: ApiRequestClass.userInitiated,
                  replaySafety: ApiReplaySafety.safeRead,
                  cancelToken: token,
                  canAdmit: () =>
                      _isCurrentRequest(generation) && (admit?.call() ?? true),
                  allowCooldownRetry: false,
                ),
                () => _fetchPosts(page, generation, errorTarget: errorTarget),
              );
        if (!_isCurrentRequest(generation)) return;
        if (!(admit?.call() ?? true)) {
          if (advancesDuringLoad) _setPage(previousPage);
          return;
        }
        if (errorTarget.value != null) {
          if (advancesDuringLoad) _setPage(previousPage);
          return;
        }
        if (newItems.posts.isNotEmpty) {
          await _addAll(newItems.posts, generation);
        }
        if (!_isCurrentRequest(generation)) return;
        if (keepsItems) _setPage(page);
        _hasMore = _canLoadMore(newItems);
        if (!_hasMore && newItems.posts.isEmpty) onNoMoreData?.call();
        _exactResultCount = newItems.exactResultCount;
        count.value = newItems.total ?? count.value;
        maxPage.value = newItems.maxPage;
        _pageSize = newItems.pageSize;
      } catch (error) {
        if (_isCurrentRequest(generation)) {
          if (advancesDuringLoad) _setPage(previousPage);
          errorTarget.value = UnknownError(
            error: error,
            message: error.toString(),
          );
        }
      } finally {
        // An obsolete completion must not clear a newer request's latch/state.
        if (identical(_pendingFetchMore, pending)) {
          _continuationToken = null;
          _loading = false;
          _pendingFetchMore = null;
          _pendingFetchMoreCanStart = null;
          _pendingFetchMoreCanAdmit = null;
          _debounceTimer = null;
          if (!_disposed) notifyListeners();
        }
        if (!pending.isCompleted) pending.complete();
      }
    });
    notifyListeners();
    return pending.future;
  }

  Future<void> jumpToPage(int targetPage) async {
    if (_disposed ||
        _pageMode != PageMode.paginated ||
        _loading ||
        _refreshing) {
      return;
    }
    await _refresh(
      maintainPage: true,
      invalidateSource: false,
      requestedPage: targetPage > 0 ? targetPage : _kFirstPage,
    );
  }

  Future<void> goToPreviousPage() async {
    if (hasPreviousPage()) await jumpToPage(_page - _kJumpStep);
  }

  Future<void> goToNextPage() async {
    if (hasNextPage()) await jumpToPage(_page + _kJumpStep);
  }

  bool hasPreviousPage() =>
      _pageMode == PageMode.paginated &&
      !_replacingQuery &&
      _page > _kFirstPage;
  bool hasNextPage() =>
      _pageMode == PageMode.paginated && _hasLoadedPage && hasMore;

  void moveAndInsert({
    required int fromIndex,
    required int toIndex,
    void Function()? onSuccess,
  }) {
    final data = [..._items]..reorder(fromIndex, toIndex);
    onSuccess?.call();
    _items = data;
    _setFilteringItems(data);
    unawaited(_filter());
    notifyListeners();
  }

  void remove(List<int> postIds, int Function(T item) itemIdExtractor) {
    final data = [..._items]
      ..removeWhere((e) => postIds.contains(itemIdExtractor(e)));
    _duplicateTracker.rebuildFrom(data);
    _items = data;
    _setFilteringItems(data);
    unawaited(_filter());
    notifyListeners();
  }

  Future<void> _addAll(List<T> newItems, int generation) =>
      performanceRecorder.measureAsync(
        PerfOperation.gridIngest,
        () => _ingest(newItems, generation),
        items: newItems.length,
      );

  Future<void> _ingest(List<T> newItems, int generation) async {
    if (!_isCurrentRequest(generation)) return;
    final before = _items.length;
    performanceRecorder.measureSync(PerfOperation.gridDeduplicate, () {
      for (final item in newItems) {
        if (!_duplicateTracker.isDuplicate(item)) {
          _items.add(item);
          _duplicateTracker.trackItem(item);
        }
      }
    }, items: newItems.length);
    performanceRecorder.count(
      PerfCounter.gridIngestCandidates,
      newItems.length,
    );
    performanceRecorder.count(
      PerfCounter.gridIngestAccepted,
      _items.length - before,
    );
    _total = _items.length;

    await _getBlacklistedTags();
    if (!_isCurrentRequest(generation)) return;
    await _filter(requestGeneration: generation);
  }

  void _clear({bool keepVisible = false, bool keepFilters = false}) {
    _blacklistGeneration++;
    _resetMatches();
    _total = 0;
    _exactResultCount = null;
    if (keepVisible) {
      _items = [];
    } else {
      _items.clear();
      _setFilteringItems([]);
    }
    _duplicateTracker.clear();
    tagCounts.value = {};
    hasBlacklist.value = false;
    // Native query replacements keep the same authorized reader.
    if (!keepFilters && applyDisabledRules == null) {
      activeFilters.value = {};
    }
    visibleHiddenTags.value = [];
    notifyListeners();
  }

  void _setRefreshing(bool value, {bool showPlaceholders = true}) {
    _refreshing = value;
    refreshingNotifier.value = value && showPlaceholders;
  }

  void _setPage(int page) {
    _page = page;
    pageNotifier.value = page;
  }

  void _setFilteringItems(List<T> items) {
    _itemsBeforeMediaFilter = items;
    _gifTimings?.update(_visibleMediaFilter, items);
    _publishVisibleItems();
  }

  void _publishVisibleItems() {
    final filter = _visibleMediaFilter;
    final items = filter.isActive
        ? _itemsBeforeMediaFilter
              .where(
                (post) => filter.matches(
                  post,
                  gifSeconds: _gifTimings?.secondsFor(post),
                ),
              )
              .toList()
        : _itemsBeforeMediaFilter;
    performanceRecorder.measureSync(PerfOperation.gridPublish, () {
      _filteredItems = items;
      itemsNotifier.value = items;
    }, items: items.length);
  }

  @override
  void dispose() {
    grouping.dispose();
    _disposed = true;
    _gifTimings?.clear();
    _blacklistGeneration++;
    _resetMatches();
    _refreshing = false;
    _refreshToken?.cancel();
    _invalidateFetchMore();
    _eventController.close();
    itemsNotifier.dispose();
    count.dispose();
    maxPage.dispose();
    refreshingNotifier.dispose();
    pageNotifier.dispose();
    activeFilters.dispose();
    tagCounts.dispose();
    hasBlacklist.dispose();
    visibleHiddenTags.dispose();
    errors.dispose();
    refreshError.dispose();
    continuationError.dispose();
    super.dispose();
  }
}

List<T> _filterPosts<T extends Post>(
  List<T> items,
  Map<String, Set<PostBlacklistIdentity>> tagCounts,
  Set<String> blacklistedUrls,
  bool Function(PostBlacklistIdentity, String) hiddenBy,
) {
  final performanceSpan = performanceRecorder.begin(
    PerfOperation.gridFilter,
    PerfSpanKind.sync,
    items: items.length,
  );
  var performanceFailed = false;
  try {
    return items.where((e) {
      for (final entry in tagCounts.entries) {
        if (entry.value.contains(_blacklistIdentity(e)) &&
            hiddenBy(_blacklistIdentity(e), entry.key)) {
          return false;
        }
      }
      if (blacklistedUrls.contains(e.originalImageUrl)) return false;
      return true;
    }).toList();
  } catch (_) {
    performanceFailed = true;
    rethrow;
  } finally {
    performanceSpan.finish(failed: performanceFailed);
  }
}

// Primitive records remain transferable to the native counting isolate.
typedef PostBlacklistIdentity = (int type, String source, int postId);
typedef PostCountData = ({
  TagFilterData filterData,
  PostBlacklistIdentity identity,
});
typedef PostBlacklistCounter =
    Future<Map<String, Set<PostBlacklistIdentity>>> Function(
      List<PostCountData> posts,
      List<List<TagExpression>> rules,
    );

PostBlacklistIdentity _blacklistIdentity(Post post) => (
  post.origin.booruType.id,
  post.origin.sourceHost.isEmpty
      ? 'profile:${post.origin.profileIdHint ?? post.origin.booruId}'
      : post.origin.sourceHost,
  post.id,
);

Future<Map<String, Set<PostBlacklistIdentity>>> _count<T extends Post>(
  Iterable<T> posts,
  List<List<TagExpression>> parsedTags,
  PostBlacklistCounter? counter,
) async {
  if (parsedTags.isEmpty) return {};
  final payload = performanceRecorder.measureSync(
    PerfOperation.gridCountPayload,
    () => posts
        .map(
          (post) => (
            filterData: post.extractTagFilterData(),
            identity: _blacklistIdentity(post),
          ),
        )
        .toList(),
  );
  if (counter != null) return counter(payload, parsedTags);
  return switch (isWeb()) {
    true => countPostBlacklistMatches(payload, parsedTags),
    false => await Isolate.run(
      () => countPostBlacklistMatches(payload, parsedTags),
    ),
  };
}

Map<String, Set<PostBlacklistIdentity>> countPostBlacklistMatches(
  List<PostCountData> postData,
  List<List<TagExpression>> parsedTags,
) {
  final tagCounts = <String, Set<PostBlacklistIdentity>>{};
  for (final data in postData) {
    for (final pattern in parsedTags) {
      final predicate = data.identity.$1 == BooruType.rule34video.id
          ? rule34VideoPattern(pattern.rawString, data.filterData.tags)
          : pattern;
      if (checkIfTagsContainsTagExpression(data.filterData, predicate)) {
        tagCounts.putIfAbsent(pattern.rawString, () => {}).add(data.identity);
      }
    }
  }
  return tagCounts;
}

abstract class PostControllerEvent {
  const PostControllerEvent();
}

class PostControllerRefreshStarted extends PostControllerEvent {
  const PostControllerRefreshStarted();
}

class PostControllerRefreshCompleted extends PostControllerEvent {
  const PostControllerRefreshCompleted();
}
