import '../types/timeline_post_grouping.dart';
import '../../../../bookmarks/src/types/bookmark_identity.dart';
import '../../../../selection/ordered_selection_controller.dart';

import 'package:foundation/performance.dart';

import '../../../../../foundation/performance/performance_navigation.dart';

// Dart imports:
import 'dart:async';
import 'dart:math';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/rendering.dart';
import 'package:foundation/widgets.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../../../../foundation/html.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../boorus/engine/providers.dart';
import '../../../../configs/config/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../configs/create/routes.dart';
import '../../../../configs/manage/providers.dart';
import '../../../../configs/manage/widgets.dart';
import '../../../../content/content_media_access.dart';
import '../../../../content/content_access_provider.dart';
import '../../../../configs/search/types.dart';
import '../../../../errors/providers.dart';
import '../../../../settings/providers.dart';
import '../../../post/types.dart';
import '../../../filter/src/widgets/media_filter_view.dart';
import '../../../../search/options/media_search_controls.dart';
import '../../widgets.dart';
import '../_internal/raw_post_grid.dart';
import '../_internal/sliver_post_grid.dart';
import '../providers/providers.dart';
import '../types/post_action_snapshot.dart';
import '../types/grid_thumbnail_url_generator.dart';
import '../types/active_blacklist_count.dart';
import 'post_grid_prefetch.dart';
import 'post_grid_controller.dart';

typedef IndexedSelectableWidgetBuilder<T extends Post> = Widget Function(
  BuildContext context,
  int index,
  AutoScrollController autoScrollController,
  bool useHero,
);

class PostGrid<T extends Post> extends ConsumerStatefulWidget {
  const PostGrid({
    required this.controller,
    super.key,
    this.sliverHeaders,
    this.scrollController,
    this.blacklistedIdString,
    this.selectionModeController,
    this.safeArea = true,
    this.itemBuilder,
    this.body,
    this.gridBuilder,
    this.header,
    this.bottomInset = 0,
    this.selectionScope,
    this.selectionKeysBuilder,
    this.multiSelectActions,
    this.scrollToTopButton,
    this.enablePullToRefresh,
    this.showLoadMoreButton = true,
    this.cacheExtent,
    this.automaticContinuationEnabled = true,
    this.refreshAtStart = true,
    this.fillShortPages = false,
    this.compactErrors = false,
    this.showHeaderWhileRefreshing = false,
    this.showHeaderOnError = false,
  });

  final List<Widget>? sliverHeaders;
  final AutoScrollController? scrollController;
  final bool safeArea;
  final String? blacklistedIdString;
  final SelectionModeController? selectionModeController;
  final PostGridController<T> controller;
  final IndexedSelectableWidgetBuilder<T>? itemBuilder;
  final Widget? body;

  /// Presentation projection only; item indices still refer to raw posts.
  final Widget Function(BuildContext, IndexedWidgetBuilder)? gridBuilder;
  final Widget? header;
  final double bottomInset;
  final Object? selectionScope;

  /// Optional typed display entries, while the controller stays a Post list.
  final List<Object> Function(List<T>)? selectionKeysBuilder;
  final Widget? multiSelectActions;
  final Widget? scrollToTopButton;
  final bool? enablePullToRefresh;
  final bool showLoadMoreButton;
  final double? cacheExtent;

  /// Cached feeds do not opt into remote history until the user requests it.
  final bool automaticContinuationEnabled;
  final bool refreshAtStart;
  final bool fillShortPages;
  final bool compactErrors;
  final bool showHeaderWhileRefreshing;
  final bool showHeaderOnError;

  @override
  ConsumerState<PostGrid<T>> createState() => _PostGridState();
}

class _PostGridState<T extends Post> extends ConsumerState<PostGrid<T>> {
  late final AutoScrollController _autoScrollController =
      widget.scrollController ?? AutoScrollController();
  late final SelectionModeController _selectionModeController;

  final ValueNotifier<bool> _disableHero = ValueNotifier(false);

  @override
  void initState() {
    super.initState();

    _selectionModeController =
        widget.selectionModeController ?? OrderedSelectionController<Object>();
  }

