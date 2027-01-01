import '../../posts/filter/src/providers/original_gif_timing.dart';
import '../../posts/filter/src/types/gif_timing_projection.dart';
import '../../posts/filter/src/types/post_media_filter.dart';
import '../../posts/filter/src/widgets/media_filter_view.dart';
import '../../search/options/media_search_controls.dart';

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';
import 'package:kurumi/kurumi.dart';
import 'package:sliver_masonry_grid/sliver_masonry_grid.dart';
import 'package:selection_mode/selection_mode.dart';
// selection_mode 0.0.6 routes stationary edge updates directly to DragOperations.
// ignore: implementation_imports
import 'package:selection_mode/src/managers/auto_scroll_manager.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import '../../configs/manage/widgets.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../posts/cross_profile_lookup/page.dart';
import '../../widgets/multi_select_button.dart';
import '../../http/client/coordination.dart';
import '../../images/booru_image.dart';
import '../../posts/details/routes.dart';
import '../../posts/details/src/routes/post_details_live_source.dart';
import '../../posts/details/src/types/viewer_entry.dart';
import '../../posts/listing/src/types/page_mode.dart';
import '../../posts/listing/src/types/grid_utils.dart';
import '../../posts/listing/src/types/image_list_type.dart';
import '../../posts/listing/src/widgets/timeline_header_sliver.dart';
import '../../posts/listing/src/widgets/sliver_post_grid_place_holder.dart';
import '../../posts/listing/src/_internal/raw_post_grid.dart'
    show PostGridConstraints;
import '../../posts/listing/providers.dart';
import '../../posts/favorites/src/types/native_favorite_selection.dart';
import '../../posts/favorites/src/widgets/native_favorite_selection.dart';
import '../../settings/providers.dart';
import '../../widgets/viewport_bottom_insets.dart';
import '../../posts/listing/src/types/timeline_continuation_controller.dart';
import '../../posts/listing/src/widgets/post_grid_prefetch.dart';
import '../../posts/listing/src/widgets/post_grid_item.dart';
import '../../posts/listing/src/pages/quick_preview_image_dialog.dart';
import '../../posts/listing/src/widgets/grid_card_title.dart';
import '../../posts/pools/pool_grid_item.dart';
import '../../posts/post/types.dart';
import '../../selection/ordered_selection_controller.dart';
import '../../selection/ordered_selection_canvas.dart';
import '../../selection/selection_input.dart';
import '../../selection/collection_selection_bar.dart';
import '../../navigation/destination_activity.dart';
import '../../navigation/navigation_interaction_scopes.dart';
import '../content_access_provider.dart';
import '../groups/group_capability.dart';
import '../groups/group_source_provider.dart';
import '../types.dart';
import 'native_content_configuration_header.dart';

final class NativeContentPage {
  NativeContentPage({
    required Iterable<ContentEntry> entries,
    required this.hasMore,
    this.total,
    this.rawCount,
    this.indexForPosition,
  }) : entries = List.unmodifiable(entries);
  final List<ContentEntry> entries;
  final bool hasMore;
  final int? total;
  final int? rawCount;
  final int Function(int)? indexForPosition;
}

/// One native Work/Gallery occurrence per card, using the common viewport
/// continuation controller and the ordinary mixed viewer route.
class NativeContentGrid extends ConsumerStatefulWidget {
  const NativeContentGrid({
    required this.access,
    required this.fetchPage,
    this.queryIdentity,
    this.pageMode = PageMode.infinite,
    this.initialPage = 1,
    this.initialScrollPosition,
    this.onRefresh,
    this.header,
    this.sliverHeaders = const [],
    this.toolbarControls = const [],
    this.toolbarAction,
    this.toolbarMenuItems = const [],
    this.allowPageModeChange = false,
    this.counterLabel,
    this.groupLabel,
    this.showGroupBadgeIcon = true,
    this.groupQuickAction,
    this.canSelectPost,
    this.selectionSourceCurrent,
    this.groupSelectionActions,
    super.key,
  });
  static NativeContentController controllerOf(BuildContext context) =>
      context.findAncestorStateOfType<_NativeContentGridState>()?._controller ??
      (throw StateError('No native content timeline in context'));

  final ContentAccessContext access;
  final Future<NativeContentPage> Function(int page) fetchPage;
  final Object? queryIdentity;
  final PageMode pageMode;
  final int initialPage;
  final int? initialScrollPosition;
  final VoidCallback? onRefresh;
  final Widget? header;
  final List<Widget> sliverHeaders;
  final List<Widget> toolbarControls;
  final Widget? toolbarAction;
  final List<Widget> toolbarMenuItems;
  final bool allowPageModeChange;
  final String Function(BuildContext, int)? counterLabel;
  final String Function(BuildContext, ContentGroupSummary)? groupLabel;
  final bool showGroupBadgeIcon;
  final Widget? Function(BuildContext, ContentGroupSummary)? groupQuickAction;

  /// Native listings opt in to selecting standalone Posts, not Group members.
  final bool Function(Post)? canSelectPost;
  final bool Function()? selectionSourceCurrent;
  final List<Widget> Function(
    BuildContext,
    List<GroupBookmarkPresentationData>,
  )?
  groupSelectionActions;
  @override
  ConsumerState<NativeContentGrid> createState() => _NativeContentGridState();
}

class _NativeContentGridState extends ConsumerState<NativeContentGrid> {
  late NativeContentController _controller;
  final _scroll = AutoScrollController();
  final _competingCardPress = EagerGestureRecognizer();
  var _restored = false;
  var _restoreScheduled = false;
  late final _NativeSelection _selection = widget.canSelectPost == null
      ? _NativeSelection(() => _sourceActive, _bulkCurrent)
      : _NativeRangeSelection(() => _sourceActive, _bulkCurrent, _rangeCurrent);

  bool _bulkCurrent() =>
      _sourceActive && _prefixCurrent(_selection.entries.length - 1);

  // Capture changes synchronously (including B → AB → B between frames),
  // not every notification: page loading and appends do not change ownership.
  var _actionRevision = 0;
  Set<Object> _actionKeys = const {};
  var _selecting = false;

