import '../../../blacklists/session.dart';
import '../../../content/content_access.dart';
import '../../../content/content_media_access.dart';
import 'bookmark_blacklist.dart';
import '../../../search/options/media_format_catalog.dart';
import '../../../local_media/local_media_providers.dart';
import '../../../posts/filter/src/types/post_media_filter.dart';
import '../../../posts/filter/src/widgets/media_filter_view.dart';
import '../../../search/options/media_search_controls.dart';

import '../../../backups/mitemite/actions.dart' show isCurrentSyncService;

import '../../../posts/listing/src/widgets/related_grid_card.dart';

import '../providers/bookmark_read_access.dart';
import '../../../posts/favorites/src/types/native_favorite_selection.dart';
import 'bookmark_group_viewer_entry.dart';
import '../../../backups/mitemite/providers.dart';
import '../../../backups/mitemite/page.dart';
import '../services/bookmark_seen_projection.dart';
import 'bookmark_seen_filter.dart';
import '../providers/pool_bookmark_provider.dart';
import '../../../posts/details/src/types/viewer_entry.dart';

import 'package:collection/collection.dart';

import '../../../posts/listing/src/widgets/measured_floating_header.dart';
import '../../../posts/listing/src/widgets/timeline_header_sliver.dart';

import '../../../selection/ordered_selection_controller.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:foundation/performance.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../../local_media/local_media_reference.dart';
import '../../../../foundation/loggers.dart';
import '../../../config_widgets/website_logo.dart';
import '../../../configs/config/providers.dart';
import '../../../configs/config/types.dart';
import '../../../configs/manage/widgets.dart';
import '../../../configs/manage/providers.dart';
import '../../../content/content_media_failures.dart';
import '../../../content/content_access_provider.dart';
import '../../../content/anonymous_access_provider.dart';
import '../../../posts/details/src/types/post_presentation_fallback_reason.dart';
import '../../../posts/listing/providers.dart';
import '../../../posts/listing/src/_internal/sliver_post_grid.dart';
import '../../../errors/providers.dart';
import '../../../settings/providers.dart';
import '../types/bookmark_grid_entry.dart';
import '../providers/bookmark_profile_availability.dart';
import '../services/bookmark_series_projection.dart';
import 'bookmark_pool_card.dart';
import 'bookmark_native_group_card.dart';
import '../types/bookmark_record_fields.dart';
import '../../../posts/listing/widgets.dart';
import '../../../posts/post/types.dart';
import '../../../widgets/widgets.dart';
import '../../types.dart';
import '../data/bookmark_view_refresh_gate.dart';
import '../providers/bookmark_details_mutation_notifier.dart';
import '../providers/bookmark_provider.dart';
import '../providers/bookmark_shuffle_provider.dart';
import '../providers/local_providers.dart';
import '../routes/route_utils.dart';
import 'bookmark_list_controls.dart';
import 'bookmark_unavailable_details.dart';
import 'bookmark_search_bar.dart';
import 'bookmark_multi_selection.dart';

class BookmarkScrollView extends ConsumerStatefulWidget {
  const BookmarkScrollView({
    required this.scrollController,
    required this.searchController,
    required this.view,
    this.floatingAppBar,
    this.leadingSlivers = const [],
    this.localGroupSelectionController,
    this.onContentRendered,
    super.key,
  });

  final AutoScrollController scrollController;
  final TextEditingController searchController;
  final BookmarkView view;
  final PreferredSizeWidget? floatingAppBar;
  final List<Widget> leadingSlivers;
  final SelectionModeController? localGroupSelectionController;
  final ValueChanged<BookmarkLibraryState>? onContentRendered;

  @override
  ConsumerState<BookmarkScrollView> createState() => _BookmarkScrollViewState();
}

class _BookmarkScrollViewState extends ConsumerState<BookmarkScrollView> {
  final _selectionModeController = OrderedSelectionController<Object>(
    exitWhenSelectionRemoved: true,
  );
  final _blacklist = BookmarkBlacklist();
  final _refreshGate = BookmarkViewRefreshGate();
  final _relatedGeometry = <Object, RelatedGridGeometry>{};
  var _refreshScheduled = false;
  var _mediaRetryRevision = 0;
  List<BookmarkGridEntry> _fetchedEntries = const [];
  BookmarkLibraryState? _fetchedLibrary;
  BookmarkView? _fetchedView;
  (String, String?)? _fetchedFilters;
  var _projectionRequest = 0;
  List<BookmarkGridEntry> _entries = const [];
  Set<OriginalMediaFormat> _availableFormats = commonMediaFormats;
  Map<Object, int> _rawPostIndices = const {};
  var _seenFilter = BookmarkSeenFilter.all;
  BookmarkSeenProjection? _seenProjection;
  (BookmarkLibraryState?, BookmarkView)? _seenInputs;
  var _markingSeen = false;
  Object? _unavailableInputs;
  var _unavailableSummary = const BookmarkUnavailableSummary();
  Map<int, PostPresentationFallbackReason> _activeUnavailableFailures =
      const {};