  @override
  void dispose() {
    super.dispose();
    if (widget.selectionModeController == null) {
      _selectionModeController.dispose();
    }

    if (widget.scrollController == null) {
      _autoScrollController.dispose();
    }

    _disableHero.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaScope = MediaFilterScope.maybeOf(context);
    final collectionControls = mediaScope?.collectionControls ?? false;
    final localMediaFilter = mediaScope?.localFilter;
    final grid = PerformanceScreenScope(
      screen: PerfScreen.searchGrid,
      priority: 0,
      child: _InheritedAutoScrollController(
        controller: _autoScrollController,
        child: RawPostGrid(
          refreshAtStart: widget.refreshAtStart,
          showHeaderWhileRefreshing: widget.showHeaderWhileRefreshing,
          options: PostGridOptions(
            cacheExtent: widget.cacheExtent,
            hapticFeedbackLevel: ref.watch(hapticFeedbackLevelProvider),
            gridSize: ref.watch(
              imageListingSettingsProvider.select((v) => v.gridSize),
            ),
          ),
          sliverHeaders: [
            ...widget.sliverHeaders ?? [],
            _DisableGridItemHeroOnPop(disableHero: _disableHero),
          ],
          scrollController: _autoScrollController,
          bottomInset: widget.bottomInset,
          selectionScope: (ref.watchConfigAuth, widget.selectionScope),
          selectionKeysBuilder:
              widget.selectionKeysBuilder ??
              widget.controller.selectionKeysBuilder,
          footer: Consumer(
            builder: (_, ref, _) {
              return widget.multiSelectActions ??
                  PostSelectionActions(
                    selectionModeController: _selectionModeController,
                    postController: widget.controller,
                  );
            },
          ),
          blacklistedIdString: widget.blacklistedIdString,
          selectionModeController: _selectionModeController,
          selectionOptions: ref.watch(selectionOptionsProvider),
          controller: widget.controller,
          safeArea: widget.safeArea,
          enablePullToRefresh: widget.enablePullToRefresh ?? true,
          showLoadMoreButton: widget.showLoadMoreButton,
          gridHeader: ValueListenableBuilder(
            valueListenable: widget.controller.errors,
            builder: (context, errors, _) {
              return errors == null || widget.showHeaderOnError
                  ? widget.header ??
                        PostGridConfigurationHeader<T>(
                          controller: widget.controller,
                          selectionModeController: _selectionModeController,
                          additionalControls: [
                            if (collectionControls)
                              const MediaTimelineControls(),
                          ],
                        )
                  : const SizedBox.shrink();
            },
          ),
          topPageIndicator: Consumer(
            builder: (_, ref, _) {
              final visibleAtTop = ref.watch(
                imageListingSettingsProvider.select(
                  (v) => v.pageIndicatorPosition.isVisibleAtTop,
                ),
              );

              return visibleAtTop
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _PageIndicator<T>(),
                    )
                  : const SizedBox.shrink();
            },
          ),
          bottomPageIndicator: Consumer(
            builder: (_, ref, _) {
              final visibleAtBottom = ref.watch(
                imageListingSettingsProvider.select(
                  (v) => v.pageIndicatorPosition.isVisibleAtBottom,
                ),
              );

              return visibleAtBottom
                  ? SafeArea(
                      top: false,
                      left: false,
                      right: false,
                      child: _PageIndicator<T>(),
                    )
                  : const SizedBox.shrink();
            },
          ),
          scrollToTopButton:
              widget.scrollToTopButton ??
              PostGridScrollToTopButton(
                controller: widget.controller,
                autoScrollController: _autoScrollController,
              ),
          onNextPage: () => _goToNextPage(
            widget.controller,
            _autoScrollController,
          ),
          onPreviousPage: () => _goToPreviousPage(
            widget.controller,
            _autoScrollController,
          ),
          body:
              widget.body ??
              (widget.gridBuilder ??
                  (context, itemBuilder) => PostGridSliver<T>(
                    postController: widget.controller,
                    itemBuilder: itemBuilder,
                    compactErrors: widget.compactErrors,
                  ))(
                context,
                (context, index) => ValueListenableBuilder(
                  valueListenable: _disableHero,
                  builder: (_, disableHero, _) {
                    final customItem = widget.itemBuilder?.call(
                      context,
                      index,
                      _autoScrollController,
                      !disableHero,
                    );

                    if (customItem != null) return customItem;

                    return PostGridContextMenu(
                      index: index,
                      controller: widget.controller,
                      child: DefaultImageGridItem(
                        index: index,
                        autoScrollController: _autoScrollController,
                        controller: widget.controller,
                        useHero: !disableHero,
                        config: ref.watchConfigAuth,
                      ),
                    );
                  },
                ),
              ),
        ),
      ),
    );
    return PostGridPrefetch(
      enabled: widget.automaticContinuationEnabled,
      filterIdentity: localMediaFilter,
      // A viewer covering an ordinary Post grid can still use its live results.
      retainDispatchedPages: !widget.controller.retainItemsOnContinuationError,
      scrollOnly:
          !widget.fillShortPages &&
          ref.watchConfigAuth.booruType == BooruType.rule34video,
      onHidden: widget.controller.retainItemsOnContinuationError
          ? () => scheduleMicrotask(widget.controller.cancelContinuation)
          : null,
      canContinue: () =>
          (widget.refreshAtStart || widget.controller.hasLoadedPage) &&
          widget.controller.continuationError.value == null,
      controller: widget.controller,
      scrollController: _autoScrollController,
      child: grid,
    );
  }
}