  void _trackSelection() {
    final keys = _selection.selectedKeys;
    if (_selecting == _selection.isActive && setEquals(_actionKeys, keys)) {
      return;
    }
    _selecting = _selection.isActive;
    _actionKeys = keys;
    _actionRevision++;
  }

  void _trackSource() {
    // A filter can remove and restore an occurrence before reconciliation.
    if (_actionKeys.isEmpty) return;
    var remaining = _actionKeys.length;
    for (final entry in _controller.viewerEntries) {
      if (!_actionKeys.contains(entry.occurrenceId)) continue;
      remaining--;
      if (remaining == 0) return;
    }
    _actionRevision++;
  }

  @override
  void initState() {
    super.initState();
    _selection.addListener(_trackSelection);
    _createController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMediaFilter();
  }

  void _updateMediaFilter() {
    final filter =
        MediaFilterScope.maybeOf(context)?.localFilter ??
        const PostMediaFilter();
    final controller = _controller;
    if (controller.mediaFilter == filter) return;
    if (!controller._loaded && !controller.loadingMore) {
      controller.setMediaFilter(filter);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(_controller, controller)) {
        controller.setMediaFilter(filter);
      }
    });
  }

  void _createController() {
    final access = widget.access;
    _controller = NativeContentController(
      access: access,
      fetchPage: (page) => widget.fetchPage(page),
      readGifTiming: (post) =>
          readOriginalGifTiming(ref.read, post, access: access.key),
      current: () =>
          mounted &&
          (ref
                  .read(contentAccessContextProvider(access.key))
                  ?.hasSameAuthorization(access) ??
              false),
      pageMode: widget.pageMode,
      initialPage: widget.initialPage,
      onRefresh: () => widget.onRefresh?.call(),
    );
    _controller.addListener(_trackSource);
    _selection.reconcileDuringBuild(const [], scope: _controller);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(_controller.access, access)) {
        unawaited(_controller.refresh());
      }
    });
  }

  @override
  void didUpdateWidget(NativeContentGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.access.hasSameAuthorization(oldWidget.access) ||
        widget.queryIdentity != oldWidget.queryIdentity ||
        widget.pageMode != oldWidget.pageMode ||
        widget.initialPage != oldWidget.initialPage ||
        widget.initialScrollPosition != oldWidget.initialScrollPosition) {
      _restored = false;
      _restoreScheduled = false;
      _retirePreview();
      _controller.dispose();
      _createController();
      _updateMediaFilter();
    }
  }

  void _restorePosition() {
    final position = widget.initialScrollPosition;
    if (_restored ||
        _restoreScheduled ||
        position == null ||
        _controller.loadingMore ||
        _controller.entries.isEmpty) {
      return;
    }
    _restoreScheduled = true;
    final controller = _controller;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreScheduled = false;
      if (!mounted ||
          !identical(_controller, controller) ||
          !_scroll.hasClients ||
          ref
                  .read(contentAccessContextProvider(widget.access.key))
                  ?.hasSameAuthorization(widget.access) !=
              true) {
        return;
      }
      _restored = true;
      final index = controller.indexForPosition?.call(position) ?? position;
      unawaited(
        _scroll.scrollToIndex(
          index.clamp(0, controller.entries.length - 1),
          preferPosition: AutoScrollPosition.begin,
        ),
      );
    });
  }

  bool _selectable(
    ContentEntry entry,
    BooruGroupPresentation? presentation, {
    WidgetRef? watchWith,
  }) {
    if (presentation == null ||
        presentation is! BooruGroupSelectionPresentation ||
        !widget.access.accepts(entry.reference)) {
      return false;
    }
    switch (entry) {
      case GroupContentEntry(:final summary):
        return presentation.supports(summary);
      case PostContentEntry(:final post):
        if (widget.canSelectPost?.call(post) != true) return false;
        // Select All and range selection also reach unmounted cards.
        final visibility = contentPostVisibilityProvider((
          access: widget.access.key,
          post: post,
        ));
        final state = watchWith == null
            ? ref.read(visibility)
            : watchWith.watch(visibility);
        return state.asData?.value ?? false;
    }
  }

  bool get _sourceActive =>
      mounted &&
      NavigationActivity.of(context) &&
      _controller.current() &&
      (widget.selectionSourceCurrent?.call() ?? true);

  bool _rangeCurrent(_RangeOrigin origin, int through) {
    final source = origin.source;
    if (source != _controller ||
        !_currentOccurrence(origin.card, origin.occurrence) ||
        _selection.indexOf(origin.occurrence) != origin.index) {
      return false;
    }
    return _prefixCurrent(through);
  }

  bool _prefixCurrent(int through) {
    final source = _controller;
    // The package works in selectable indices, not grid indices. Verify the
    // live prefix it can use (including skipped cards and the existing seed).
    // A same-source append beyond that prefix is harmless.
    final presentation = ref
        .read(booruGroupCapabilityProvider(widget.access.key.engine))
        ?.presentation;
    final registered = _selection.entries;
    var next = 0;
    for (final (i, entry) in source.entries.indexed) {
      if (!_selectable(entry, presentation)) continue;
      if (next >= registered.length ||
          source.viewerEntries[i].occurrenceId != registered[next]) {
        return false;
      }
      if (next == through) return true;
      next++;
    }
    return false;
  }

  bool Function() _captureDispatch(
    Set<Object> keys, {
    bool allowPopup = false,
  }) {
    final controller = _controller;
    final revision = _actionRevision;
    return () {
      if (!mounted ||
          controller != _controller ||
          revision != _actionRevision ||
          !_selection.isActive ||
          keys.isEmpty ||
          keys.length != _selection.selection.length ||
          !_selection.selectedKeys.containsAll(keys) ||
          !(allowPopup
              ? NavigationActivity.selectionChromeOf(context) &&
                    controller.current() &&
                    (widget.selectionSourceCurrent?.call() ?? true)
              : _sourceActive)) {
        return false;
      }
      final presentation = ref
          .read(booruGroupCapabilityProvider(widget.access.key.engine))
          ?.presentation;
      var found = 0;
      for (final (index, viewer) in controller.viewerEntries.indexed) {
        if (!keys.contains(viewer.occurrenceId)) continue;
        if (!_selectable(controller.entries[index], presentation)) return false;
        found++;
      }
      return found == keys.length;
    };
  }

  // Own visibility subscriptions in the projection build, not in the outer
  // grid state, which need not rebuild when the media filter changes.
  Widget _projectionLayout({
    required Widget Function(BuildContext, BoxConstraints, WidgetRef) builder,
  }) => LayoutBuilder(
    builder: (context, size) =>
        Consumer(builder: (context, ref, _) => builder(context, size, ref)),
  );

  Widget _indexedCard(BuildContext context, int index, {double? ratio}) {
    final source = _controller;
    final occurrence = source.viewerEntries[index].occurrenceId;
    return AutoScrollTag(
      key: ValueKey(occurrence),
      controller: _scroll,
      index: index,
      child: Listener(
        onPointerDown: (event) {
          if (_selection.isDragInProgress) {
            _competingCardPress.addPointer(event);
          } else if (_selection case final _NativeRangeSelection selection) {
            selection.watchCard(event.pointer, source, index, occurrence);
          }
        },
        onPointerUp: _finishCardPress,
        onPointerCancel: _finishCardPress,
        child: ratio == null
            ? _card(context, index)
            : _masonryCard(context, index, ratio),
      ),
    );
  }

  void _finishCardPress(PointerEvent event) {
    if (_selection case final _NativeRangeSelection selection) {
      selection.withdraw(event.pointer);
    }
  }

  @override
  Widget build(BuildContext context) {
    final listing = ref.watch(imageListingSettingsProvider);
    final current = ref.watch(contentAccessContextProvider(widget.access.key));
    if (current == null || !current.hasSameAuthorization(widget.access)) {
      _selection.synchronizeDuringBuild(_selection.disable);
      return Center(child: Text(context.t.navigation.unavailable_profile));
    }
    return CurrentBooruConfigScope(
      config: widget.access.config!,
      accessKey: widget.access.key,
      requireAccess: true,
      child: SafeArea(
        bottom: false,
        left: false,
        child: Material(
          child: AnimatedBuilder(
            animation: Listenable.merge([_controller, _selection]),
            builder: (context, _) => _projectionLayout(
              builder: (context, size, projectionRef) {
                _restorePosition();
                final presentation = projectionRef
                    .watch(
                      booruGroupCapabilityProvider(widget.access.key.engine),
                    )
                    ?.presentation;
                _selection.reconcileDuringBuild([
                  for (final (index, entry) in _controller.entries.indexed)
                    if (_selectable(
                      entry,
                      presentation,
                      watchWith: projectionRef,
                    ))
                      _controller.viewerEntries[index].occurrenceId,
                ], scope: _controller);
                // Reconciliation defers listener notifications until after paint.
                _trackSelection();
                final selectedKeys = _actionKeys;
                final canDispatch = _captureDispatch(selectedKeys);
                final selectedCount = _selection.selection.length;
                final selectedRows = [
                  if (selectedKeys.isNotEmpty)
                    for (final (index, entry) in _controller.entries.indexed)
                      if (selectedKeys.contains(
                        _controller.viewerEntries[index].occurrenceId,
                      ))
                        (entry, _controller.viewerEntries[index].occurrenceId),
                ];
                final selectedEntries = selectedRows.map((row) => row.$1);
                final access = widget.access;
                final listingController = _controller;
                final currentSelection = _captureDispatch(
                  selectedKeys,
                  allowPopup: true,
                );
                VoidCallback preview(Object occurrence) =>
                    () => _open(
                      listingController.viewerEntries.indexWhere(
                        (item) => item.occurrenceId == occurrence,
                      ),
                      '',
                      occurrence: occurrence,
                    );
                final nativeFavorite =
                    selectedRows.isEmpty || access.config == null
                    ? null
                    : buildNativeFavoriteSelectionAction(
                        context,
                        projectionRef,
                        selection: _selection,
                        sourceIsCurrent: () =>
                            !listingController.refreshing &&
                            currentSelection() &&
                            widget.access.hasSameAuthorization(access),
                        sources: [
                          for (final (entry, occurrence) in selectedRows)
                            switch (entry) {
                              GroupContentEntry(:final summary) =>
                                NativeFavoriteSelectionSource.group(
                                  access.config!,
                                  summary,
                                  onPreview: preview(occurrence),
                                  access: access,
                                ),
                              PostContentEntry(:final post) =>
                                NativeFavoriteSelectionSource.post(
                                  access.config!,
                                  post,
                                  onPreview: preview(occurrence),
                                  access: access,
                                ),
                            },
                        ],
                      );
                final selectedEntry = selectedCount == 1
                    ? selectedEntries.singleOrNull
                    : null;
                final selectedGroups = [
                  for (final entry
                      in selectedEntries.whereType<GroupContentEntry>())
                    GroupBookmarkPresentationData(
                      access: widget.access,
                      summary: entry.summary,
                    ),
                ];
                // Group actions must represent the entire selection.
                final groupActions =
                    selectedGroups.isNotEmpty &&
                        selectedGroups.length == selectedCount &&
                        presentation is BooruGroupSelectionPresentation
                    ? widget.groupSelectionActions ??
                          (presentation! as BooruGroupSelectionPresentation)
                              .buildSelectionActions
                    : null;
                final selectedPost = switch (selectedEntry) {
                  PostContentEntry(:final post) => post,
                  _ => null,
                };
                if (selectedEntry != null) {
                  projectionRef.watch(booruConfigProvider);
                }
                final columns = calculateGridCount(
                  size.maxWidth,
                  listing.gridSize,
                );
                final bottomInsets = ViewportBottomInsetsScope.maybeOf(context);
                final media = MediaFilterScope.maybeOf(context);
                final collectionControls = media?.collectionControls ?? false;
                final timeline = PostGridPrefetch(
                  controller: _controller,
                  filterIdentity: _controller.mediaFilter,
                  scrollController: _scroll,
                  child: RefreshIndicator(
                    onRefresh: _controller.refresh,
                    child: CustomScrollView(
                      controller: _scroll,
                      scrollCacheExtent: const ScrollCacheExtent.viewport(1),
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        ...widget.sliverHeaders,
                        if (widget.header case final header?)
                          SliverToBoxAdapter(child: header),
                        if (_controller.entries.isNotEmpty ||
                            _controller.mediaFilter.isActive ||
                            collectionControls ||
                            widget.toolbarControls.isNotEmpty ||
                            widget.toolbarAction != null ||
                            widget.toolbarMenuItems.isNotEmpty)
                          TimelineHeaderSliver(
                            keepVisible: listing.keepTimelineToolbarVisible,
                            reduceMotion: ref.watch(
                              settingsProvider.select(
                                (value) => value.reduceAnimations,
                              ),
                            ),
                            child: NativeContentConfigurationHeader(
                              count: _controller.entries.length,
                              counterLabel: widget.counterLabel?.call(
                                context,
                                _controller.entries.length,
                              ),
                              allowPageModeChange: widget.allowPageModeChange,
                              controls: [
                                ...widget.toolbarControls,
                                if (collectionControls)
                                  const MediaTimelineControls(),
                              ],
                              action: widget.toolbarAction,
                              menuItems: widget.toolbarMenuItems,
                            ),
                          ),
                        if (_controller.entries.isEmpty &&
                            !_controller._loaded &&
                            _controller.errors.value == null)
                          PostGridConstraints(
                            crossAxisCount: columns,
                            child: SliverPostGridPlaceHolder(
                              listType: listing.imageListType,
                              spacing: listing.imageGridSpacing,
                              aspectRatio: listing.imageGridAspectRatio,
                            ),
                          ),
                        SliverPadding(
                          padding: EdgeInsets.all(listing.imageGridPadding),
                          sliver: listing.imageListType == ImageListType.masonry
                              ? SliverMasonryGrid.count(
                                  key: ValueKey(
                                    _controller
                                        .viewerEntries
                                        .firstOrNull
                                        ?.occurrenceId,
                                  ),
                                  crossAxisCount: columns,
                                  mainAxisSpacing: listing.imageGridSpacing,
                                  crossAxisSpacing: listing.imageGridSpacing,
                                  childCount: _controller.entries.length,
                                  itemBuilder: (context, index) => _indexedCard(
                                    context,
                                    index,
                                    ratio: listing.imageGridAspectRatio,
                                  ),
                                )
                              : SliverGrid.builder(
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: columns,
                                        childAspectRatio:
                                            listing.imageGridAspectRatio,
                                        mainAxisSpacing:
                                            listing.imageGridSpacing,
                                        crossAxisSpacing:
                                            listing.imageGridSpacing,
                                      ),
                                  itemCount: _controller.entries.length,
                                  itemBuilder: (context, index) =>
                                      _indexedCard(context, index),
                                ),
                        ),
                        SliverToBoxAdapter(child: _footer(context)),
                        if (bottomInsets != null)
                          ValueListenableBuilder<ViewportBottomInsets>(
                            valueListenable: bottomInsets,
                            builder: (_, insets, _) => SliverToBoxAdapter(
                              child: SizedBox(height: insets.endClearance),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
                final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
                final bottomPadding = MediaQuery.viewPaddingOf(context).bottom;
                final viewport = Stack(
                  children: [
                    Positioned.fill(
                      child: NavigationScrollBoundary(child: timeline),
                    ),
                    if (bottomInsets == null)
                      _scrollToTop(
                        bottomInset > bottomPadding
                            ? bottomInset
                            : bottomPadding,
                      )
                    else
                      ValueListenableBuilder<ViewportBottomInsets>(
                        valueListenable: bottomInsets,
                        builder: (_, insets, _) => _scrollToTop(insets.visible),
                      ),
                  ],
                );
                final content = SelectionMode(
                  controller: _selection,
                  options: ref.watch(selectionOptionsProvider),
                  scrollController: _scroll,
                  child: SelectionInput(
                    controller: _selection,
                    itemCount: _selection.entries.length,
                    child: Column(
                      children: [
                        Expanded(
                          child: Focus(
                            autofocus: true,
                            child: OrderedSelectionCanvas(
                              controller: _selection,
                              child: viewport,
                            ),
                          ),
                        ),
                        if (_selection.isActive)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: size.maxHeight * .45,
                            ),
                            child: SingleChildScrollView(
                              child: CollectionSelectionBar(
                                key: ValueKey(_actionRevision),
                                dispatch: (
                                  owner: context,
                                  current: canDispatch,
                                ),
                                controller: _selection,
                                actions: [
                                  ?nativeFavorite,
                                  if (selectedPost != null &&
                                      canFindOnOtherProfiles(
                                        ref,
                                        selectedPost,
                                        access: widget.access,
                                      ))
                                    MultiSelectButton(
                                      icon: const Icon(Icons.travel_explore),
                                      name: context.t.post.cross_profile.action,
                                      menuOnly: true,
                                      onPressed: () {
                                        if (!canDispatch()) return;
                                        unawaited(
                                          findOnOtherProfiles(
                                            ref,
                                            selectedPost,
                                            access: widget.access,
                                          ),
                                        );
                                      },
                                    ),
                                  if (selectedEntry is GroupContentEntry &&
                                      canFindPixivWorkOnOtherProfiles(
                                        ref,
                                        selectedEntry.reference,
                                        widget.access,
                                      ))
                                    MultiSelectButton(
                                      icon: const Icon(Icons.travel_explore),
                                      name: context.t.post.cross_profile.action,
                                      menuOnly: true,
                                      onPressed: () {
                                        if (!canDispatch()) return;
                                        unawaited(
                                          findPixivWorkOnOtherProfiles(
                                            ref,
                                            selectedEntry.reference,
                                            widget.access,
                                          ),
                                        );
                                      },
                                    ),
                                  if (groupActions != null)
                                    ...groupActions(context, selectedGroups),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
                return NavigationSelectionBridge(
                  controller: _selection,
                  selected: false,
                  child: content,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _masonryCard(BuildContext context, int index, double fallbackRatio) {
    final entry = _controller.entries[index];
    final ratio = switch (entry) {
      PostContentEntry(:final post) => post.aspectRatio ?? fallbackRatio,
      GroupContentEntry(:final summary)
          when summary.cover?.width != null && summary.cover?.height != null =>
        summary.cover!.width! / summary.cover!.height!,
      _ => fallbackRatio,
    };
    final title = switch (entry) {
      PostContentEntry(:final title) => title,
      GroupContentEntry(:final summary) => summary.title,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // Titles sit below the cover, so reserve their measured height as
        // part of the masonry card's extent.
        final captionHeight = title == null || title.isEmpty
            ? 0.0
            : GridCardTitle.measureHeight(context, title, width - 4);
        return SizedBox(
          height: width / (ratio > 0 ? ratio : 1) + captionHeight + 4,
          child: _card(context, index),
        );
      },
    );
  }

  Widget _card(BuildContext context, int index) {
    final entry = _controller.entries[index];
    final group = entry is GroupContentEntry ? entry.summary : null;
    final post = entry is PostContentEntry ? entry.post : null;
    final occurrence = _controller.viewerEntries[index].occurrenceId;
    final selectionIndex = _selection.indexOf(occurrence);
    final selecting = _selection.isActive;
    final revision = _actionRevision;
    bool selectable() => _selectable(
      entry,
      ref
          .read(booruGroupCapabilityProvider(widget.access.key.engine))
          ?.presentation,
    );
    // A tap may also have started just before the range was claimed.
    bool canHandleGesture() =>
        _currentOccurrence(index, occurrence) &&
        !_selection.isDragInProgress &&
        (selectionIndex == null ||
            (_selection.indexOf(occurrence) == selectionIndex && selectable()));
    bool currentCard() =>
        revision == _actionRevision &&
        _currentOccurrence(index, occurrence) &&
        _selection.indexOf(occurrence) != null &&
        selectable();
    bool canPreview() =>
        selecting &&
        _selection.isActive &&
        !_selection.isDragInProgress &&
        currentCard();
    final cover = group?.cover;
    final image = cover == null
        ? post?.thumbnailImageUrl ?? ''
        : defaultStaticGridThumbnailUrl(
            thumbnail: cover.thumbnail.toString(),
            sample: (cover.sample ?? cover.thumbnail).toString(),
            original: (cover.original ?? cover.sample ?? cover.thumbnail)
                .toString(),
            isVideo: false,
            settings: ref.watch(
              gridThumbnailSettingsProvider(widget.access.config!.auth),
            ),
          );
    if (entry case PostContentEntry(:final post, :final title)) {
      final enabled = selectionIndex != null && NavigationActivity.of(context);
      final item = PostGridItem(
        // Like Group cards, re-register cached bounds on mode changes:
        // selection_mode clears them on disable, even for mounted rows.
        key: enabled ? ValueKey((occurrence, selecting)) : null,
        post: post,
        index: selectionIndex ?? index,
        useHero: false,
        multiSelectEnabled: _selection.isActive,
        selectionEnabled: enabled,
        config: widget.access.config!.auth,
        // Configured gestures dispatch inside the tile, bypassing _open.
        canHandleGesture: canHandleGesture,
        onSelectionPreview: () {
          if (context.mounted && canPreview()) _preview(post, occurrence);
        },
        onTap: (media) => _open(index, media.url, occurrence: occurrence),
      );
      // The shared Post tile yields a configured long press to its enclosing
      // menu. Native listings have no Post action menu of their own.
      final tile = !enabled
          ? item
          : Consumer(
              builder: (context, ref, _) {
                if (!ref.watch(postGridLongPressOpensMenuProvider)) return item;
                return KurumiContextMenu(
                  triggers: !_selection.isActive,
                  menuItemsBuilder: (_) => [
                    KurumiContextMenuTile(
                      title: context.t.generic.action.select,
                      leading: const Icon(Icons.checklist),
                      onTap: () {
                        if (!context.mounted ||
                            _selection.isActive ||
                            !currentCard()) {
                          return;
                        }
                        final current = _selection.indexOf(occurrence);
                        if (current != null) {
                          _selection.enable(initialSelected: [current]);
                        }
                      },
                    ),
                  ],
                  child: item,
                );
              },
            );
      if (title == null || title.isEmpty) return tile;
      return Padding(
        padding: const EdgeInsets.all(2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: tile),
            GridCardTitle(title),
          ],
        ),
      );
    }
    void tap() {
      if (!context.mounted || !canHandleGesture()) return;
      if (selecting && !_selection.isActive) return;
      if (selectionIndex == null ||
          !handleSelectionTap(context, selectionIndex)) {
        _open(index, image, occurrence: occurrence);
      }
    }

    final thumbnail = image.isEmpty
        ? const Center(child: Icon(Icons.image_not_supported_outlined))
        : BooruImage(
            imageUrl: image,
            config: widget.access.config!.auth,
            fit:
                ref.watch(imageListingSettingsProvider).imageListType ==
                    ImageListType.classic
                ? BoxFit.contain
                : BoxFit.cover,
            forceCover:
                ref.watch(imageListingSettingsProvider).imageListType ==
                ImageListType.standard,
          );
    final quickAction = group == null || _selection.isActive
        ? null
        : widget.groupQuickAction?.call(context, group);
    PoolGridItem tile([Widget Function(Widget)? thumbnailBuilder]) =>
        PoolGridItem(
          category: group == null
              ? null
              : widget.groupLabel?.call(context, group),
          name: group?.title,
          total: group?.memberCount,
          showKindIcon: widget.showGroupBadgeIcon,
          trailingAction: quickAction,
          image: thumbnail,
          thumbnailBuilder: thumbnailBuilder,
          onTap: tap,
        );
    final presentation = group == null
        ? null
        : ref
              .watch(booruGroupCapabilityProvider(group.reference.engine))
              ?.presentation;
    if (presentation is BooruGroupSelectionPresentation) {
      if (selectionIndex == null) return tile();
      return GestureDetector(
        key: ValueKey((occurrence, selecting)),
        onTap: tap,
        onLongPress: _selection.isActive || !NavigationActivity.of(context)
            ? null
            : () {
                if (!context.mounted || !canHandleGesture()) return;
                _selection.enable(initialSelected: [selectionIndex]);
              },
        child: SelectableBuilder(
          index: selectionIndex,
          builder: (context, selected) => tile(
            (cover) => KurumiSelectableItem(
              isInSelectionMode: _selection.isActive,
              isSelected: selected,
              previewLabel: context.t.post.action.preview_item(
                item: group?.title ?? '#${index + 1}',
              ),
              onPreview: () {
                if (context.mounted && canPreview()) {
                  _open(index, image, occurrence: occurrence);
                }
              },
              item: cover,
            ),
          ),
        ),
      );
    }
    return presentation is BooruMediaGroupBookmarkPresentation && group != null
        ? (presentation! as BooruMediaGroupBookmarkPresentation)
              .wrapBookmarkMenu(
                context,
                GroupBookmarkPresentationData(
                  access: widget.access,
                  summary: group,
                ),
                tile(),
              )
        : tile();
  }

  RawDialogRoute<void>? _previewRoute;

  void _retirePreview() {
    final route = _previewRoute;
    if (route == null) return;
    _previewRoute = null;
    // Source replacement can happen during build. Remove only our own route.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
  }

  void _preview(Post post, Object occurrence) {
    final source = _controller;
    final access = source.access;
    final visibility = contentPostVisibilityProvider((
      access: access.key,
      post: post,
    ));
    if (_previewRoute != null || ref.read(visibility).asData?.value != true) {
      return;
    }
    late final RawDialogRoute<void> route;
    Widget preview(BuildContext context, WidgetRef ref, Widget? child) {
      if (_previewRoute != route) return const SizedBox.shrink();
      final current = ref.watch(contentAccessContextProvider(access.key));
      if (current == null ||
          !current.hasSameAuthorization(access) ||
          ref.watch(visibility).asData?.value != true ||
          !source.viewerEntries.any(
            (entry) => entry.occurrenceId == occurrence,
          )) {
        _retirePreview();
        return const SizedBox.shrink();
      }
      return CurrentBooruConfigScope(
        config: access.config!,
        accessKey: access.key,
        requireAccess: true,
        child: QuickPreviewImageDialog(post: post, config: access.config!.auth),
      );
    }

    route = RawDialogRoute<void>(
      barrierDismissible: false,
      pageBuilder: (_, _, _) => _previewRoute != route
          ? const SizedBox.shrink()
          : ListenableBuilder(
              listenable: source,
              builder: (_, _) => Consumer(builder: preview),
            ),
    );
    _previewRoute = route;
    unawaited(
      Navigator.of(context, rootNavigator: true).push(route).whenComplete(() {
        if (_previewRoute == route) _previewRoute = null;
      }),
    );
  }

  bool _currentOccurrence(int index, Object occurrence) =>
      _sourceActive &&
      index >= 0 &&
      index < _controller.viewerEntries.length &&
      _controller.viewerEntries[index].occurrenceId == occurrence;

  void _open(int index, String image, {required Object occurrence}) {
    if (!_currentOccurrence(index, occurrence)) return;
    goToPostDetailsPageCore<Post>(
      ref: ref,
      posts: [
        for (final item in _controller.entries)
          if (item is PostContentEntry) item.post,
      ],
      initialIndex: index,
      initialThumbnailUrl: image.isEmpty ? null : image,
      hero: false,
      config: widget.access.config,
      entries: _controller.viewerEntries.toList(),
      entrySource: ViewerEntryLiveSource(
        changes: _controller,
        entries: () => _controller.viewerEntries.toList(),
        pagination: PostDetailsLiveSource(
          changes: _controller,
          posts: () => [
            for (final item in _controller.entries)
              if (item is PostContentEntry) item.post,
          ],
          hasMore: () =>
              widget.pageMode == PageMode.infinite && _controller.hasMore,
          loading: () => _controller.loadingMore,
          failed: () => _controller.errors.value != null,
          fetchMore: _controller.fetchMore,
        ),
      ),
    );
  }

  Widget _scrollToTop(double obstruction) => Positioned(
    right: 12,
    bottom: obstruction + 8,
    child: KurumiScrollToTop(
      scrollController: _scroll,
      layoutChanges: _controller,
      child: KurumiScrollToTopButton(onPressed: () => _scroll.jumpTo(0)),
    ),
  );

  Widget _footer(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_controller.loadingMore &&
            !_controller.refreshing &&
            _controller.entries.isNotEmpty)
          const CircularProgressIndicator(),
        if (!_controller.loadingMore &&
            _controller._loaded &&
            _controller.entries.isEmpty &&
            _controller.errors.value == null)
          Text(context.t.search.no_result),
        if (_controller.errors.value != null)
          Text(context.t.search.errors.failed_to_load_data),
        if (!_controller.loadingMore && _controller.errors.value != null)
          TextButton(
            onPressed: _controller.retry,
            child: Text(context.t.generic.action.retry),
          ),
        if (widget.pageMode == PageMode.paginated)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: _controller.page > 1 && !_controller.loadingMore
                    ? () => _controller.loadPage(_controller.page - 1)
                    : null,
                icon: const Icon(Icons.chevron_left),
                tooltip: context.t.generic.action.back,
              ),
              Text('${_controller.page}'),
              IconButton(
                onPressed: _controller.hasMore && !_controller.loadingMore
                    ? () => _controller.loadPage(_controller.page + 1)
                    : null,
                icon: const Icon(Icons.chevron_right),
                tooltip: context.t.infinite_scroll.next_page,
              ),
            ],
          )
        else if (_controller.hasMore &&
            !_controller.loadingMore &&
            _controller.errors.value == null)
          TextButton(
            onPressed: _controller.fetchMore,
            child: Text(context.t.infinite_scroll.load_more),
          ),
      ],
    ),
  );

  @override
  void dispose() {
    _retirePreview();
    _competingCardPress.dispose();
    _selection.dispose();
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }
}

typedef _RangeOrigin = ({
  NativeContentController source,
  int card,
  Object occurrence,
  int? index,
});

// Bulk gestures use the last painted indices. A filter or refresh may have
// changed their meaning before the next build reconciles the controller.
class _NativeSelection extends OrderedSelectionController<Object> {
  _NativeSelection(this._sourceActive, this._bulkCurrent)
    : super(exitWhenSelectionRemoved: true);

  final bool Function() _sourceActive;
  final bool Function() _bulkCurrent;

  // Title taps via SelectableBuilder, the footer and Ctrl+A can bypass the
  // image's tap guard while a retired grid is still mounted.
  @override
  void toggleItem(int item) {
    if (_sourceActive()) super.toggleItem(item);
  }

  @override
  void selectAll(List<int> items) {
    if (_bulkCurrent()) super.selectAll(items);
  }

  @override
  void deselectAll() {
    if (_bulkCurrent()) super.deselectAll();
  }

  // Ctrl+A enables selection before selecting the registered indices.
  @override
  void enable({List<int>? initialSelected}) {
    if (initialSelected == null ? !_bulkCurrent() : !_sourceActive()) return;
    super.enable(initialSelected: initialSelected);
  }

  @override
  void click(int index, {bool range = false, bool additive = false}) {
    // Shift-click can span a retired anchor even when the target is current.
    if (range && !_bulkCurrent()) return;
    super.click(index, range: range, additive: additive);
  }
}

/// A pending card tap (including a preview button) can straddle both ends
/// of a range. Stay passive until the ordered canvas actually wins a drag.
class _NativeRangeSelection extends _NativeSelection
    implements GestureArenaMember {
  _NativeRangeSelection(super._sourceActive, super._bulkCurrent, this._current);

  final bool Function(_RangeOrigin, int) _current;
  final _pending = <int, ({GestureArenaEntry entry, _RangeOrigin origin})>{};
  _RangeOrigin? _resolving;
  _RangeOrigin? _owner;
  AutoScrollManager? _manager;

  void watchCard(
    int pointer,
    NativeContentController source,
    int card,
    Object occurrence,
  ) {
    if (!isActive || options.dragSelection == null) return;
    _pending[pointer] = (
      entry: GestureBinding.instance.gestureArena.add(pointer, this),
      origin: (
        source: source,
        card: card,
        occurrence: occurrence,
        index: indexOf(occurrence),
      ),
    );
  }

  void withdraw(int pointer) =>
      _pending.remove(pointer)?.entry.resolve(GestureDisposition.rejected);

  @override
  void acceptGesture(int pointer) => _pending.remove(pointer);

  @override
  void rejectGesture(int pointer) {
    // Like OrderedSelectionCanvas, retain the down identity only through
    // synchronous arena resolution. Rejection alone does not claim a range.
    final pending = _pending.remove(pointer);
    if (pending == null) return;
    _resolving = pending.origin;
    scheduleMicrotask(() => _resolving = null);
  }

  bool _valid(_RangeOrigin origin, int target) {
    if (!isActive || target < 0 || target >= entries.length) return false;
    var through = target;
    for (final index in selection) {
      if (index > through) through = index;
    }
    return _current(origin, through);
  }

  @override
  void startRangeSelection(int index) {
    final origin = _resolving;
    _resolving = null;
    if (isDragInProgress ||
        origin == null ||
        origin.index != index ||
        !_valid(origin, index)) {
      return;
    }
    super.startRangeSelection(index);
    if (!isDragInProgress) return;
    _owner = origin;
    // Flutter rejected the initiating entry before invoking onDragStarted.
    // Only competitors remain; resolving each can synchronously remove it.
    for (final pointer in _pending.keys.toList()) {
      _pending[pointer]?.entry.resolve(GestureDisposition.accepted);
    }
  }

  bool _continueRange(int target) {
    if (!isDragInProgress) return false;
    final owner = _owner;
    if (owner != null && _valid(owner, target)) return true;
    // Finish, don't cancel: cancellation replays the pre-drag selection.
    endRangeSelection();
    return false;
  }

  @override
  void handleDragUpdate(Offset globalPosition) {
    if (_continueRange(_owner?.index ?? -1)) {
      super.handleDragUpdate(globalPosition);
    }
  }

  @override
  void handleDragOver(int index) {
    if ((ownsDragUpdate?.call() ?? false) && _continueRange(index)) {
      super.handleDragOver(index);
    }
  }

  @override
  void endRangeSelection() {
    _owner = null;
    super.endRangeSelection();
  }

  @override
  void cancelDrag() {
    _owner = null;
    super.cancelDrag();
  }

  @override
  void disable({bool clearSelection = true}) {
    _owner = null;
    super.disable(clearSelection: clearSelection);
  }

  @override
  void setAutoScrollManager(AutoScrollManager? manager) {
    _manager?.onScrollUpdate = null;
    // ignore: invalid_use_of_internal_member
    super.setAutoScrollManager(manager);
    _manager = manager;
    if (manager == null) return;
    final update = manager.onScrollUpdate;
    manager.onScrollUpdate = () {
      // The package determines the target itself, bypassing handleDragOver.
      if (_manager == manager && _continueRange(entries.length - 1)) {
        update?.call();
      }
    };
  }

  @override
  void dispose() {
    _manager?.onScrollUpdate = null;
    _manager = null;
    _pending.keys.toList().forEach(withdraw);
    super.dispose();
  }
}

/// Pure source/page state is testable independently from a rendered viewport.
final class NativeContentController extends ChangeNotifier
    implements TimelineContinuationController {
  NativeContentController({
    required this.access,
    required this.fetchPage,
    required this.current,
    this.pageMode = PageMode.infinite,
    this.initialPage = 1,
    this.onRefresh,
    GifTimingReader? readGifTiming,
  }) : page = initialPage {
    if (readGifTiming != null) {
      _gifTimings = GifTimingProjection(readGifTiming, () {
        if (_disposed || !current() || !_mediaFilter.filtersDuration) return;
        _projectEntries();
        notifyListeners();
      });
    }
  }
  final ContentAccessContext access;
  final Future<NativeContentPage> Function(int page) fetchPage;
  final bool Function() current;
  final int initialPage;
  final VoidCallback? onRefresh;
  @override
  final PageMode pageMode;
  final _errors = ValueNotifier<Object?>(null);
  @override
  ValueNotifier<Object?> get errors => _errors;
  final entries = <ContentEntry>[];
  final viewerEntries = <ViewerEntry>[];
  final _loadedEntries = <(ContentEntry, ViewerEntry)>[];
  var _mediaFilter = const PostMediaFilter();
  GifTimingProjection? _gifTimings;

  PostMediaFilter get mediaFilter => _mediaFilter;

  void setMediaFilter(PostMediaFilter filter) {
    if (_disposed || filter == _mediaFilter) return;
    _mediaFilter = filter;
    _updateGifTiming();
    _projectEntries();
    notifyListeners();
  }

  void _updateGifTiming() {
    _gifTimings?.update(
      _mediaFilter,
      _loadedEntries
          .map((pair) => pair.$1)
          .whereType<PostContentEntry>()
          .map((entry) => entry.post),
    );
  }

  void _projectEntries({int from = 0}) {
    if (from == 0) {
      entries.clear();
      viewerEntries.clear();
    }
    for (final (entry, viewerEntry) in _loadedEntries.skip(from)) {
      final matches = switch (entry) {
        PostContentEntry(:final post) => _mediaFilter.matches(
          post,
          gifSeconds: _gifTimings?.secondsFor(post),
        ),
        GroupContentEntry(:final loadedOriginalFormats, :final mediaType) =>
          _mediaFilter.matchesGroup(
            originals: loadedOriginalFormats,
            type: mediaType,
          ),
      };
      if (!matches) continue;
      entries.add(entry);
      viewerEntries.add(viewerEntry);
    }
  }

  @override
  var refreshing = false;
  @override
  var loadingMore = false;
  var _manualContinuationRevision = 0;
  @override
  int get continuationDispatchRevision => _continuationDispatchRevision;
  var _continuationDispatchRevision = 0;
  @override
  int get manualContinuationRevision => _manualContinuationRevision;
  @override
  var hasMore = true;
  int page;
  var _disposed = false;
  var _generation = 0;
  var _loaded = false;
  int? _failedPage;
  int Function(int)? indexForPosition;
  CancelToken? _request;

  Future<void> refresh() async {
    if (_disposed || !current()) return;
    _generation++;
    _request?.cancel('Native timeline refreshed');
    loadingMore = false;
    refreshing = true;
    // Retain usable content and pagination until an authorized replacement.
    _loaded = false;
    onRefresh?.call();
    await _load(initialPage, replace: true);
  }

  Future<void> loadPage(int requested) => _load(requested, replace: true);
  Future<void> retry() => _load(
    _failedPage ?? page,
    replace: !_loaded || pageMode == PageMode.paginated,
  );
  @override
  Future<void> fetchMore({
    bool Function()? canStart,
    bool Function()? canAdmit,
  }) {
    if (canStart == null && !_disposed && !loadingMore && hasMore) {
      _manualContinuationRevision++;
      notifyListeners();
    }
    return _load(
      _loaded ? page + 1 : initialPage,
      replace: !_loaded || pageMode == PageMode.paginated,
      canStart: canStart,
      canAdmit: canAdmit,
    );
  }

  Future<void> _load(
    int requested, {
    required bool replace,
    bool Function()? canStart,
    bool Function()? canAdmit,
  }) async {
    if (_disposed ||
        loadingMore ||
        requested < 1 ||
        !current() ||
        (!replace && !hasMore) ||
        !(canStart?.call() ?? true)) {
      return;
    }
    final generation = _generation;
    final token = CancelToken();
    _request = token;
    bool allowed() =>
        !_disposed &&
        generation == _generation &&
        !token.isCancelled &&
        current() &&
        (canAdmit?.call() ?? true);
    _continuationDispatchRevision++;
    loadingMore = true;
    _failedPage = null;
    errors.value = null;
    notifyListeners();
    try {
      final result = await runWithApiRequestContext(
        ApiRequestContext(
          cancelToken: token,
          replaySafety: ApiReplaySafety.safeRead,
          canStart: allowed,
          canAdmit: allowed,
        ),
        () => fetchPage(requested),
      );
      if (!allowed()) return;
      if (result.entries.any((entry) => !access.accepts(entry.reference))) {
        throw const FormatException('Foreign native listing entry');
      }
      if (replace) _loadedEntries.clear();
      final previousLength = _loadedEntries.length;
      final config = access.config!;
      final binding = access.key.profileId == null
          ? ViewerSourceBinding.publicRead(
              PostOrigin.fromSource(
                booruType: access.key.engine,
                booruId: access.key.engine.id,
                source: config.url,
              ),
            )
          : ViewerSourceBinding(config);
      for (final entry in result.entries) {
        final viewerEntry = switch (entry) {
          GroupContentEntry(:final summary) => GroupViewerEntry(
            summary: summary,
            occurrenceId: Object(),
            source: binding,
          ),
          PostContentEntry(:final post) => PostViewerEntry(
            post: post,
            occurrenceId: Object(),
            source: binding,
          ),
        };
        _loadedEntries.add((entry, viewerEntry));
      }
      _updateGifTiming();
      _projectEntries(from: previousLength);
      indexForPosition = result.indexForPosition;
      page = requested;
      hasMore = result.hasMore;
      _loaded = true;
    } catch (error) {
      if (allowed()) {
        _failedPage = requested;
        errors.value = error;
      }
    } finally {
      if (!_disposed && generation == _generation) {
        loadingMore = false;
        refreshing = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _gifTimings?.clear();
    _request?.cancel('Native timeline disposed');
    errors.dispose();
    super.dispose();
  }
}