  late String _selectionQuery = widget.searchController.text;
  @override
  void initState() {
    super.initState();
    widget.searchController.addListener(_onCommittedQueryChanged);
    _selectionModeController.addListener(_onBookmarkSelectionChanged);
    widget.localGroupSelectionController?.addListener(
      _onLocalGroupSelectionChanged,
    );
  }

  void _onBookmarkSelectionChanged() {
    final groups = widget.localGroupSelectionController;
    if (_selectionModeController.isActive && (groups?.isActive ?? false)) {
      groups!.disable();
    }
  }

  void _onLocalGroupSelectionChanged() {
    if ((widget.localGroupSelectionController?.isActive ?? false) &&
        _selectionModeController.isActive) {
      _selectionModeController.disable();
    }
  }

  void _endLocalGroupSelection() {
    final groups = widget.localGroupSelectionController;
    if (groups?.isActive ?? false) groups!.disable();
  }

  void _onCommittedQueryChanged() {
    final query = widget.searchController.text;
    if (query == _selectionQuery) return;
    _selectionQuery = query;
    _relatedGeometry.clear();
    _selectionModeController.disable();
  }

  @override
  void didUpdateWidget(BookmarkScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.view != widget.view) {
      _relatedGeometry.clear();
      _seenFilter = BookmarkSeenFilter.all;
      _selectionModeController.synchronizeDuringBuild(
        _selectionModeController.disable,
      );
    }
    if (oldWidget.localGroupSelectionController !=
        widget.localGroupSelectionController) {
      oldWidget.localGroupSelectionController?.removeListener(
        _onLocalGroupSelectionChanged,
      );
      widget.localGroupSelectionController?.addListener(
        _onLocalGroupSelectionChanged,
      );
      _selectionModeController.synchronizeDuringBuild(
        _onLocalGroupSelectionChanged,
      );
    }
    if (oldWidget.searchController != widget.searchController) {
      oldWidget.searchController.removeListener(_onCommittedQueryChanged);
      widget.searchController.addListener(_onCommittedQueryChanged);
      _onCommittedQueryChanged();
    }
  }

  void _scheduleRefresh(PostGridController<Post> controller) {
    if (_refreshScheduled) return;
    _refreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _refreshScheduled = false;
      if (mounted) await controller.refresh(preserveSelection: true);
    });
  }

  List<String> _parseTagsFromText(String text) {
    return text.isEmpty
        ? <String>[]
        : text
              .trim()
              .replaceAll(RegExp(r'\s+'), ' ')
              .split(' ')
              .where((e) => e.isNotEmpty)
              .toList();
  }

  @override
  void dispose() {
    widget.searchController.removeListener(_onCommittedQueryChanged);
    widget.localGroupSelectionController?.removeListener(
      _onLocalGroupSelectionChanged,
    );
    _selectionModeController.removeListener(_onBookmarkSelectionChanged);
    _selectionModeController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MediaFilterView(
      key: ValueKey((widget.view.kind, widget.view.groupId)),
      child: _buildGrid(),
    );
  }

  Widget _buildGrid() => RawPostScope<Post>(
    // Canonical entries already deduplicate local record IDs. A retained
    // snapshot may share inferred source facts with a different saved Post.
    duplicateIdentity: (_) => null,
    onError: (message) {
      ref.read(loggerProvider).error('Bookmark Listing', message);
    },
    fetcher: (page) => TaskEither.Do(
      ($) => performanceRecorder.measureAsync(
        PerfOperation.bookmarkFetch,
        () async {
          final view = widget.view;
          final query = widget.searchController.text;
          final searchTags = _parseTagsFromText(query);
          final request = page == 1 ? ++_projectionRequest : null;
          final sortType = ref.read(selectedBookmarkSortTypeProvider);
          final selectedBooruUrl = ref.read(
            effectiveBookmarkSourceProvider(widget.view),
          );
          final shuffleState = ref.read(bookmarkShuffleProvider);
          final library = await ref.read(bookmarkProvider.future);
          final availability =
              ref.read(bookmarkProfileAvailabilityProvider) ??
              BookmarkProfileAvailability(
                library,
                ref.read(bookmarkReadProfilesProvider),
              );
          var entries = selectBookmarkGridEntries(
            state: library,
            view: view,
            selectedTags: searchTags,
            sortType: sortType,
            selectedBooruUrl: selectedBooruUrl,
            shuffleState: shuffleState,
            availablePostIds: availability.postIds,
            availableCollectionIds: availability.collectionIds,
            availableNativeGroupIds: availability.nativeGroupIds,
          );
          if (entries.whereType<BookmarkPostEntry>().any(
            (entry) => entry.bookmark.post.booruData is LocalMediaPostData,
          )) {
            final mediaLibrary = await ref
                .read(localMediaLibraryProvider.future)
                .then(
                  (value) => value,
                  onError: (Object _, StackTrace _) => null,
                );
            if (mediaLibrary != null) {
              entries = [
                for (final entry in entries)
                  if (entry case BookmarkPostEntry(
                    :final bookmark,
                    listingPost: Post(
                      booruData: LocalMediaPostData(:final reference),
                    ),
                  ))
                    BookmarkPostEntry(
                      bookmark,
                      mediaPost: mediaLibrary.find(reference)?.toPost(),
                    )
                  else
                    entry,
              ];
            }
          }
          final posts = performanceRecorder.measureSync(
            PerfOperation.bookmarkProject,
            () => entries
                .whereType<BookmarkPostEntry>()
                .map((entry) => entry.listingPost)
                .toList(),
            items: entries.length,
          );

          if (request != null && request == _projectionRequest && mounted) {
            _fetchedLibrary = library;
            _fetchedView = view;
            _fetchedFilters = (query, selectedBooruUrl);
            _fetchedEntries = entries;
            _availableFormats = entries.isEmpty
                ? commonMediaFormats
                : {
                    for (final source in {
                      for (final entry in entries)
                        switch (entry) {
                          BookmarkPostEntry(:final listingPost) =>
                            listingPost.origin.booruType,
                          BookmarkPoolEntry(:final pool) =>
                            pool.origin.booruType,
                          BookmarkNativeGroupEntry(:final bookmark) =>
                            bookmark.reference.engine,
                        },
                    })
                      ...mediaFormatsFor(source),
                    ...posts.map(originalMediaFormatOf).nonNulls,
                  };
            _entries = entries;
            _rawPostIndices = {
              for (final (i, entry)
                  in entries.whereType<BookmarkPostEntry>().indexed)
                entry.key: i,
            };
          }
          return page == 1
              ? PostResult(
                  posts: posts,
                  total: posts.length,
                )
              : PostResult.empty();
        },
      ),
    ),
    builder: (context, controller) => ValueListenableBuilder(
      valueListenable: controller.itemsNotifier,
      builder: (_, posts, _) => _buildListing(controller, posts),
    ),
  );

  Widget _buildListing(
    PostGridController<Post> controller,
    List<Post> posts,
  ) {
    return Consumer(
      builder: (context, ref, child) {
        _blacklist.watch(
          ref,
          posts.where((post) => post.booruData is! LocalMediaPostData),
        );
        final library = ref.watch(bookmarkProvider);
        _updateSeenProjection(library);
        final writableGroupId =
            widget.view.kind == BookmarkViewKind.group &&
                (library.valueOrNull?.localGroupIds.contains(
                      widget.view.groupId,
                    ) ??
                    false)
            ? widget.view.groupId
            : null;
        ref
          ..listen(bookmarkReadProfilesProvider, (_, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) controller.refresh();
            });
          })
          ..listen(anonymousSourcePolicyProvider, (_, _) {
            _scheduleRefresh(controller);
          })
          ..listen(effectiveBookmarkSourceProvider(widget.view), (_, _) {
            _selectionModeController.disable();
            _scheduleRefresh(controller);
          })
          ..listen(selectedBookmarkSortTypeProvider, (_, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              controller.refresh();
            });
          })
          ..listen(bookmarkShuffleProvider, (_, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              controller.refresh();
            });
          })
          ..listen(
            bookmarkDetailsMutationProvider.select(
              (state) => state.isVisible,
            ),
            (_, visible) {
              if (_refreshGate.onDetailsVisibilityChanged(visible)) {
                _scheduleRefresh(controller);
              }
            },
          )
          ..listen(bookmarkProvider, (previous, next) {
            if (!bookmarkViewContentsChanged(
                  previous?.valueOrNull,
                  next.valueOrNull,
                  widget.view,
                ) &&
                _currentReceivedEntries(_fetchedEntries).length ==
                    _fetchedEntries.length) {
              return;
            }
            if (_refreshGate.onLibraryChanged()) {
              _scheduleRefresh(controller);
            }
          });

        final auth = ref.watchConfigAuth;
        final reduceMotion = ref.watch(
          settingsProvider.select((settings) => settings.reduceAnimations),
        );
        final floatingAppBar = widget.floatingAppBar;
        final appBar = floatingAppBar == null
            ? null
            : Builder(
                builder: (context) => SizedBox(
                  height:
                      AppBar.preferredHeightFor(
                        context,
                        floatingAppBar.preferredSize,
                      ) +
                      MediaQuery.paddingOf(context).top,
                  child: floatingAppBar,
                ),
              );
        final hasLeadingContent = widget.leadingSlivers.isNotEmpty;
        final toolbarSurface = Kurumi.themeOf(context).colorScheme.surface;

        final media = MediaFilterScope.maybeOf(context);
        final source = ref.watch(
          effectiveBookmarkSourceProvider(widget.view),
        );
        return PostGrid(
          selectionModeController: _selectionModeController,
          selectionScope: widget.view,
          selectionKeysBuilder: (posts) {
            if (controller.refreshing) {
              _entries = _currentReceivedEntries(_entries);
              return _entries.map((entry) => entry.key).toList();
            }
            return _synchronizeEntries(
              posts,
              media?.localFilter ?? const PostMediaFilter(),
            );
          },
          body: _mixedGrid(controller, writableGroupId),
          scrollController: widget.scrollController,
          controller: controller,
          enablePullToRefresh: true,
          multiSelectActions: DefaultMultiSelectionActions(
            postController: controller,
            bookmark: false,
            favoriteSourceIsCurrent: () =>
                _favoriteSourceIsCurrent(library.asData?.value),
            selectedFavoriteGroups: (ref) => [
              for (final entry
                  in _selectedAvailableEntries()
                      .whereType<BookmarkNativeGroupEntry>())
                _favoriteGroupSource(ref, entry, controller),
              for (final _
                  in _selectedAvailableEntries().whereType<BookmarkPoolEntry>())
                null,
            ],
            selectedPostsBuilder: (_) {
              final posts = controller.itemsNotifier.value;
              return [
                for (final entry
                    in _selectedAvailableEntries()
                        .whereType<BookmarkPostEntry>())
                  posts[_rawPostIndices[entry.key]!],
              ];
            },
            // Shared post actions use the source profile. Bookmark actions
            // on unified library entries retain their exact saved record.
            extraActions: (selectedPosts) {
              final selected = _selectedAvailableEntries();
              final library = _fetchedLibrary;
              final unified = library?.hasUnifiedRecords ?? false;
              final records = <Bookmark>[];
              final pools = <CollectionBookmark>[];
              for (final entry in selected) {
                switch (entry) {
                  case BookmarkPostEntry(:final bookmark):
                    if (unified) records.add(bookmark);
                  case BookmarkNativeGroupEntry(:final bookmark):
                    records.add(bookmark);
                  case BookmarkPoolEntry(:final pool):
                    if (unified) {
                      final record = library!.byId[pool.bookmarkId];
                      if (record != null) records.add(record);
                    } else {
                      pools.add(pool);
                    }
                }
              }
              return [
                if (_hasSelectedUnseen)
                  MultiSelectButton(
                    name: context.t.mitemite.mark_seen,
                    icon: const Icon(Icons.done_all),
                    onPressed: _markingSeen ? null : _markSelectionSeen,
                  ),
                MultiSelectPopupButton(
                  enabled:
                      !controller.refreshing &&
                      (records.isNotEmpty ||
                          pools.isNotEmpty ||
                          (!unified && selectedPosts.isNotEmpty)),
                  icon: const Icon(Symbols.bookmarks),
                  wrapLabel: true,
                  name: context.t.bookmark.bulk.title,
                  items: [
                    BookmarkMultiSelectionMenu(
                      posts: unified ? const [] : selectedPosts,
                      pools: pools,
                      records: records,
                      config: auth,
                      currentGroupId: writableGroupId,
                      onCompleted: () async {},
                    ),
                  ],
                ),
              ];
            },
          ),
          header: const SizedBox.shrink(),
          itemBuilder: (context, index, autoScrollController, useHero) =>
              _buildItem(
                index,
                controller,
              ),
          sliverHeaders: [
            // Structure mode keeps subgroup cards between the title and
            // the timeline controls.
            if (appBar != null && hasLeadingContent)
              MeasuredFloatingHeader(
                reduceMotion: reduceMotion,
                child: ColoredBox(color: toolbarSurface, child: appBar),
              ),
            ...widget.leadingSlivers,
            TimelineHeaderSliver(
              keepVisible: ref.watch(
                imageListingSettingsProvider.select(
                  (settings) => settings.keepTimelineToolbarVisible,
                ),
              ),
              reduceMotion: reduceMotion,
              backgroundColor: toolbarSurface,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!hasLeadingContent) ?appBar,
                  BookmarkSearchBar(
                    controller: widget.searchController,
                    postController: controller,
                    view: widget.view,
                    revealTimelineOnFocus:
                        widget.view.kind == BookmarkViewKind.group &&
                        widget.leadingSlivers.isNotEmpty,
                  ),
                  ListenableBuilder(
                    listenable: Listenable.merge([
                      controller,
                      controller.itemsNotifier,
                      widget.searchController,
                    ]),
                    builder: (_, _) {
                      final current =
                          _fetchedView == widget.view &&
                          _fetchedFilters ==
                              (widget.searchController.text, source);
                      final ready =
                          current &&
                          controller.hasLoadedPage &&
                          !controller.refreshing;
                      final unavailable = BookmarkUnavailableDetails(
                        counts: _unavailableCounts(),
                        reasons: _unavailableSummary.reasons,
                        onRetry: _retryObservedMedia,
                      );
                      return BookmarkListControls(
                        view: widget.view,
                        count: ready ? _entries.length : null,
                        hiddenCount: _blacklist.hidden,
                        blacklistControls: ready
                            ? _blacklist.controls(context, () {
                                _selectionModeController.disable();
                                setState(() {});
                              })
                            : null,
                        countLoading: controller.errors.value == null && !ready,
                        seenFilter: _seenProjection?.supportsReadState ?? false
                            ? BookmarkSeenFilterButton(
                                value: _seenFilter,
                                onSelected: (value) {
                                  _selectionModeController.disable();
                                  setState(() => _seenFilter = value);
                                },
                              )
                            : null,
                        unavailableDetails: unavailable.total > 0
                            ? unavailable
                            : null,
                        mediaFilter: MediaTimelineControls(
                          availableFormats: _availableFormats,
                        ),
                        gridConfig: PostGridConfigIconButton(
                          postController: controller,
                          showBlacklist: false,
                          itemCount: _entries.length,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  void _updateSeenProjection(AsyncValue<BookmarkLibraryState> state) {
    final library = state.unwrapPrevious().valueOrNull;
    if (!identical(_seenInputs?.$1, library) ||
        _seenInputs?.$2 != widget.view) {
      _seenProjection = library == null
          ? null
          : BookmarkSeenProjection(library, widget.view);
      _seenInputs = (library, widget.view);
    }
  }

  List<Object> _synchronizeEntries(List<Post> posts, PostMediaFilter filter) {
    final visible = visibleBookmarkGridEntries(
      _fetchedEntries,
      posts,
      mediaFilter: filter,
    );
    final seen = _seenProjection;
    final filterBySeen = seen != null && seen.supportsReadState;
    _blacklist.beginProjection();
    final filtered = [
      for (final entry in _currentReceivedEntries(visible.entries))
        if ((!filterBySeen || seen.includes(entry, _seenFilter)) &&
            (entry is! BookmarkPostEntry ||
                _blacklist.include(entry.listingPost)))
          entry,
    ];
    if (!const ListEquality<BookmarkGridEntry>().equals(
      _entries,
      filtered,
    )) {
      _entries = filtered;
    }
    _rawPostIndices = visible.postIndices;
    return _entries.map((e) => e.key).toList();
  }

  // The controller can still hold the previous fetch on the first frame from
  // a committed library. Check its occurrences against current membership
  // without using the optional reading projection.
  List<BookmarkGridEntry> _currentReceivedEntries(
    List<BookmarkGridEntry> entries, {
    BookmarkLibraryState? original,
  }) {
    final root = widget.view.groupId;
    final fetched = original ?? _fetchedLibrary;
    if (root == null || fetched == null || entries.isEmpty) return entries;

    final current = ref.read(bookmarkProvider).valueOrNull;
    final oldRoot = fetched.mirrors.owners[root];
    final currentRoot = current?.mirrors.owners[root];
    if (oldRoot == null && currentRoot == null) return entries;
    if (current == null ||
        _fetchedView != widget.view ||
        oldRoot == null ||
        oldRoot.sourceKey != currentRoot?.sourceKey) {
      return const [];
    }
    if (identical(current, fetched)) return entries;

    final currentScope = current.groupIdsForView(widget.view);
    final fetchedScope = fetched.groupIdsForView(widget.view);
    final matchingGroups = currentScope.where((groupId) {
      final owner = current.mirrors.owners[groupId];
      return fetchedScope.contains(groupId) &&
          owner != null &&
          owner.publisher == oldRoot.publisher &&
          owner.sourceKey == fetched.mirrors.owners[groupId]?.sourceKey;
    }).toSet();

    return entries.where((entry) {
      final id = switch (entry) {
        BookmarkPostEntry(:final bookmark) => bookmark.id,
        BookmarkNativeGroupEntry(:final bookmark) => bookmark.id,
        BookmarkPoolEntry(:final pool) => pool.bookmarkId,
      };
      final oldMemberships = fetched.membershipsByBookmarkId[id];
      final record = current.byId[id];
      return oldMemberships != null &&
          record != null &&
          bookmarkContentIdentity(record) ==
              bookmarkContentIdentity(fetched.byId[id]!) &&
          (current.membershipsByBookmarkId[id]?.any(
                (groupId) =>
                    matchingGroups.contains(groupId) &&
                    oldMemberships.contains(groupId),
              ) ??
              false);
    }).toList();
  }

  Map<String, int> _unavailableCounts() {
    final library = ref.watch(bookmarkProvider).valueOrNull;
    final availability = ref.watch(bookmarkProfileAvailabilityProvider);
    if (library == null || availability == null) {
      _unavailableSummary = const BookmarkUnavailableSummary();
      return const {};
    }
    final activeFailures = <int, PostPresentationFallbackReason>{};
    for (final failure in ref.watch(contentMediaFailuresProvider).entries) {
      final id = failure.key.bookmarkId;
      final record = library.byId[id];
      final origin = switch (record) {
        PostBookmark(:final post) => post.origin,
        ContentGroupBookmark() => nativeBookmarkGroupOrigin(record),
        _ => null,
      };
      if (origin == null || availability.unavailableReasons.containsKey(id)) {
        continue;
      }
      if (ref
              .watch(bookmarkReadAccessProvider(BookmarkReaderRequest(origin)))
              ?.key !=
          failure.key.access) {
        continue;
      }
      activeFailures.putIfAbsent(id, () => failure.value);
    }
    final tags = widget.searchController.text;
    final source = ref.watch(effectiveBookmarkSourceProvider(widget.view));
    // Availability has identity equality and changes with the library/profiles.
    // Only the bounded failure map needs a value comparison.
    final inputs = (availability, widget.view, tags, source);
    if (_unavailableInputs != inputs ||
        !const MapEquality<int, PostPresentationFallbackReason>().equals(
          _activeUnavailableFailures,
          activeFailures,
        )) {
      _unavailableInputs = inputs;
      _activeUnavailableFailures = activeFailures;
      _unavailableSummary = availability.summarizeUnavailablePosts(
        library: library,
        view: widget.view,
        selectedTags: _parseTagsFromText(tags),
        selectedBooruUrl: source,
        observedFailures: activeFailures,
      );
    }
    return _unavailableSummary.sites;
  }

  void _retryObservedMedia() {
    final library = ref.read(bookmarkProvider).valueOrNull;
    if (library == null) return;
    final selected = selectBookmarkGridEntries(
      state: library,
      view: widget.view,
      selectedTags: _parseTagsFromText(widget.searchController.text),
      sortType: ref.read(selectedBookmarkSortTypeProvider),
      selectedBooruUrl: ref.read(effectiveBookmarkSourceProvider(widget.view)),
    );
    final ids = {
      for (final entry in selected.whereType<BookmarkPostEntry>())
        entry.bookmark.id,
    };
    ref.read(contentMediaFailuresProvider.notifier).retry([
      for (final key in ref.read(contentMediaFailuresProvider).keys)
        if (ids.contains(key.bookmarkId)) key,
    ]);
    setState(() => _mediaRetryRevision++);
  }

  Iterable<BookmarkGridEntry> get _selectedEntries {
    final keys = _selectionModeController.selectedKeys;
    return _entries.where((entry) => keys.contains(entry.key));
  }

  Iterable<BookmarkGridEntry> _selectedAvailableEntries() {
    final profiles = ref.read(bookmarkReadProfilesProvider);
    final availability = ref.read(bookmarkProfileAvailabilityProvider);
    return _selectedEntries.where(
      (entry) => _entryAvailable(entry, profiles, availability),
    );
  }

  bool get _hasSelectedUnseen {
    final seen = _seenProjection;
    return seen != null &&
        seen.unseenIds.isNotEmpty &&
        _selectedEntries.any(seen.isUnseen);
  }

  Future<void> _markSelectionSeen() async {
    if (_markingSeen) return;
    final targets = _selectedUnseenTargets();
    if (targets.isEmpty) return;
    setState(() => _markingSeen = true);
    try {
      await runSyncAction(context, () async {
        final service = await ref.read(miteMiteServiceProvider.future);
        if (!mounted || !isCurrentSyncService(context, service)) return;
        await service.markSeenTargets(targets);
        if (mounted) _selectionModeController.disable();
      });
    } finally {
      if (mounted) setState(() => _markingSeen = false);
    }
  }

  List<BookmarkSeenTarget> _selectedUnseenTargets() {
    final reading = _seenProjection;
    if (reading == null || reading.unseenIds.isEmpty) return const [];
    return [
      for (final entry in _selectedEntries)
        if (reading.isUnseen(entry)) ?reading.target(entry),
    ];
  }

  bool _entryAvailable(
    BookmarkGridEntry entry,
    List<BooruConfig> profiles,
    BookmarkProfileAvailability? availability,
  ) => switch (entry) {
    BookmarkPostEntry(:final bookmark) =>
      (availability?.postIds.contains(bookmark.id) ?? false) ||
          resolveBookmarkOriginProfile(bookmark.post.origin, profiles) != null,
    BookmarkNativeGroupEntry(:final bookmark) =>
      availability?.nativeGroupIds.contains(bookmark.id) ?? false,
    BookmarkPoolEntry(:final pool) =>
      availability?.collectionIds.contains(pool.localId) ?? false,
  };

  bool _hasUnavailableEntries(
    List<BooruConfig> profiles, {
    List<BookmarkGridEntry>? entries,
  }) {
    final availability = ref.read(bookmarkProfileAvailabilityProvider);
    return (entries ?? _entries).any(
      (entry) => !_entryAvailable(entry, profiles, availability),
    );
  }

  void _reportRendered(PostGridController<Post> controller) {
    final rendered = _fetchedLibrary;
    final view = _fetchedView;
    if (widget.onContentRendered == null || rendered == null || view == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.view != view ||
          !identical(_fetchedLibrary, rendered) ||
          controller.loading ||
          controller.refreshing ||
          controller.errors.value != null ||
          _refreshScheduled ||
          !TickerMode.valuesOf(context).enabled) {
        return;
      }
      final current = ref.read(bookmarkProvider).valueOrNull;
      if (current == null ||
          current.mirrors.owners[view.groupId]?.revision !=
              rendered.mirrors.owners[view.groupId]?.revision ||
          bookmarkViewContentsChanged(rendered, current, view)) {
        return;
      }
      widget.onContentRendered?.call(rendered);
    });
  }

  Widget _mixedGrid(
    PostGridController<Post> controller,
    String? writableGroupId,
  ) => ListenableBuilder(
    listenable: Listenable.merge([_selectionModeController, controller]),
    builder: (context, _) {
      _reportRendered(controller);
      final settings = ref.watch(imageListingSettingsProvider);
      final profiles = ref.watch(bookmarkReadProfilesProvider);
      // Keep stale entries out of the grid and viewer until refresh catches up.
      // Retaining their indices while hiding the sliver also prevents selection
      // and viewer navigation from addressing a different record.
      if (_hasUnavailableEntries(profiles)) {
        return const SliverToBoxAdapter(child: SizedBox.shrink());
      }
      return SliverPostGrid<Post>(
        postController: controller,
        displayItemCount: _entries.length,
        emptyBuilder: _blacklist.hidden > 0
            ? (context) =>
                  Center(child: Text(context.t.blacklisted_tags.media_hidden))
            : null,
        errorTranslator: ref.watch(
          appErrorTranslatorProvider(ref.watchConfigAuth),
        ),
        padding: EdgeInsets.symmetric(horizontal: settings.imageGridPadding),
        listType: settings.imageListType,
        spacing: settings.imageGridSpacing,
        aspectRatio: settings.imageGridAspectRatio,
        borderRadius: BorderRadius.circular(settings.imageBorderRadius),
        itemBuilder: (context, index) {
          final item = _entries[index];
          final pool = switch (item) {
            BookmarkPoolEntry(:final pool) => pool,
            _ => null,
          };
          final native = item is BookmarkNativeGroupEntry
              ? item.bookmark
              : null;
          final child = native != null
              ? BookmarkNativeGroupCard(
                  bookmark: native,
                  index: index,
                  groupId: writableGroupId,
                  onOpen: () => _openEntry(item.key, controller),
                )
              : pool != null
              ? BookmarkPoolCard(
                  relatedGeometry: pool.isRelated
                      ? _relatedGeometry.putIfAbsent(
                          item.key,
                          RelatedGridGeometry.new,
                        )
                      : null,
                  pool: pool,
                  index: index,
                  onOpen: () => _openEntry(item.key, controller),
                  groupId: writableGroupId,
                )
              : _buildItem(
                  _rawPostIndices[item.key]!,
                  controller,
                  selectionIndex: index,
                  entryKey: item.key,
                );
          return KeyedSubtree(
            key: ValueKey((item.key, _mediaRetryRevision)),
            child: _seenProjection?.target(item) == null
                ? child
                : BookmarkSeenIndicator(
                    unseen: _seenProjection!.isUnseen(item),
                    selecting: _selectionModeController.isActive,
                    child: child,
                  ),
          );
        },
      );
    },
  );

  void _openEntry(
    Object? entryKey,
    PostGridController<Post> controller, {
    String Function()? thumbnailUrl,
  }) {
    final entries = _currentReceivedEntries(_entries);
    final index = entries.indexWhere((entry) => entry.key == entryKey);
    if (index < 0 ||
        _hasUnavailableEntries(
          ref.read(bookmarkReadProfilesProvider),
          entries: entries,
        )) {
      return;
    }
    _endLocalGroupSelection();
    _updateSeenProjection(ref.read(bookmarkProvider));
    goToBookmarkDetailsPage(
      ref,
      index,
      entries: _viewerEntries(entries),
      seenTargets: Map.unmodifiable({
        for (final entry in entries) entry.key: ?_seenProjection?.target(entry),
      }),
      sourceView: widget.view,
      controller: controller,
      initialThumbnailUrl: thumbnailUrl?.call() ?? '',
    );
  }

  Set<String> Function(ContentAccessKey, Post) _displayExceptions(
    Object? key,
    Post post, {
    BookmarkGridEntry? occurrence,
  }) {
    final original = _fetchedLibrary;
    return (access, candidate) {
      if (!mounted ||
          !identical(post, candidate) ||
          // A successful Seen acknowledgement removes the tile from Unseen,
          // but the open viewer still owns its original membership.
          !_currentReceivedEntries(
            occurrence == null ? _entries : [occurrence],
            original: original,
          ).any((entry) => entry.key == key) ||
          ref
                  .read(
                    bookmarkReadAccessProvider(
                      BookmarkReaderRequest(post.origin),
                    ),
                  )
                  ?.key !=
              access) {
        return const {};
      }
      return ref
              .read(blacklistSessionProvider)[access]
              ?.forPost(access, post) ??
          const {};
    };
  }

  List<ViewerEntry> _viewerEntries(List<BookmarkGridEntry> entries) {
    final original = _fetchedLibrary;
    return List.unmodifiable(
      entries.map(
        (entry) => switch (entry) {
          BookmarkPostEntry(:final bookmark) => PostViewerEntry(
            post: bookmark.post,
            occurrenceId: entry.key,
            source: bookmark.post.booruData is LocalMediaPostData
                ? null
                : bookmarkReadBinding(
                        ref,
                        BookmarkReaderRequest(bookmark.post.origin),
                        bookmarkId: bookmark.id,
                        occurrenceCurrent: (key) =>
                            mounted &&
                            _currentReceivedEntries([
                              entry,
                            ], original: original).isNotEmpty &&
                            ref
                                    .read(
                                      bookmarkReadAccessProvider(
                                        BookmarkReaderRequest(
                                          bookmark.post.origin,
                                        ),
                                      ),
                                    )
                                    ?.key ==
                                key,
                        displayExceptions: _displayExceptions(
                          entry.key,
                          bookmark.post,
                          occurrence: entry,
                        ),
                      ) ??
                      const ViewerSourceBinding(BooruConfig.empty),
          ),
          BookmarkNativeGroupEntry(:final bookmark) =>
            nativeGroupViewerEntryForBookmark(
              ref,
              bookmark,
              occurrenceId: entry.key,
            ),
          BookmarkPoolEntry(:final pool) => groupViewerEntryForBookmark(
            ref,
            pool,
            occurrenceId: entry.key,
          ),
        },
      ),
    );
  }

  // A refresh can be deferred while a dialog covers the saved grid. A still
  // visible row must not outlive its membership or its received Group owner.
  bool _favoriteSourceIsCurrent(BookmarkLibraryState? captured) {
    if (!mounted || _fetchedView != widget.view || _refreshScheduled) {
      return false;
    }
    if (_selectedAvailableEntries().length !=
        _selectionModeController.selection.length) {
      return false;
    }
    final current = ref.read(bookmarkProvider).asData?.value;
    final rendered = _fetchedLibrary;
    if (captured == null ||
        current == null ||
        rendered == null ||
        bookmarkViewContentsChanged(captured, current, widget.view) ||
        bookmarkViewContentsChanged(rendered, current, widget.view)) {
      return false;
    }
    if (identical(current, captured) && identical(current, rendered)) {
      return true;
    }
    final group = widget.view.groupId;
    if (widget.view.kind == BookmarkViewKind.group
        ? captured.mirrors.owners[group] != current.mirrors.owners[group]
        : captured.mirrors != current.mirrors) {
      return false;
    }
    return _selectedEntries.every((entry) {
      final id = switch (entry) {
        BookmarkPostEntry(:final bookmark) => bookmark.id,
        BookmarkNativeGroupEntry(:final bookmark) => bookmark.id,
        BookmarkPoolEntry() => null,
      };
      return id == null ||
          (identical(current.byId[id], rendered.byId[id]) &&
              identical(current.byId[id], captured.byId[id]));
    });
  }

  NativeFavoriteSelectionSource? _favoriteGroupSource(
    WidgetRef ref,
    BookmarkNativeGroupEntry entry,
    PostGridController<Post> controller,
  ) {
    final bookmark = entry.bookmark;
    final origin = nativeBookmarkGroupOrigin(bookmark);
    // A publisher's hints are stripped on receipt. An unbound locator can
    // authorize a mutation only when there is one matching saved profile.
    BooruConfig? resolveActor(List<BooruConfig> profiles) =>
        switch (const PostOriginResolver().resolve(
          origin,
          profiles,
          allowProfileHintFallback: false,
        )) {
          ResolvedPostOrigin(:final config) => config,
          _ => null,
        };
    final actor = resolveActor(ref.watch(booruConfigProvider));
    if (actor == null) return null;
    final access = ref.watch(contentProfileAccessProvider(actor.id));
    if (access?.config != actor) return null;
    final container = ProviderScope.containerOf(ref.context, listen: false);
    return NativeFavoriteSelectionSource.group(
      actor,
      bookmark.summary,
      onPreview: () => _openEntry(entry.key, controller),
      access: access,
      isBindingCurrent: () =>
          resolveActor(container.read(booruConfigProvider)) == actor,
    );
  }

  Widget _buildItem(
    int index,
    PostGridController<Post> controller, {
    int? selectionIndex,
    Object? entryKey,
  }) {
    final key =
        entryKey ?? _entries.elementAtOrNull(selectionIndex ?? index)?.key;
    return ValueListenableBuilder(
      valueListenable: controller.itemsNotifier,
      builder: (_, posts, _) {
        final post = posts[index];
        if (post.booruData is LocalMediaPostData) {
          return PostGridContextMenu(
            index: index,
            selectionIndex: selectionIndex,
            controller: controller,
            child: DefaultImageGridItem(
              index: index,
              selectionIndex: selectionIndex,
              autoScrollController: widget.scrollController,
              controller: controller,
              useHero: false,
              showRelatedBadge: false,
              config: BooruConfig.empty.auth,
              leadingIcons: [
                Icon(
                  Icons.perm_media_outlined,
                  semanticLabel: context.t.local_media.title,
                ),
              ],
              onTap: () => _openEntry(key, controller),
            ),
          );
        }
        final target = BookmarkReaderRequest(post.origin);
        final access = ref.watch(bookmarkReadAccessProvider(target));
        if (_blacklist.readerMounted(target)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() {});
          });
        }
        final config = access?.config;
        if (config == null) return const SizedBox.shrink();
        final effectiveAuth = config.auth;

        return ProviderScope(
          overrides: [
            currentContentDisplayExceptionsProvider.overrideWithValue(
              _displayExceptions(key, post),
            ),
          ],
          child: CurrentBooruConfigScope(
            config: config,
            accessKey: access!.key,
            requireAccess: true,
            bookmarkId: ref
                .watch(bookmarkProvider)
                .valueOrNull
                ?.storedBookmarkForPost(post)
                ?.id,
            child: PostGridContextMenu(
              index: index,
              selectionIndex: selectionIndex,
              controller: controller,
              child: DefaultImageGridItem(
                index: index,
                selectionIndex: selectionIndex,
                autoScrollController: widget.scrollController,
                controller: controller,
                useHero: false,
                showRelatedBadge: false,
                config: effectiveAuth,
                imageConfig: config.auth,
                leadingIcons: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: ConfigAwareWebsiteLogo.fromConfig(
                      config.auth,
                      customIconUrl: config.profileIcon?.url,
                      fit: BoxFit.contain,
                    ),
                  ),
                ],
                onTap: () => _openEntry(
                  key,
                  controller,
                  thumbnailUrl: () => ref
                      .read(gridThumbnailUrlGeneratorProvider(effectiveAuth))
                      .resolve(
                        post,
                        settings: ref.read(
                          gridThumbnailSettingsProvider(effectiveAuth),
                        ),
                      )
                      .url,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