class PostSelectionActions<T extends Post> extends ConsumerWidget {
  const PostSelectionActions({
    required this.selectionModeController,
    required this.postController,
    super.key,
  });

  final SelectionModeController selectionModeController;
  final PostGridController<T> postController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListenableBuilder(
      listenable: Listenable.merge([selectionModeController, postController]),
      builder: (context, _) {
        final selectedPosts = postController.refreshing
            ? <T>[]
            : selectionModeController
                  .selectedFrom(postController.items.toList())
                  .toList();
        final snapshot = PostActionSnapshot.watch(ref, selectedPosts);
        final config = snapshot.commonConfig;
        final compatible =
            config != null &&
            selectedPosts.every((post) {
              final presentation = ref.watch(
                booruPostPresentationProvider(
                  PostPresentationRequest(
                    origin: post.origin,
                    data: post.booruData,
                  ),
                ),
              );
              return presentation is! GenericPostPresentation &&
                  presentation.supports(post.booruData);
            });
        final builder = compatible
            ? ref
                  .watch(booruBuilderProvider(config.auth))
                  ?.multiSelectionActionsBuilder
            : null;
        return builder == null
            ? DefaultMultiSelectionActions(postController: postController)
            : CurrentBooruConfigScope(
                config: config!,
                child: Builder(
                  builder: (context) =>
                      builder(context, selectionModeController, postController),
                ),
              );
      },
    );
  }
}

class PostGridContextMenu extends StatelessWidget {
  const PostGridContextMenu({
    required this.controller,
    required this.index,
    this.selectionIndex,
    required this.child,
    super.key,
  });

  final PostGridController<Post> controller;
  final int index;
  final int? selectionIndex;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller.itemsNotifier,
    builder: (context, posts, _) => Consumer(
      builder: (context, ref, _) {
        final post = index < posts.length ? posts[index] : null;
        final required = ref.watch(contentAccessRequiredProvider);
        final accessKey = ref.watch(currentContentAccessKeyProvider);
        final access = accessKey == null
            ? null
            : ref.watch(contentAccessContextProvider(accessKey));
        final originResolution = switch (post) {
          final Post post => const PostOriginResolver().resolve(
            post.origin,
            ref.watch(booruConfigProvider),
            allowProfileHintFallback: false,
          ),
          _ => null,
        };
        final config = required
            ? access?.config
            : switch (originResolution) {
                ResolvedPostOrigin(:final config) => config,
                _ => null,
              };
        final presentation = switch ((post, config)) {
          (final Post post, final BooruConfig _) => ref.watch(
            booruPostPresentationProvider(
              PostPresentationRequest(
                origin: post.origin,
                data: post.booruData,
              ),
            ),
          ),
          _ => null,
        };

        final contextMenuPresentation = _contextMenuPresentation(presentation);
        final Widget menu;
        if (post case final Post post
            when config != null &&
                presentation != null &&
                contextMenuPresentation != null &&
                presentation.supports(post.booruData)) {
          menu = contextMenuPresentation.buildGridContextMenu(
            context,
            post: post,
            index: index,
            selectionIndex: selectionIndex,
            child: child,
          );
        } else {
          menu = GeneralPostContextMenu(
            index: index,
            controller: controller,
            child: child,
          );
        }

        final selection = SelectionMode.maybeOf(context);
        final selectedIndex = selectionIndex ?? index;
        final targetKey =
            selection is OrderedSelectionController &&
                selectedIndex < selection.entries.length
            ? selection.entries[selectedIndex]
            : post == null
            ? null
            : BookmarkIdentity.tryFromPost(post) ?? ObjectKey(post);
        return CurrentBooruConfigScope(
          // Replacing a row closes its clicked-post menu, rather than updating
          // an already-open menu to act on the new occupant of that index.
          key: ValueKey((targetKey, config?.id)),
          config: config ?? BooruConfig.empty,
          child: menu,
        );
      },
    ),
  );
}

BooruPostGridContextMenuPresentation? _contextMenuPresentation(
  Object? presentation,
) => switch (presentation) {
  final BooruPostGridContextMenuPresentation presentation => presentation,
  _ => null,
};

class PostGridScrollToTopButton extends StatelessWidget {
  const PostGridScrollToTopButton({
    required this.controller,
    required this.autoScrollController,
    super.key,
    this.bottomPadding,
  });

  final PostGridController controller;
  final AutoScrollController autoScrollController;
  final double? bottomPadding;

  @override
  Widget build(BuildContext context) {
    final effectiveBottomPadding = bottomPadding ?? 0;
    final selectionModeController = SelectionMode.of(context);

    return _ScrollToTopPositioned(
      child: ListenableBuilder(
        listenable: selectionModeController,
        builder: (_, _) {
          final multiSelect = selectionModeController.isActive;

          return Padding(
            padding: multiSelect
                ? EdgeInsets.only(bottom: effectiveBottomPadding)
                : EdgeInsets.only(bottom: effectiveBottomPadding),
            child: KurumiScrollToTop(
              scrollController: autoScrollController,
              layoutChanges: controller.itemsNotifier,
              child: KurumiScrollToTopButton(
                onPressed: () {
                  autoScrollController.jumpTo(0);
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

Future<void> _goToNextPage(
  PostGridController<Post> controller,
  AutoScrollController scrollController,
) async {
  await controller.goToNextPage();
  scrollController.jumpTo(0);
}

Future<void> _goToPreviousPage(
  PostGridController<Post> controller,
  AutoScrollController scrollController,
) async {
  await controller.goToPreviousPage();
  scrollController.jumpTo(0);
}

class _ScrollToTopPositioned extends ConsumerWidget {
  const _ScrollToTopPositioned({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final padding = max(viewPadding.bottom, viewInsets.bottom);

    final bottomPadding = padding + 8;

    return Positioned(
      right: 12,
      bottom: bottomPadding,
      child: child,
    );
  }
}

class _PageIndicator<T extends Post> extends ConsumerWidget {
  const _PageIndicator();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = PostScope.of<T>(context);
    final scrollController = _InheritedAutoScrollController.of(context);

    final postsPerPage = ref.watch(
      imageListingSettingsProvider.select((v) => v.postsPerPage),
    );
    return ListenableBuilder(
      listenable: controller,
      builder: (_, _) => PageSelector(
        totalResults: controller.count.value,
        itemPerPage: controller.pageSize ?? postsPerPage,
        currentPage: controller.page,
        showLastPage: true,
        maxAccessiblePage: controller.maxPage.value,
        enableNextButton: (pagination) =>
            pagination.totalPages == null ||
            pagination.currentPage < pagination.totalPages!,
        enablePreviousButton: PaginationEnablers.alwaysEnabled,
        onPrevious: controller.hasPreviousPage()
            ? () => _goToPreviousPage(controller, scrollController)
            : null,
        onNext: controller.hasNextPage()
            ? () => _goToNextPage(controller, scrollController)
            : null,
        onPageSelect: (page) async {
          await controller.jumpToPage(page);
          scrollController.jumpTo(0);
        },
      ),
    );
  }
}

final _expandedProvider = StateProvider.autoDispose<bool?>((ref) => null);

class PostGridCountPopup extends StatelessWidget {
  const PostGridCountPopup({
    required this.controller,
    required this.count,
    this.loading = false,
    this.siteEstimate = false,
    this.loadingLabel,
    this.compactLoadingLabel,
    this.label,
    this.compactLabel,
    this.details = const [],
    this.sections = const [],
    super.key,
  });

  final PostGridController<Post> controller;
  final int? count;
  final bool loading;
  final bool siteEstimate;
  final String? loadingLabel;
  final String? compactLoadingLabel;
  final String Function(int)? label;
  final String Function(int)? compactLabel;
  final List<String> details;
  final List<Widget> sections;

  @override
  Widget build(BuildContext context) {
    final hasBlacklist = controller.hasBlacklist.value;
    final hidden = countActiveBlacklistPosts(
      controller.tagCounts.value,
      controller.activeFilters.value,
    );
    return TimelineCountPopup(
      count: count,
      loading: loading,
      siteEstimate: siteEstimate,
      loadingLabel: loadingLabel,
      compactLoadingLabel: compactLoadingLabel,
      label: label,
      compactLabel: compactLabel,
      details: details,
      sections: [
        if (hasBlacklist)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(context.t.blacklisted_tags.blacklisted_header_title),
              Text(
                context.t.posts.hidden_count(
                  hidden: hidden,
                  total: controller.allItems.length,
                ),
              ),
              _GridBlacklistControls(controller: controller),
            ],
          ),
        ...sections,
      ],
    );
  }
}

class _GridBlacklistControls extends StatelessWidget {
  const _GridBlacklistControls({
    required this.controller,
    this.axis = Axis.horizontal,
  });

  final PostGridController<Post> controller;
  final Axis axis;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ValueListenableBuilder(
        valueListenable: controller.visibleHiddenTags,
        builder: (_, hiddenTags, _) => BlacklistControls(
          hiddenTags: hiddenTags,
          onDisableAll: controller.disableAllTags,
          onEnableAll: controller.enableAllTags,
          onChanged: (tag, hide) {
            if (hide) {
              controller.enableTag(tag);
            } else {
              controller.disableTag(tag);
            }
          },
          axis: axis,
        ),
      ),
      const _BlacklistedTagsInterceptedNotice(),
    ],
  );
}

class PostGridConfigurationHeader<T extends Post> extends ConsumerWidget {
  const PostGridConfigurationHeader({
    this.axis = Axis.horizontal,
    this.blacklistOnly = false,
    this.controller,
    this.selectionModeController,
    this.additionalControls = const [],
    this.counterLabel,
    this.showCounter = true,
    this.countPopup,
    this.trailing,
    super.key,
  });

  final Axis axis;
  final bool blacklistOnly;
  final PostGridController<T>? controller;
  final SelectionModeController? selectionModeController;
  final List<Widget> additionalControls;
  final String? Function(PostGridController<T>)? counterLabel;
  final bool showCounter;
  final Widget? countPopup;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final imageGridPadding = ref.watch(
      imageListingSettingsProvider.select((v) => v.imageGridPadding),
    );

    final controller = this.controller ?? PostScope.of<T>(context);

    final expand = ref.watch(_expandedProvider);
    final expandNotifier = ref.watch(_expandedProvider.notifier);
    final auth = ref.watchConfigAuth;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final hasBlacklist = controller.hasBlacklist.value;
        if (blacklistOnly && !hasBlacklist) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: imageGridPadding),
          child: PostListConfigurationHeader(
            key: ValueKey((controller, auth)),
            blacklistChanges: controller,
            additionalControls: additionalControls,
            blacklistControls: _GridBlacklistControls(
              controller: controller,
              axis: axis,
            ),
            countPopup: countPopup,
            axis: axis,
            postCount: controller.total,
            counterLabel: controller.hasLocalMediaFilter
                ? context.t.posts.counter(n: controller.visibleCount)
                : counterLabel?.call(controller),
            showCounter: showCounter,
            initiallyExpanded: axis == Axis.vertical || (expand ?? false),
            onExpansionChanged: axis == Axis.vertical
                ? (value) => expandNotifier.state = value
                : null,
            hasBlacklist: hasBlacklist,
            trailing: !blacklistOnly && axis == Axis.horizontal
                ? trailing ??
                      PostGridConfigIconButton(
                        postController: controller,
                        selectionModeController: selectionModeController,
                      )
                : null,
            hiddenCount: countPopup == null
                ? countActiveBlacklistPosts(
                    controller.tagCounts.value,
                    controller.activeFilters.value,
                  )
                : null,
          ),
        );
      },
    );
  }
}

class _BlacklistedTagsInterceptedNotice extends ConsumerWidget {
  const _BlacklistedTagsInterceptedNotice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Kurumi.themeOf(context).colorScheme;
    final config = ref.watchConfig;
    final enable = config.blacklistConfigs?.enable;
    final mode = config.blacklistConfigs?.combinationMode;

    if (enable != true) {
      return const SizedBox.shrink();
    }

    if (mode == null) {
      return const SizedBox.shrink();
    }

    final blacklistConfigsMode = BlacklistCombinationMode.fromString(mode);

    return Padding(
      padding: const EdgeInsets.only(
        left: 12,
        right: 12,
        bottom: 12,
      ),
      child: AppHtml(
        data: switch (blacklistConfigsMode) {
          BlacklistCombinationMode.replace =>
            context.t.booru.search.blacklist_overridden.replace_notice,
          BlacklistCombinationMode.merge =>
            context.t.booru.search.blacklist_overridden.merge_notice,
        },
        style: AppHtml.hintStyle(colorScheme),
        onLinkTap: (url, _, _) {
          if (url == 'booru-profiles') {
            goToUpdateBooruConfigPage(
              ref,
              config: config,
              initialTab: 'search',
            );
          }
        },
      ),
    );
  }
}

/// Registers every projected member at the collection tile's geometry, so
/// returning from a viewer swipe to a hidden member finds the same anchor.
class PostGridScrollAnchor extends StatelessWidget {
  const PostGridScrollAnchor({
    required this.indices,
    required this.child,
    super.key,
  });
  final List<int> indices;
  final Widget child;

  /// Reuses raw-index tags across a grouped/raw presentation change. Capture
  /// before layout changes, then bring the same raw member back to its offset.
  static void preservePosition(
    BuildContext context,
    VoidCallback change, {
    bool Function()? isCurrent,
    TimelinePostGrouping? grouping,
  }) {
    final controller = context
        .getInheritedWidgetOfExactType<_InheritedAutoScrollController>()
        ?.controller;
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    ({int index, double top})? anchor;
    if (controller != null &&
        controller.hasClients &&
        controller.offset > 0 &&
        viewport is RenderBox &&
        viewport.hasSize) {
      final bounds = viewport.localToGlobal(Offset.zero) & viewport.size;
      final header = context
          .findAncestorRenderObjectOfType<RenderSliverPersistentHeader>()
          ?.child;
      // Global settings changes originate in the grid, outside its toolbar.
      // Account for pinned headers even when the caller is not inside one.
      final renderViewport = context
          .findAncestorRenderObjectOfType<RenderViewport>();
      var render = context.findRenderObject();
      while (render != null && render.parent != renderViewport) {
        render = render.parent;
      }
      final obstruction = renderViewport != null && render is RenderSliver
          ? renderViewport.maxScrollObstructionExtentBefore(render)
          : 0.0;
      final visibleTop = header != null && header.hasSize
          ? max(
              bounds.top + obstruction,
              header.localToGlobal(Offset.zero).dy + header.size.height,
            )
          : bounds.top + obstruction;
      for (final entry in controller.tagMap.entries) {
        final box = entry.value.context.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize) continue;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        if (rect.bottom <= visibleTop || rect.top >= bounds.bottom) continue;
        if (anchor == null ||
            rect.top < anchor.top ||
            (rect.top == anchor.top && entry.key < anchor.index)) {
          anchor = (index: entry.key, top: rect.top);
        }
      }
    }
    if (anchor != null && controller != null && grouping != null) {
      final remembered = grouping.rawScrollAnchor;
      if (remembered != null &&
          controller.tagMap[remembered] != null &&
          identical(
            controller.tagMap[remembered],
            controller.tagMap[anchor.index],
          )) {
        anchor = (index: remembered, top: anchor.top);
      }
      grouping.rawScrollAnchor = anchor.index;
    }
    change();
    final target = anchor;
    if (controller == null || target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      bool current() =>
          context.mounted &&
          controller.hasClients &&
          (isCurrent?.call() ?? true);
      if (!current()) return;
      unawaited(() async {
        final representative =
            grouping?.representativeIndex?.call(target.index) ?? target.index;
        await controller.scrollToIndex(
          representative,
          preferPosition: AutoScrollPosition.begin,
          duration: const Duration(milliseconds: 1),
        );
        if (!current()) return;
        final tag =
            controller.tagMap[target.index] ??
            controller.tagMap[representative];
        if (tag == null || !tag.mounted) return;
        final box = tag.context.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize) return;
        final delta = box.localToGlobal(Offset.zero).dy - target.top;
        final position = controller.position;
        controller.jumpTo(
          (controller.offset + delta).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
      }());
    });
  }

  @override
  Widget build(BuildContext context) => _ProjectedAutoScrollTag(
    key: ValueKey(indices.first),
    controller: _InheritedAutoScrollController.of(context),
    indices: indices,
    child: child,
  );
}

class _ProjectedAutoScrollTag extends AutoScrollTag {
  _ProjectedAutoScrollTag({
    required this.indices,
    required super.controller,
    required super.child,
    required super.key,
  }) : super(index: indices.first);
  final List<int> indices;

  @override
  AutoScrollTagState<_ProjectedAutoScrollTag> createState() =>
      _ProjectedAutoScrollTagState();
}

class _ProjectedAutoScrollTagState
    extends AutoScrollTagState<_ProjectedAutoScrollTag> {
  void _register() {
    for (final index in widget.indices) {
      widget.controller.tagMap[index] = this;
    }
  }

  void _remove(_ProjectedAutoScrollTag tag) {
    for (final index in tag.indices) {
      if (tag.controller.tagMap[index] == this) {
        tag.controller.tagMap.remove(index);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _register();
  }

  @override
  void didUpdateWidget(covariant _ProjectedAutoScrollTag oldWidget) {
    _remove(oldWidget);
    super.didUpdateWidget(oldWidget);
    _register();
  }

  @override
  void dispose() {
    _remove(widget);
    super.dispose();
  }
}

class PostGridSliver<T extends Post> extends ConsumerWidget {
  const PostGridSliver({
    required this.itemBuilder,
    required this.postController,
    this.displayItemCount,
    this.emptyBuilder,
    this.compactErrors = false,
    super.key,
  });

  final IndexedWidgetBuilder itemBuilder;
  final PostGridController<T> postController;
  final int? displayItemCount;
  final WidgetBuilder? emptyBuilder;
  final bool compactErrors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final imageGridPadding = ref.watch(
      imageListingSettingsProvider.select((value) => value.imageGridPadding),
    );
    final imageListType = ref.watch(
      imageListingSettingsProvider.select((value) => value.imageListType),
    );
    final imageGridSpacing = ref.watch(
      imageListingSettingsProvider.select((value) => value.imageGridSpacing),
    );
    final imageGridAspectRatio = ref.watch(
      imageListingSettingsProvider.select(
        (value) => value.imageGridAspectRatio,
      ),
    );
    final postsPerPage = ref.watch(
      imageListingSettingsProvider.select((value) => value.postsPerPage),
    );

    final imageGridBorderRadius = ref.watch(
      imageListingSettingsProvider.select((value) => value.imageBorderRadius),
    );

    final appErrorTranslator = ref.watch(
      appErrorTranslatorProvider(ref.watchConfigAuth),
    );
    final auth = ref.watchConfigAuth;
    final gridThumbnailUrlBuilder = ref.watch(
      gridThumbnailUrlGeneratorProvider(auth),
    );
    final gridThumbnailSettings = ref.watch(
      gridThumbnailSettingsProvider(auth),
    );
    final placeholderAspectRatio = gridThumbnailUrlBuilder
        .resolveLoadingPlaceholderAspectRatio(settings: gridThumbnailSettings);

    return SliverPostGrid(
      itemBuilder: itemBuilder,
      postController: postController,
      displayItemCount: displayItemCount,
      emptyBuilder: emptyBuilder,
      compactErrors: compactErrors,
      errorTranslator: appErrorTranslator,
      hasCaptions: auth.booruType == BooruType.rule34video,
      showRule34ChallengeRecovery: Uri.tryParse(auth.url)?.host == 'rule34.xxx',
      padding: EdgeInsets.symmetric(
        horizontal: imageGridPadding,
      ),
      listType: imageListType,
      spacing: imageGridSpacing,
      aspectRatio: imageGridAspectRatio,
      placeholderAspectRatio: placeholderAspectRatio,
      postsPerPage: postsPerPage,
      borderRadius: BorderRadius.circular(imageGridBorderRadius),
      httpHandshakeErrorActionBuilder: (context, error) =>
          const _ErrorHandshakeActionButton(),
      httpErrorActionBuilder: (context, httpStatusCode) => httpStatusCode == 401
          ? const _Error401ActionButton()
          : const SizedBox.shrink(),
    );
  }
}

class _ErrorHandshakeActionButton extends ConsumerWidget {
  const _ErrorHandshakeActionButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FilledButton(
      onPressed: () => goToUpdateBooruConfigPage(
        ref,
        config: ref.watchConfig,
        initialTab: 'network',
      ),
      child: const Text(
        'Change HTTP settings',
      ),
    );
  }
}

class _Error401ActionButton extends ConsumerWidget {
  const _Error401ActionButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Kurumi.themeOf(context);
    final config = ref.watchConfig;
    final apiKey = config.apiKey;
    final isEmptyApiKey = apiKey == null || apiKey.isEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            bottom: 12,
            left: 24,
            right: 24,
          ),
          child: Text(
            isEmptyApiKey
                ? context.t.booru.api_key.auth_error.empty_key_warning
                : context.t.booru.api_key.auth_error.invalid_key_warning,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
        FilledButton(
          onPressed: () => goToUpdateBooruConfigPage(
            ref,
            config: config,
            initialTab: 'auth',
          ),
          child: Text(context.t.booru.api_key.auth_error.edit_api_key),
        ),
      ],
    );
  }
}

class _DisableGridItemHeroOnPop extends ConsumerWidget {
  const _DisableGridItemHeroOnPop({
    required this.disableHero,
  });

  final ValueNotifier<bool> disableHero;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!Kurumi.enableHeroTransition) {
      return const SliverSizedBox.shrink();
    }

    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          disableHero.value = true;
        }
      },
      child: const SliverSizedBox.shrink(),
    );
  }
}

class _InheritedAutoScrollController extends InheritedWidget {
  const _InheritedAutoScrollController({
    required this.controller,
    required super.child,
  });

  final AutoScrollController controller;

  static AutoScrollController of(BuildContext context) {
    final result = context
        .dependOnInheritedWidgetOfExactType<_InheritedAutoScrollController>();

    if (result == null) {
      throw FlutterError(
        'No AutoScrollController found in context. Make sure to wrap your widget with AutoScrollController.',
      );
    }

    return result.controller;
  }

  @override
  bool updateShouldNotify(_InheritedAutoScrollController oldWidget) {
    return controller != oldWidget.controller;
  }
}
