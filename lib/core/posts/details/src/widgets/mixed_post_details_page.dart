import '../../../../content/content_access_provider.dart';
import '../../../../blacklists/viewer_rules.dart';
import '../../../../content/content_media_access.dart';

import 'package:dio/dio.dart';

import '../../../../http/client/coordination.dart';
import '../../../../../boorus/nhentai/galleries/information.dart';
import '../../../../../boorus/nhentai/galleries/mapper.dart';
import '../../../../../boorus/nhentai/galleries/related.dart';
import '../../../../../boorus/pixiv/works/work_creator_avatar.dart';
import '../../../../../boorus/rule34video/account/toolbar.dart';
import '../../../../../boorus/rule34video/viewer/providers.dart';

import 'package:foundation/performance.dart';

import '../../../../../foundation/performance/performance_navigation.dart';

// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

// Project imports:
import '../../../../boorus/booru/types.dart';
import '../../../../boorus/engine/providers.dart';
import '../../../../artists/types.dart';
import '../../../../content/groups/group_capability.dart';
import '../../../../content/groups/group_source_provider.dart';
import '../../../../content/groups/group_summary.dart';
import '../../../../content/types.dart'
    show ContentAccessContext, GroupMetadataKey;
import '../../../../configs/config/types.dart';
import '../../../../configs/manage/providers.dart';
import '../../../../navigation/destination_activity.dart';
import '../../../../local_media/local_media_details.dart';
import '../../../../local_media/local_media_reference.dart';
import '../../../../developer_options/providers.dart';
import '../../../../premiums/providers.dart';
import 'group_viewer_scope.dart';
import 'adjacent_group_preparation.dart';
import 'group_reading_controls.dart';
import '../providers/group_reading_provider.dart';
import '../../../../notes/note/widgets.dart';
import '../../../../settings/providers.dart';
import '../../../details_parts/types.dart';
import '../../../details_pageview/widgets.dart';
import '../../../details_parts/widgets.dart';
import '../../../post/types.dart';
import '../../../pools/src/types/pool_details_order.dart';
import '../../../sources/types.dart';
import '../providers/providers.dart';
import '../providers/viewer_source_access_provider.dart';
import '../routes/post_details_live_source.dart';
import '../types/inherited_post.dart';
import '../types/post_details.dart';
import '../types/viewer_entry.dart';
import '../types/media_group_checkpoint.dart';
import '../providers/media_group_provider.dart';
import 'media_group_page.dart';
import 'media_group_actions.dart';
import 'native_metadata_selection.dart';
import 'viewer_entry_content.dart';
import 'post_details_page_view_scope.dart';
import 'post_details_actions.dart';
import 'post_details_controller.dart';
import 'post_details_image_preloader.dart';
import 'post_details_item.dart';
import 'post_details_notes.dart';
import 'post_details_page_scaffold.dart';
import 'post_details_scope.dart';
import 'post_page_presentation_scope.dart';

sealed class PostRecoveryResult {
  const PostRecoveryResult();
}

final class PostRecoverySuccess extends PostRecoveryResult {
  const PostRecoverySuccess(this.post);

  final Post post;
}

final class PostRecoveryFailure extends PostRecoveryResult {
  const PostRecoveryFailure(this.reason);

  final PostPresentationFallbackReason reason;
}

typedef PostRecoveryCallback = Future<PostRecoveryResult> Function();
typedef PostRecoveryBuilder = PostRecoveryCallback? Function(
  Post post,
  BooruConfig config,
);

class MixedPostDetailsPage extends ConsumerStatefulWidget {
  const MixedPostDetailsPage({
    required this.posts,
    required this.initialIndex,
    required this.initialThumbnailUrl,
    required this.scrollController,
    required this.disclaimer,
    this.fallbackUiBuilderDecorator,
    this.postRecoveryBuilder,
    this.onEntryDisplayed,
    this.onPageChanged,
    this.mediaWrapper,
    this.fallbackConfig,
    this.liveSource,
    this.entries,
    this.entrySource,
    super.key,
  }) : assert(
         (entries?.length ?? posts.length) > 0,
         'Mixed viewer requires entries',
       ),
       assert(
         initialIndex >= 0 && initialIndex < (entries?.length ?? posts.length),
         'Initial index must reference a displayed viewer entry',
       );

  final List<Post> posts;
  final List<ViewerEntry>? entries;
  final ViewerEntryLiveSource? entrySource;
  final int initialIndex;
  final String? initialThumbnailUrl;
  final AutoScrollController? scrollController;
  final String? disclaimer;
  final PostDetailsUIBuilder Function(PostDetailsUIBuilder, Post)?
  fallbackUiBuilderDecorator;
  final PostRecoveryBuilder? postRecoveryBuilder;
  final ValueChanged<ViewerEntry>? onEntryDisplayed;
  final ValueChanged<int>? onPageChanged;
  final Widget Function(BuildContext, int, Widget)? mediaWrapper;
  final BooruConfig? fallbackConfig;
  final PostDetailsLiveSource? liveSource;

  @override
  ConsumerState<MixedPostDetailsPage> createState() =>
      _MixedPostDetailsPageState();
}

class _MixedPostDetailsPageState extends ConsumerState<MixedPostDetailsPage> {
  static const _emptyPageBudget = 3;
  static const _emptyPageCooldown = Duration(milliseconds: 150);

  final _viewerIdentity = Rule34VideoViewerCache();
  late final ViewerEntrySequence? _sequence = widget.entries == null
      ? null
      : ViewerEntrySequence(widget.entries!);
  late final List<Post> _posts = _sequence?.posts ?? widget.posts.toList();
  int get _pageCount => _sequence?.entries.length ?? _posts.length;
  late final Set<String> _knownPosts = {
    for (final post in _posts) postViewerIdentity(post),
  };
  late int _currentIndex = widget.initialIndex;
  var _searchingForVisiblePost = false;
  var _needsManualLoadMore = false;

  @override
  void initState() {
    super.initState();
    widget.liveSource?.changes.addListener(_onLiveSourceChanged);
    widget.entrySource?.changes.addListener(_onEntrySourceChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadNearEnd(widget.initialIndex);
    });
  }

  @override
  void dispose() {
    _viewerIdentity.close();
    widget.liveSource?.changes.removeListener(_onLiveSourceChanged);
    widget.entrySource?.changes.removeListener(_onEntrySourceChanged);
    super.dispose();
  }

  void _onEntrySourceChanged() {
    if (!mounted) return;
    setState(() {
      final before = _pageCount;
      _sequence?.append(widget.entrySource!.entries());
      if (_pageCount > before) _needsManualLoadMore = false;
    });
  }

  PostDetailsLiveSource? get _source =>
      widget.entrySource?.pagination ?? widget.liveSource;

  void _onLiveSourceChanged() {
    final source = _source;
    if (source == null) return;
    final added = [
      for (final post in source.posts())
        if (_knownPosts.add(postViewerIdentity(post))) post,
    ];
    setState(() {
      _posts.addAll(added);
      if (added.isNotEmpty) _needsManualLoadMore = false;
    });
  }

  void _loadNearEnd(int index) {
    final pageChanged = index != _currentIndex;
    _currentIndex = index;
    if (pageChanged) widget.onPageChanged?.call(index);
    if (_needsManualLoadMore && !pageChanged) return;
    if (_needsManualLoadMore) {
      setState(() => _needsManualLoadMore = false);
    }
    _startNearEndLoad();
  }

  void _startNearEndLoad({bool allowFailed = false}) {
    final source = _source;
    if (source == null ||
        !source.hasMore() ||
        (_searchingForVisiblePost || (source.failed() && !allowFailed)) ||
        _currentIndex < _pageCount - 2) {
      return;
    }
    setState(() => _searchingForVisiblePost = true);
    unawaited(_fetchUntilVisible(source));
  }

  Future<void> _fetchUntilVisible(PostDetailsLiveSource source) async {
    final initialCount = _pageCount;
    var attempts = 0;
    var interrupted = false;
    try {
      while (_isActiveRoute &&
          attempts < _emptyPageBudget &&
          source.hasMore() &&
          _currentIndex >= _pageCount - 2) {
        attempts++;
        try {
          await source.fetchMore();
        } catch (_) {
          interrupted = true;
          break;
        }
        if (!_isActiveRoute ||
            _pageCount > initialCount ||
            source.failed() ||
            !source.hasMore() ||
            _currentIndex < _pageCount - 2) {
          break;
        }
        if (attempts < _emptyPageBudget) {
          await Future<void>.delayed(_emptyPageCooldown);
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _searchingForVisiblePost = false;
          _needsManualLoadMore =
              (attempts == _emptyPageBudget ||
                  interrupted ||
                  !_isActiveRoute) &&
              _pageCount == initialCount &&
              source.hasMore() &&
              !source.failed() &&
              _currentIndex >= _pageCount - 2;
        });
      }
    }
  }

  void _retryLoading() {
    _startNearEndLoad(allowFailed: true);
  }

  void _continueLoading() {
    if (!_needsManualLoadMore) return;
    setState(() => _needsManualLoadMore = false);
    _startNearEndLoad();
  }

  bool get _isActiveRoute =>
      mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  Widget build(BuildContext context) {
    ref.listen(booruConfigProvider, (before, after) {
      final profiles = {for (final profile in after) profile.id: profile};
      for (final old in before ?? const <BooruConfig>[]) {
        if (old.auth.booruType != BooruType.rule34video) continue;
        final current = profiles[old.id];
        if (current?.auth != old.auth ||
            current?.search.filter != old.search.filter) {
          _viewerIdentity.forgetProfile(old.id);
        }
      }
    });
    return PerformanceScreenScope(
      screen: PerfScreen.postViewer,
      priority: 2,
      child: ProviderScope(
        overrides: [
          rule34VideoViewerScopeProvider.overrideWithValue(_viewerIdentity),
        ],
        child: PostDetailsScope<Post>(
          initialIndex: widget.initialIndex,
          initialThumbnailUrl: widget.initialThumbnailUrl,
          posts: _posts,
          sequence: _sequence,
          dislclaimer: widget.disclaimer,
          scrollController: widget.scrollController,
          child: _MixedPostDetailsView(
            sequence: _sequence,
            onEntryDisplayed: widget.onEntryDisplayed,
            fallbackUiBuilderDecorator: widget.fallbackUiBuilderDecorator,
            postRecoveryBuilder: widget.postRecoveryBuilder,
            fallbackConfig: widget.fallbackConfig,
            nextLoading:
                _searchingForVisiblePost || (_source?.loading() ?? false),
            nextFailed:
                (_source?.hasMore() ?? false) && (_source?.failed() ?? false),
            nextCanLoad: _needsManualLoadMore && (_source?.hasMore() ?? false),
            onRetryNext: _retryLoading,
            onLoadMoreNext: _continueLoading,
            onPageChanged: _loadNearEnd,
            mediaWrapper: widget.mediaWrapper,
          ),
        ),
      ),
    );
  }
}

class _MixedPostDetailsView extends ConsumerStatefulWidget {
  const _MixedPostDetailsView({
    required this.fallbackUiBuilderDecorator,
    required this.postRecoveryBuilder,
    required this.fallbackConfig,
    required this.nextLoading,
    required this.nextFailed,
    required this.nextCanLoad,
    required this.onRetryNext,
    required this.onLoadMoreNext,
    required this.onPageChanged,
    this.sequence,
    this.onEntryDisplayed,
    this.mediaWrapper,
  });

  final PostDetailsUIBuilder Function(PostDetailsUIBuilder, Post)?
  fallbackUiBuilderDecorator;
  final PostRecoveryBuilder? postRecoveryBuilder;
  final BooruConfig? fallbackConfig;
  final bool nextLoading;
  final bool nextFailed;
  final bool nextCanLoad;
  final VoidCallback onRetryNext;
  final VoidCallback onLoadMoreNext;
  final ValueChanged<int> onPageChanged;
  final ViewerEntrySequence? sequence;
  final ValueChanged<ViewerEntry>? onEntryDisplayed;
  final Widget Function(BuildContext, int, Widget)? mediaWrapper;

  @override
  ConsumerState<_MixedPostDetailsView> createState() =>
      _MixedPostDetailsViewState();
}

class _MixedPostDetailsViewState extends ConsumerState<_MixedPostDetailsView> {
  // Presentation wrappers change when the selected outer Post/Work changes.
  // Keep the pager and its decoded neighboring media mounted across this swap.
  final _viewerScaffoldKey = GlobalKey();
  final _transformController = TransformationController();
  PostDetailsPageViewController? _mediaPager;
  GroupViewerEntry? _observedGroup;
  GroupLayout? _carriedGroupLayout;
  ProviderSubscription<MediaGroupState>? _activeGroupSubscription;
  ProviderSubscription<GroupReadingState>? _activeReadingSubscription;
  GroupReadingController? _activeReader;

  void _observeActiveGroup() {
    final entry = widget.sequence?.entries[_mediaPager!.page];
    final group = entry is GroupViewerEntry && supportsGroupReading(entry)
        ? entry
        : null;
    if (_observedGroup == group) return;
    _activeReader?.cancelOrder();
    _activeGroupSubscription?.close();
    _activeReadingSubscription?.close();
    _activeReadingSubscription = null;
    _observedGroup = group;
    _activeReader = group == null
        ? null
        : ref.read(groupReadingProvider(group).notifier);
    if (_carriedGroupLayout case final layout?) {
      _activeReader?.followSwipe(layout);
    }
    if (group != null) {
      final checkpoint = ref.read(groupReadingProvider(group)).checkpoint;
      checkpoint.canAdoptOrder = () {
        final pager = _mediaPager!;
        bool scrolling(PageController? controller) =>
            controller != null &&
            controller.hasClients &&
            controller.position.isScrollingNotifier.value;
        return mounted &&
            _observedGroup == group &&
            !scrolling(pager.pageController) &&
            !scrolling(checkpoint.pages) &&
            !pager.animating.value &&
            !pager.freestyleMoving.value;
      };
    }
    if (group != null && group.contentReference.sourceKey.startsWith('pool:')) {
      final bucket = PageStorage.maybeOf(context);
      final identifier = (group.occurrenceId, 'order');
      final saved = bucket?.readState(context, identifier: identifier);
      if (saved is PoolDetailsOrder) {
        ref
            .read(groupReadingProvider(group).notifier)
            .restorePoolOrder(saved.name);
      }
      _activeReadingSubscription = ref.listenManual(
        groupReadingProvider(group),
        (_, next) {
          if (!next.initializing) {
            bucket?.writeState(
              context,
              PoolDetailsOrder.values.byName(next.orderKey ?? 'order'),
              identifier: identifier,
            );
          }
        },
      );
    }
    // The page event precedes the next widget build. Retain the active source
    // immediately so replacing its presentation cannot cancel its first read.
    _activeGroupSubscription = group == null
        ? null
        : ref.listenManual(mediaGroupProvider(group), (_, _) {});
  }

  // Skipping hidden outer Posts can put the immediately preceding family
  // outside the two-page window. Keep only its reader, never its media.

  int? _previousPage;
  var _direction = 1;

  ContentAccessContext? _personalDenial(PostViewerEntry entry) {
    final binding = entry.source;
    if (binding == null) return null;
    final access = ref.read(viewerSourceAccessProvider(binding));
    if (access == null ||
        !(binding.occurrenceCurrent?.call(access.key) ?? true)) {
      return null;
    }
    final rules = ViewerRules.read(ref.read, access.key, [entry.post]);
    return rules != null && rules.canReveal ? access : null;
  }

  bool _postVisible(int index) {
    final entry = widget.sequence?.entries.elementAtOrNull(index);
    return entry is! PostViewerEntry ||
        entry.source?.requiresPostVisibility != true ||
        (ref.read(savedViewerPostVisibleProvider(entry)) ?? false);
  }

  // Keep the append-only route indices stable. Skip a withdrawn occurrence
  // without mounting its Post, publishing a view or trying remote recovery.
  void _skipHidden(PostViewerEntry entry) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !NavigationActivity.of(context)) return;
      final pager = _mediaPager!;
      final entries = widget.sequence!.entries;
      final index = pager.page;
      if (entries[index] != entry ||
          _personalDenial(entry) != null ||
          (ref.read(savedViewerPostVisibleProvider(entry)) ?? true)) {
        return;
      }
      for (final step in [_direction, -_direction]) {
        for (
          var next = index + step;
          next >= 0 && next < entries.length;
          next += step
        ) {
          if (!_postVisible(next)) continue;
          pager.resetSheet();
          pager.jumpToPage(next);
          return;
        }
      }
      if (ModalRoute.isCurrentOf(context) ?? false) {
        Navigator.of(context).maybePop();
      }
    });
  }

  void _mediaPageChanged() {
    final page = _mediaPager!.page;
    if (_previousPage != null && page != _previousPage) {
      _direction = page > _previousPage! ? 1 : -1;
    }
    _previousPage = page;
    for (final entry in _recoveryOwners.entries) {
      if (entry.key != _mediaPager?.page) entry.value.cancel('Viewer moved');
    }
    if (mounted) {
      if (_observedGroup case final group? when _canShowTimeline(group)) {
        final reading = ref.read(groupReadingProvider(group));

        _carriedGroupLayout = reading.layout;
      }
      _observeActiveGroup();
      _scheduleMediaCleanup();
      setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pager = PostDetailsPageViewScope.of(context);
    if (_mediaPager != pager) {
      _mediaPager?.currentPage.removeListener(_mediaPageChanged);
      _mediaPager = pager;
      _previousPage = pager.page;
      pager.currentPage.addListener(_mediaPageChanged);
      _observeActiveGroup();
    }
  }

  final _mediaCheckpoints = <Object, MediaGroupCheckpoint>{};
  final _mediaControllers = <Object, PostDetailsController<Post>>{};
  // Old/new media subtrees can overlap while the shared presentation rebuilds.
  // Only the last mounted Page may release an unselected controller.
  final _mediaControllerUsers = <PostDetailsController<Post>, int>{};
  final _selectedMediaControllers = <int, PostDetailsController<Post>>{};
  final _pendingMediaPosts = <PostDetailsController<Post>, (int, Post)>{};
  var _disposing = false;
  var _mediaCleanupScheduled = false;

  void _scheduleMediaCleanup() {
    if (_mediaCleanupScheduled || _disposing) return;
    _mediaCleanupScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _mediaCleanupScheduled = false;
      if (!mounted || _disposing) return;
      final replacements = Map.of(_pendingMediaPosts);
      _pendingMediaPosts.clear();
      for (final replacement in replacements.entries) {
        final (index, post) = replacement.value;
        replacement.key.replacePost(index, post);
      }
      final pager = _mediaPager!;
      final retained = pager.retainedStatePages
          .map((index) => widget.sequence?.entries[index].occurrenceId)
          .toSet();
      _mediaCheckpoints.removeWhere((key, _) => !retained.contains(key));
      _selectedMediaControllers.removeWhere(
        (index, _) => !pager.retainsStateFor(index),
      );
      final selected = _selectedMediaControllers.values.toSet();
      _mediaControllers.removeWhere((_, controller) {
        if (_mediaControllerUsers.containsKey(controller) ||
            selected.contains(controller)) {
          return false;
        }
        controller.dispose();
        return true;
      });
    });
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('mediaCheckpoints', _mediaCheckpoints.length))
      ..add(
        IntProperty(
          'selectedMediaControllers',
          _selectedMediaControllers.length,
        ),
      )
      ..add(IntProperty('mediaControllers', _mediaControllers.length))
      ..add(
        IntProperty('mountedMediaControllers', _mediaControllerUsers.length),
      );
  }

  Post? _mediaPostAt(int index, {bool includePrepared = false}) {
    if (!_hasMediaPager(index)) return null;
    final entry = widget.sequence!.entries[index] as GroupViewerEntry;
    if (!includePrepared &&
        index != _mediaPager?.page &&
        !(_mediaCheckpoints[entry.occurrenceId]?.visited ?? false)) {
      return null;
    }
    final state = ref.read(mediaGroupProvider(entry));
    final members = state.members?.members;
    final selected = members == null
        ? null
        : _checkpoint(entry).indexIn(members);
    final post = selected == null ? null : state.postAt(selected);
    // Keep the checkpoint for reactivation without building details or
    // starting recovery for a blocked Related member.
    if (post != null &&
        ref
                .read(
                  sessionPostVisibilityProvider((
                    access: state.access!.key,
                    post: post,
                  )),
                )
                .asData
                ?.value !=
            true) {
      return null;
    }
    return post;
  }

  PostDetailsData<Post> _mediaDetails(
    int index,
    Post post, {
    bool selected = true,
  }) {
    final entry = widget.sequence!.entries[index] as GroupViewerEntry;
    final access = ref.read(mediaGroupProvider(entry)).access!;
    final key = (entry.occurrenceId, access.key, postViewerIdentity(post));
    final controller = _mediaControllers.putIfAbsent(
      key,
      () => PostDetailsController<Post>(
        posts: [post],
        initialPage: index,
        postIndexForPage: (page) => page == index ? 0 : null,
        scrollController: null,
        initialThumbnailUrl: null,
        dislclaimer: null,
        reduceAnimations: ref.read(settingsProvider).reduceAnimations,
        doubleTapSeekDuration: ref
            .read(imageViewerSettingsProvider)
            .doubleTapSeekDuration,
      ),
    );
    // Group hydration can replace URLs/metadata without changing Page identity.
    // Coalesce controller publication after build, preserving its reading state.
    if (!identical(controller.posts.single, post)) {
      _pendingMediaPosts[controller] = (index, post);
    } else {
      _pendingMediaPosts.remove(controller);
    }
    if (selected) _selectedMediaControllers[index] = controller;
    _scheduleMediaCleanup();
    return PostDetailsData(posts: controller.posts, controller: controller);
  }

  void _retainMediaController(PostDetailsController<Post> controller) {
    _mediaControllerUsers.update(
      controller,
      (users) => users + 1,
      ifAbsent: () => 1,
    );
  }

  void _releaseMediaController(
    PostDetailsController<Post> controller,
  ) {
    final users = _mediaControllerUsers[controller];
    if (users == null) return;
    if (users > 1) {
      _mediaControllerUsers[controller] = users - 1;
      return;
    }
    _mediaControllerUsers.remove(controller);
    // Toolbar and overlapping media consumers detach during the same frame.
    // Remove retention independently, then dispose only after the final detach.
    _scheduleMediaCleanup();
  }

  bool _hasMediaPager(int index) {
    final entry = widget.sequence?.entries[index];
    if (entry is! GroupViewerEntry) return false;
    // PageView can build a jump destination before its current-page event.
    // Do not start an unobserved source read outside the retained window.
    if (_mediaPager?.retainsStateFor(index) == false) return false;
    final presentation = ref
        .read(booruGroupCapabilityProvider(entry.contentReference.engine))
        ?.presentation;
    return presentation != null &&
        presentation.supports(entry.summary) &&
        _layoutFor(entry, index) == GroupLayout.mediaPager;
  }

  bool _canShowTimeline(GroupViewerEntry entry, {bool active = true}) {
    final engine = entry.contentReference.engine;
    if (engine != BooruType.pixiv && engine != BooruType.nhentai) return true;
    final provider = mediaGroupProvider(entry);
    final listedCount = active ? null : entry.summary.memberCount;
    // The active Work owns its metadata read. Neighbors can reuse an existing
    // result or use their listing without starting an offscreen request.
    if (!active && !ref.exists(provider)) return (listedCount ?? 0) > 1;
    final media = ref.read(provider);
    if (engine == BooruType.nhentai && active) {
      return !media.failed && (media.members?.members.length ?? 0) > 1;
    }
    final count =
        media.details?.summary.memberCount ??
        media.members?.sourceTotal ??
        media.members?.members.length ??
        listedCount ??
        0;
    return !media.failed && count > 1;
  }

  final _preparedLayouts = <GroupViewerEntry, GroupLayout>{};

  GroupLayout _layoutFor(GroupViewerEntry entry, int index) =>
      index == _mediaPager?.page
      ? _resolveLayout(entry, active: true)
      : _preparedLayouts[entry] ?? _resolveLayout(entry, active: false);

  GroupLayout _resolveLayout(
    GroupViewerEntry entry, {
    required bool active,
    ContentGroupSummary? preparedSummary,
  }) {
    GroupLayout? layout;
    if (!active && supportsGroupReading(entry)) {
      final group = _observedGroup;
      layout = group != null && _canShowTimeline(group)
          ? ref.read(groupReadingProvider(group)).layout
          : _carriedGroupLayout;
    }
    layout ??= active
        ? ref.read(groupReadingProvider(entry)).layout
        : ref
                  .read(
                    booruGroupCapabilityProvider(entry.contentReference.engine),
                  )
                  ?.presentation
                  .layoutFor(preparedSummary ?? entry.summary) ??
              GroupLayout.memberGrid;
    if (layout == GroupLayout.memberGrid &&
        !_canShowTimeline(entry, active: active)) {
      return GroupLayout.mediaPager;
    }
    return layout;
  }

  Map<Object, PreparedViewerKey> _prepareGroupWindow(
    BuildContext context,
    PostDetailsPageViewController pager,
  ) {
    _preparedLayouts.clear();
    final slots = <Object, PreparedViewerKey>{};
    final entries = widget.sequence?.entries;
    if (entries == null ||
        !NavigationActivity.of(context) ||
        !ref.watch(automaticMediaLoadingEnabledProvider)) {
      return slots;
    }

    for (final index in [pager.page - 1, pager.page, pager.page + 1]) {
      if (index < 0 || index >= entries.length) continue;
      final entry = entries[index];
      if (entry is! GroupViewerEntry || entry.source == null) continue;
      final reference = entry.contentReference;
      final access = ref.watch(viewerSourceAccessProvider(entry.source!));
      final capability = ref.watch(
        booruGroupCapabilityProvider(reference.engine),
      );
      if (access == null ||
          !access.accepts(reference) ||
          capability?.presentation.supports(entry.summary) != true) {
        continue;
      }

      final active = index == pager.page;
      final metadata = GroupMetadataKey(
        reference: reference,
        access: access.key,
      );
      final order = preparedGroupOrder(context, ref, entry);
      final key = (
        access: access.key,
        page: (
          reference: reference,
          order: order,
          limit: ref
              .watch(listingSettingsForAccessProvider(access.key))
              .postsPerPage,
          revision: ref.watch(groupRefreshRevisionProvider(metadata)),
        ),
        foreground: active,
      );
      final work = reference.engine == BooruType.pixiv;
      if (work) ref.watch(mediaGroupProvider(entry));
      // Pool metadata can correct a stale category on the listing. Stage it
      // through the same low-priority read used by the passive gallery.
      final summary = !active && reference.sourceKey.startsWith('pool:')
          ? ref.watch(preparedViewerDetailsProvider(key)).asData?.value.summary
          : null;
      final layout = _resolveLayout(
        entry,
        active: active,
        preparedSummary: summary,
      );
      if (!active) _preparedLayouts[entry] = layout;
      if (layout != GroupLayout.memberGrid) continue;

      slots[entry.occurrenceId] = key;
      if (!work && order != null) ref.watch(preparedViewerGroupProvider(key));
    }
    return slots;
  }

  MediaGroupCheckpoint _checkpoint(GroupViewerEntry entry) =>
      _mediaCheckpoints.putIfAbsent(
        entry.occurrenceId,
        () => ref.read(groupReadingProvider(entry)).checkpoint,
      );

  void _openGroupMember(GroupViewerEntry entry, String memberKey) {
    final binding = entry.source;
    final access = binding == null
        ? null
        : ref.read(viewerSourceAccessProvider(binding));
    if (access == null || !access.accepts(entry.contentReference)) return;
    final profile = access.config?.viewerConfigs;
    final viewer = profile != null && profile.enable
        ? profile.settings
        : ref.read(settingsProvider).viewer;
    final pager = _mediaPager!;
    unawaited(pager.resetSheet());
    pager.synchronizeZoom(false);
    if (viewer.postDetailsOverlayInitialState.isHide) {
      pager.hideAllUI(immediately: true);
    } else {
      pager.showAllUI(immediately: true);
    }
    ref
        .read(groupReadingProvider(entry).notifier)
        .show(
          GroupLayout.mediaPager,
          memberKey: memberKey,
          drillIn: true,
        );
  }

  Widget _groupSummaryPreview(BuildContext context, int index) =>
      !_hasMediaPager(index)
      ? const SizedBox.shrink()
      : ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: CustomScrollView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            slivers: [
              const MediaGroupSummaryActions(),
              SliverToBoxAdapter(
                child: SizedBox(height: MediaQuery.paddingOf(context).bottom),
              ),
            ],
          ),
        );

  List<Widget> get _groupHeaderActions {
    final entry = widget.sequence?.entries[_mediaPager!.page];
    if (entry is! GroupViewerEntry ||
        !supportsGroupReading(entry) ||
        !_hasMediaPager(_mediaPager!.page)) {
      return const [];
    }
    final summary =
        ref.read(mediaGroupProvider(entry)).details?.summary ?? entry.summary;
    final sortable =
        summary.reference.sourceKey.startsWith('related:') ||
        summary.reference.sourceKey.startsWith('pool:');
    return [
      Consumer(
        builder: (_, ref, _) {
          final state = ref.watch(mediaGroupProvider(entry));
          final access = state.access;
          if (access == null ||
              state.failed ||
              state.members == null ||
              state.filteredEmpty) {
            return const SizedBox.shrink();
          }
          return ViewerBlacklist(access: access.key, posts: state.rulePosts);
        },
      ),
      if (sortable) GroupOrderSelector(entry: entry, compact: true),
      if (_canShowTimeline(entry)) GroupViewToggle(entry: entry, overlay: true),
    ];
  }

  MediaPageNavigation? _mediaNavigation(int index) {
    if (!_hasMediaPager(index)) return null;
    final entry = widget.sequence!.entries[index] as GroupViewerEntry;
    final checkpoint = _checkpoint(entry);
    if (index != _mediaPager?.page &&
        !(_mediaCheckpoints[entry.occurrenceId]?.visited ?? false)) {
      return const MediaPageNavigation();
    }
    final state = ref.read(mediaGroupProvider(entry));
    final members = state.members?.members;
    final selected = members == null ? null : checkpoint.indexIn(members);
    if (selected == null &&
        !state.failed &&
        state.members?.nextPageError == null &&
        (members == null || state.members?.next != null)) {
      // Loading/restoring a Page does not prove either Work boundary.
      return const MediaPageNavigation();
    }
    final pager = PostDetailsPageViewScope.of(context);
    final previousEntry = index > 0
        ? () => unawaited(pager.previousPage())
        : null;
    final nextEntry = index + 1 < widget.sequence!.entries.length
        ? () => unawaited(pager.nextPage())
        : null;
    final atStart = selected == null || selected == 0;
    final atEnd =
        selected == null ||
        (selected + 1 == members!.length &&
            state.members!.next == null &&
            state.members!.nextPageError == null);
    return MediaPageNavigation(
      pageController: () => checkpoint.pages,
      memberKey: selected == null ? null : members![selected].memberKey,
      atStart: atStart,
      atEnd: atEnd,
      previousId: atStart
          ? index > 0
                ? ('entry', index - 1)
                : null
          : (entry.occurrenceId, members![selected - 1].memberKey),
      nextId: atEnd
          ? nextEntry == null
                ? null
                : ('entry', index + 1)
          : selected + 1 < members.length
          ? (entry.occurrenceId, members[selected + 1].memberKey)
          : null,
      onPrevious: atStart
          ? previousEntry
          : () => checkpoint.navigate?.call(selected - 1),
      onNext: atEnd
          ? nextEntry
          : selected + 1 < members.length
          ? () => checkpoint.navigate?.call(selected + 1)
          : null,
    );
  }

  final _isInitPage = ValueNotifier(true);
  late final _relatedGalleries = NhentaiRelatedGalleryCache(ref);
  final _fallbackReasons = <int, PostPresentationFallbackReason>{};
  final _recovering = <int>{};
  final _recoveryOwners = <int, CancelToken>{};
  final _automaticRecoveryAttempted = <int>{};

  @override
  void dispose() {
    _activeReader?.cancelOrder();
    _activeGroupSubscription?.close();
    _activeReadingSubscription?.close();
    _disposing = true;
    for (final owner in _recoveryOwners.values) {
      owner.cancel('Viewer closed');
    }
    _mediaPager?.currentPage.removeListener(_mediaPageChanged);
    for (final controller in _mediaControllers.values) {
      controller.dispose();
    }
    _transformController.dispose();
    _isInitPage.dispose();
    _relatedGalleries.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final details = PostDetails.maybeOf<Post>(context);
    final pager = PostDetailsPageViewScope.of(context);
    final preparedSlots = _prepareGroupWindow(context, pager);
    for (final index in pager.retainedStatePages) {
      final retained = widget.sequence?.entries[index];
      if (retained is PostViewerEntry &&
          (retained.source?.requiresPostVisibility ?? false)) {
        final visible = ref.watch(savedViewerPostVisibleProvider(retained));
        if (visible != true) {
          _recoveryOwners[index]?.cancel('Visibility changed');
        }
        if (visible == false && index == pager.page) _skipHidden(retained);
      }
      if (retained is GroupViewerEntry &&
          (index == pager.page ||
              _mediaCheckpoints.containsKey(retained.occurrenceId))) {
        final reading = ref.watch(groupReadingProvider(retained));
        _mediaCheckpoints[retained.occurrenceId] = reading.checkpoint;
      }
    }
    // The active occurrence keeps its source observers alive while metadata
    // and media compose into separate regions of the shared viewer.
    final entry = widget.sequence?.entries[pager.page];
    if (entry is GroupViewerEntry &&
        (supportsGroupReading(entry) || _hasMediaPager(pager.page))) {
      ref.watch(mediaGroupProvider(entry));
    }
    final drillIn =
        entry is GroupViewerEntry &&
        ref.watch(groupReadingProvider(entry)).returnToTimeline &&
        _canShowTimeline(entry);
    return PopScope(
      canPop: !drillIn,
      onPopInvokedWithResult: (didPop, _) {
        _activeReader?.cancelOrder();
        if (!didPop && drillIn) {
          pager.resetSheet();
          pager.synchronizeZoom(false);
          ref
              .read(groupReadingProvider(entry).notifier)
              .show(GroupLayout.memberGrid);
        }
      },
      child: NativeMetadataSelectionScope(
        child: PreparedGroupWindow(
          slots: preparedSlots,
          child: MixedPostDetailsImagePreloader(
            posts: details?.posts ?? const [],
            sequence: widget.sequence,
            isMediaGroupAt: _hasMediaPager,
            fallbackConfig: widget.fallbackConfig,
            child: ListenableBuilder(
              listenable: Listenable.merge([
                pager.currentPage,
                if (details != null) details.controller.currentPost,
              ]),
              builder: (context, _) {
                final sequence = widget.sequence;
                final post = sequence == null
                    ? details!.controller.currentPost.value
                    : _postVisible(pager.page)
                    ? sequence.postAt(pager.page) ?? _mediaPostAt(pager.page)
                    : null;
                if (post == null) {
                  _selectedMediaControllers.remove(pager.page);
                  _scheduleMediaCleanup();
                }
                final activeDetails = _hasMediaPager(pager.page) && post != null
                    ? _mediaDetails(pager.page, post)
                    : details;
                return PostPagePresentationScope(
                  post: post,
                  sourceBinding: widget.sequence?.entries[pager.page].source,
                  fallbackConfig: widget.fallbackConfig,
                  groupBuilder: (context) => CurrentPostDetailsNotes(
                    post: null,
                    viewerConfig: BooruConfig.empty.viewer,
                    authConfig: BooruConfig.empty.auth,
                    enabled: false,
                    child: Stack(
                      children: [_buildGroupViewer(context, details)],
                    ),
                  ),
                  builder: (context, ref, presentation) {
                    final viewer = _buildViewer(
                      context,
                      ref,
                      activeDetails!,
                      presentation,
                      regularDetails: details,
                    );
                    return Rule34VideoViewerAccount(
                      profile: presentation.effectiveConfig,
                      post: presentation.context.post,
                      child: viewer,
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _entryItem(
    BuildContext context,
    int index,
  ) {
    final entry = widget.sequence?.entries[index];
    if (entry is GroupViewerEntry && _hasMediaPager(index)) {
      return KeyedSubtree(
        key: PageStorageKey(entry.occurrenceId),
        child: MediaGroupPage(
          // Preserve the entire decoded Work media subtree if the selected
          // presentation reparents its page wrapper in the same frame.
          key: GlobalObjectKey(_checkpoint(entry)),
          entry: entry,
          onDisplayed: widget.onEntryDisplayed == null
              ? null
              : () => widget.onEntryDisplayed!(entry),
          index: index,
          routeActive: NavigationActivity.of(this.context),
          checkpoint: _checkpoint(entry),
          onSelected: () => setState(() {}),
          controllerForPost: (post) =>
              _mediaDetails(index, post, selected: false).controller,
          onControllerAttached: _retainMediaController,
          onControllerReleased: (controller) =>
              _releaseMediaController(controller),
        ),
      );
    }
    if (entry != null && entry is! PostViewerEntry) {
      return ViewerEntryContent(
        key: PageStorageKey(entry.occurrenceId),
        entry: entry,
        index: index,
        onDisplayed: widget.onEntryDisplayed == null
            ? null
            : () => widget.onEntryDisplayed!(entry),
        onOpenMember: entry is GroupViewerEntry && supportsGroupReading(entry)
            ? (key) => _openGroupMember(entry, key)
            : null,
      );
    }
    throw StateError('Expected a group viewer entry');
  }

  Widget _buildGroupViewer(
    BuildContext context,
    PostDetailsData<Post>? details,
  ) => PostDetailsPageScaffold<Post>(
    key: _viewerScaffoldKey,
    sequence: widget.sequence,
    hasMediaPager: _hasMediaPager,
    mediaNavigationBuilder: _mediaNavigation,
    pagePostBuilder: _mediaPostAt,
    postVisible: _postVisible,
    groupHeaderActions: _groupHeaderActions,
    pageSummaryPreviewBuilder: _groupSummaryPreview,
    pageWrapperBuilder: (context, index, child) =>
        _wrapPage(context, index, child, details),
    controller: details?.controller,
    posts: details?.posts ?? const [],
    transformController: _transformController,
    isInitPage: _isInitPage,
    gestureConfig: null,
    layoutConfig: null,
    postGestureHandlerBuilder: null,
    uiBuilder: _groupSummaryUiBuilder,
    preferredParts: _groupSummaryDetailsParts,
    actions: const [],
    nextLoading: widget.nextLoading,
    nextFailed: widget.nextFailed,
    nextCanLoad: widget.nextCanLoad,
    onRetryNext: widget.onRetryNext,
    onLoadMoreNext: widget.onLoadMoreNext,
    onPageChanged: widget.onPageChanged,
    itemBuilder: (context, index) {
      final post = widget.sequence!.postAt(index);
      if (post == null) return _entryItem(context, index);
      return _buildPostItem(context, index, details!);
    },
  );

  Widget _wrapPage(
    BuildContext context,
    int index,
    Widget child,
    PostDetailsData<Post>? details,
  ) {
    final entry = widget.sequence?.entries[index];
    final groupEntry = entry is GroupViewerEntry ? entry : null;
    final mediaGroup = groupEntry != null && _hasMediaPager(index);
    final gallery = groupEntry?.contentReference.engine == BooruType.nhentai;

    Widget buildPage({
      bool includePrepared = false,
      ContentAccessContext? galleryAccess,
      Set<DetailsPart>? galleryParts,
    }) {
      final post = widget.sequence == null
          ? details?.posts.elementAtOrNull(index)
          : widget.sequence!.postAt(index) ??
                _mediaPostAt(index, includePrepared: includePrepared);
      if (post == null && !mediaGroup) return child;

      Widget wrap(BuildContext context, PostPagePresentation? presentation) {
        final ui = gallery
            ? nhentaiGalleryDetailsUi
            : presentation == null
            ? mediaGroup
                  ? _groupSummaryUiBuilder
                  : null
            : _detailsUi(presentation);
        Widget result = PostDetailsPageConfiguration(
          uiBuilder: ui,
          layout: presentation?.effectiveConfig.layout,
          galleryAccess: galleryAccess,
          // Default Post statistics require an InheritedPost. An unresolved
          // Work has only Group metadata, even when a neighbor already has
          // a fully resolved Post presentation.
          canCustomize: gallery
              ? galleryAccess?.key.profileId != null
              : presentation?.context.post.booruData is! LocalMediaPostData,
          preferredParts:
              galleryParts ??
              switch (presentation?.context.post.booruData) {
                LocalMediaPostData() => localMediaDetailsParts,
                _ when mediaGroup && post == null => _groupSummaryDetailsParts,
                _ => null,
              },
          child: child,
        );
        if (mediaGroup) {
          result = PostDetails(
            data: post == null
                ? null
                : _mediaDetails(
                    index,
                    post,
                    selected: index == _mediaPager?.page,
                  ),
            child: GroupViewerScope(
              entry: groupEntry,
              child: MediaGroupActions(entry: groupEntry, child: result),
            ),
          );
          final selected = PostDetailsPageViewScope.of(context).page == index;
          result = NavigationActivity(
            active: selected && NavigationActivity.of(context),
            selectionChromeActive:
                selected && NavigationActivity.selectionChromeOf(context),
            child: result,
          );
        }
        return result;
      }

      return PostPagePresentationScope(
        post: post,
        sourceBinding: entry?.source,
        fallbackConfig: widget.fallbackConfig,
        groupBuilder: (context) => wrap(context, null),
        builder: (context, ref, presentation) => wrap(context, presentation),
      );
    }

    if (entry is PostViewerEntry &&
        (entry.source?.requiresPostVisibility ?? false)) {
      return Consumer(
        builder: (context, ref, _) {
          final visible = ref.watch(savedViewerPostVisibleProvider(entry));
          if (visible != true) {
            if (_personalDenial(entry) case final access?
                when visible == false) {
              return ViewerBlacklist(
                access: access.key,
                posts: [entry.post],
                selected: entry.post,
                hidden: true,
              );
            }
            return const SizedBox.expand();
          }
          final exceptions = entry.source?.displayExceptions;
          if (exceptions == null) return buildPage();
          return ProviderScope(
            overrides: [
              currentContentDisplayExceptionsProvider.overrideWithValue(
                (key, post) => identical(entry.post, post)
                    ? exceptions(key, post)
                    : const <String>{},
              ),
            ],
            child: buildPage(),
          );
        },
      );
    }
    if (groupEntry == null || (!mediaGroup && !gallery)) return buildPage();
    // The media-pager itself observes the manifest, but its surrounding
    // Details wrapper otherwise keeps the null Post from the first build.
    // Observe only pages whose media is already eligible for preparation.
    return Consumer(
      builder: (context, ref, _) {
        final pager = PostDetailsPageViewScope.of(context);
        final automaticLoading = ref.watch(
          automaticMediaLoadingEnabledProvider,
        );
        final canPrepare =
            pager.page == index ||
            _checkpoint(groupEntry).visited ||
            (automaticLoading && (pager.page - index).abs() <= 1);
        if (canPrepare && mediaGroup) ref.watch(mediaGroupProvider(groupEntry));
        if (!gallery) return buildPage(includePrepared: canPrepare);
        final binding = groupEntry.source;
        final access = binding == null
            ? null
            : ref.watch(viewerSourceAccessProvider(binding));
        final available = nhentaiGalleryDetailsUi.full.keys.toSet();
        final owner = access?.key.profileId == null
            ? null
            : ref.watch(
                booruConfigProvider.select(
                  (profiles) => profiles
                      .where(
                        (profile) =>
                            profile.id == access!.key.profileId &&
                            profile.auth == access.config?.auth,
                      )
                      .firstOrNull,
                ),
              );
        final saved = getLayoutParsedParts(
          details: owner?.layout?.galleryDetails,
          hasPremium: ref.watch(hasPremiumLayoutProvider),
        )?.where(available.contains).toSet();
        final parts = saved == null || saved.isEmpty ? available : saved;
        final page = buildPage(
          includePrepared: canPrepare,
          galleryAccess: access,
          galleryParts: parts,
        );
        if (access == null || !access.accepts(groupEntry.contentReference)) {
          return page;
        }
        return NhentaiRelatedGalleryWindow(
          access: access,
          galleryId: nhentaiIdFromReference(groupEntry.contentReference),
          cache: _relatedGalleries,
          prepare:
              automaticLoading &&
              NavigationActivity.of(context) &&
              parts.contains(DetailsPart.galleryRelated),
          child: page,
        );
      },
    );
  }

  Widget _buildPostItem(
    BuildContext context,
    int index,
    PostDetailsData<Post> details,
  ) {
    final post = widget.sequence?.postAt(index) ?? details.posts[index];
    return PostPagePresentationScope(
      post: post,
      sourceBinding: widget.sequence?.entries[index].source,
      fallbackConfig: widget.fallbackConfig,
      builder: (context, ref, presentation) {
        final config = presentation.effectiveConfig;
        final presentedPost = presentation.context.post;
        final isLocal = presentedPost.booruData is LocalMediaPostData;
        if (isLocal && details.controller.postAtPage(index) != presentedPost) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted || !mounted) return;
            final previous = details.controller.postAtPage(index);
            if (previous != null &&
                previous != presentedPost &&
                postViewerIdentity(previous) ==
                    postViewerIdentity(presentedPost)) {
              details.controller.replacePost(index, presentedPost);
            }
          });
        }
        final resolver = isLocal
            ? null
            : ref.watch(mediaUrlResolverProvider(config.auth));
        final engine = presentation.context.presentation;
        return PostDetailsItem<Post>(
          index: index,
          post: presentedPost,
          posts: details.posts,
          transformController: _transformController,
          isInitPageListenable: _isInitPage,
          authConfig: config.auth,
          viewerConfig: config.viewer,
          detailsImageBuilder: engine is TypedBooruPostPresentation
              ? engine.detailsImageBuilder
              : null,
          presentationConfig: presentation.config,
          gestureConfig: config.postGestures,
          imageCacheManager: null,
          onDisplayed: widget.onEntryDisplayed == null
              ? null
              : () {
                  final entry = widget.sequence?.entries[index];
                  if (mounted && entry != null && _postVisible(index)) {
                    widget.onEntryDisplayed!(entry);
                  }
                },
          detailsController: details.controller,
          mediaWrapper: widget.mediaWrapper,
          imageUrlBuilder: (post) =>
              resolver?.resolveMediaUrl(post, config.viewer) ?? '',
          mediaAspectRatioBuilder: (post) =>
              resolver?.resolveMediaAspectRatio(post, config.viewer),
          videoAspectRatioBuilder: (post) =>
              resolver?.resolveVideoAspectRatio(post, config.viewer),
        );
      },
    );
  }

  PostDetailsUIBuilder _detailsUi(PostPagePresentation presentation) {
    final post = presentation.context.post;
    if (post.booruData case LocalMediaPostData(:final reference)) {
      return localMediaDetailsUi(reference);
    }
    return presentation.usesGenericPresentation
        ? widget.fallbackUiBuilderDecorator?.call(
                _genericPostDetailsUiBuilder,
                post,
              ) ??
              _genericPostDetailsUiBuilder
        : presentation.context.presentation.detailsBuilder(post);
  }

  Widget _buildViewer(
    BuildContext context,
    WidgetRef ref,
    PostDetailsData<Post> details,
    PostPagePresentation currentPresentation, {
    required PostDetailsData<Post>? regularDetails,
  }) {
    final posts = details.posts;
    final controller = details.controller;
    final config = currentPresentation.effectiveConfig;
    final auth = config.auth;
    final viewer = config.viewer;
    final layout = config.layout;
    final gestures = config.postGestures;
    final currentPost = currentPresentation.context.post;
    final local = switch (currentPost.booruData) {
      final LocalMediaPostData data => data,
      _ => null,
    };
    final booruRepo =
        local == null &&
            watchContentMediaAccess(ref, auth, post: currentPost).allowed
        ? ref.watch(booruRepoProvider(auth))
        : null;
    final currentIndex = controller.currentPage.value;
    final fallbackReason =
        _fallbackReasons[currentIndex] ?? currentPresentation.fallbackReason;
    final recovery = switch ((
      fallbackReason,
      currentPresentation.config,
      widget.postRecoveryBuilder,
      _recovering.contains(currentIndex),
    )) {
      (
        final PostPresentationFallbackReason _,
        final config?,
        final builder?,
        false,
      ) =>
        builder(currentPost, config),
      _ => null,
    };
    final startAutomaticRecovery =
        recovery != null &&
        (!currentPost.requiresDetailLookup ||
            (NavigationActivity.of(context) &&
                ref.watch(automaticMediaLoadingEnabledProvider) &&
                controller.currentSettledPage.value == currentIndex)) &&
        _automaticRecoveryAttempted.add(currentIndex);
    if (startAutomaticRecovery) {
      // Reserve the attempt before the next frame so rebuilds cannot queue it twice.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          _recoverPost(
            details: details,
            index: currentIndex,
            recovery: recovery,
          ),
        );
      });
    }
    final hideWarning =
        startAutomaticRecovery || _recovering.contains(currentIndex);
    final scaffold = PostDetailsPageScaffold<Post>(
      key: _viewerScaffoldKey,
      sequence: widget.sequence,
      hasMediaPager: _hasMediaPager,
      mediaNavigationBuilder: _mediaNavigation,
      pagePostBuilder: _mediaPostAt,
      postVisible: _postVisible,
      groupHeaderActions: _groupHeaderActions,
      pageSummaryPreviewBuilder: _groupSummaryPreview,
      pageWrapperBuilder: (context, index, child) =>
          _wrapPage(context, index, child, regularDetails),
      transformController: _transformController,
      isInitPage: _isInitPage,
      controller: controller,
      posts: posts,
      nextLoading: widget.nextLoading,
      nextFailed: widget.nextFailed,
      nextCanLoad: widget.nextCanLoad,
      onRetryNext: widget.onRetryNext,
      onLoadMoreNext: widget.onLoadMoreNext,
      onPageChanged: widget.onPageChanged,
      postGestureHandlerBuilder: booruRepo?.handlePostGesture,
      uiBuilder: _detailsUi(currentPresentation),
      gestureConfig: gestures,
      layoutConfig: layout,
      viewerWarning: currentPresentation.usesGenericPresentation && !hideWarning
          ? PostPresentationFallbackWarning(
              reason: fallbackReason!,
              onRetry: recovery == null
                  ? null
                  : () => unawaited(
                      _recoverPost(
                        details: details,
                        index: currentIndex,
                        recovery: recovery,
                      ),
                    ),
            )
          : null,
      actions: local != null
          ? const []
          : defaultActions(
              note: currentPresentation.usesGenericPresentation
                  ? null
                  : NoteActionButtonWithProvider(
                      currentPost: controller.currentPost,
                      config: auth,
                    ),
              fallbackMoreButton: DefaultFallbackBackupMoreButton<Post>(
                layoutConfig: layout,
                controller: controller,
                authConfig: auth,
                viewerConfig: viewer,
              ),
            ),
      itemBuilder: (context, index) {
        if (widget.sequence != null && widget.sequence!.postAt(index) == null) {
          return _entryItem(context, index);
        }
        return _buildPostItem(context, index, regularDetails!);
      },
    );

    final post = currentPost;
    final wrapper =
        currentPresentation.context.presentation.detailsWrapperBuilder;
    final behaviorCompanion = wrapper == null
        ? null
        : wrapper(
            post: post,
            child: const SizedBox.shrink(),
          );

    return CurrentPostDetailsNotes(
      post: post,
      viewerConfig: viewer,
      authConfig: auth,
      enabled: local == null && !currentPresentation.usesGenericPresentation,
      child: Stack(
        children: [
          scaffold,
          if (behaviorCompanion != null) Offstage(child: behaviorCompanion),
        ],
      ),
    );
  }

  Future<void> _recoverPost({
    required PostDetailsData<Post> details,
    required int index,
    required PostRecoveryCallback recovery,
  }) async {
    if (!mounted || _recovering.contains(index) || !_postVisible(index)) return;
    final binding = widget.sequence?.entries[index].source;
    final startedAccess = binding == null
        ? null
        : ref.read(viewerSourceAccessProvider(binding))?.key;
    if (binding != null && startedAccess == null) return;
    final original = details.controller.postAtPage(index);
    if (original == null) return;
    final originalIdentity = postViewerIdentity(original);
    final owner = original.requiresDetailLookup ? CancelToken() : null;
    bool listedCurrent() =>
        mounted &&
        NavigationActivity.of(context) &&
        !owner!.isCancelled &&
        details.controller.currentPage.value == index;
    if (owner != null) {
      if (!listedCurrent()) {
        _automaticRecoveryAttempted.remove(index);
        return;
      }
      _recoveryOwners[index] = owner;
    }
    setState(() => _recovering.add(index));
    late final PostRecoveryResult result;
    try {
      result = owner == null
          ? await recovery()
          : await runWithApiRequestContext(
              ApiRequestContext(cancelToken: owner, canStart: listedCurrent),
              recovery,
            );
    } catch (_) {
      result = const PostRecoveryFailure(
        PostPresentationFallbackReason.refreshFailed,
      );
    }
    _recoveryOwners.remove(index);
    if (!mounted) return;
    if (!_postVisible(index) || (owner != null && !listedCurrent())) {
      setState(() {
        _automaticRecoveryAttempted.remove(index);
        _recovering.remove(index);
      });
      return;
    }
    final latest = details.controller.postAtPage(index);
    if (latest == null || postViewerIdentity(latest) != originalIdentity) {
      setState(() => _recovering.remove(index));
      return;
    }

    if (binding != null &&
        ref.read(viewerSourceAccessProvider(binding))?.key != startedAccess) {
      setState(() {
        _recovering.remove(index);
        _fallbackReasons[index] = PostPresentationFallbackReason.missingProfile;
      });
      return;
    }
    switch (result) {
      case PostRecoverySuccess(:final post):
        details.controller.replacePost(index, post);
        setState(() {
          _fallbackReasons.remove(index);
          _recovering.remove(index);
        });
      case PostRecoveryFailure(:final reason):
        setState(() {
          _fallbackReasons[index] = reason;
          _recovering.remove(index);
        });
    }
  }
}

// Group metadata can render before its first Page is resolved. Do not wait
// for a synthetic Post or for the Page manifest before presenting Details.
const _groupSummaryDetailsParts = {
  DetailsPart.toolbar,
  DetailsPart.artistInfo,
  DetailsPart.tags,
};

final _groupSummaryUiBuilder = PostDetailsUIBuilder(
  full: {
    DetailsPart.toolbar: (context) => const MediaGroupSummaryActions(),
    DetailsPart.artistInfo: (context) => const _GroupSummaryInformation(),
    DetailsPart.tags: (context) => const _GroupSummaryTags(),
  },
);

class _GroupSummaryInformation extends ConsumerWidget {
  const _GroupSummaryInformation();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = GroupViewerScope.maybeEntryOf(context);
    if (entry == null) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final state = ref.watch(mediaGroupProvider(entry));
    if (state.access == null ||
        !entry.contentReference.sourceKey.startsWith('work:')) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final details = state.details ?? entry.storedDetails;
    final title = details?.summary.title ?? entry.summary.title ?? '';
    final description = details?.description?.text ?? '';
    final creators = details?.creators ?? const [];
    return SliverToBoxAdapter(
      child: ArtistSection(
        commentary: ArtistCommentary(
          originalTitle: title,
          originalDescription: description,
          translatedTitle: '',
          translatedDescription: '',
        ),
        artistTags: {for (final creator in creators) creator.displayName},
        artistAvatarBuilder: pixivWorkCreatorAvatarBuilder(
          creators: creators,
          access: state.access,
        ),
        source:
            InheritedPost.maybeOf<Post>(context)?.source ?? PostSource.none(),
      ),
    );
  }
}

class _GroupSummaryTags extends ConsumerWidget {
  const _GroupSummaryTags();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = GroupViewerScope.maybeEntryOf(context);
    if (entry == null || entry.contentReference.engine == BooruType.nhentai) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final state = ref.watch(mediaGroupProvider(entry));
    if (state.access == null) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final tags =
        state.details?.tags ??
        state.details?.summary.previewTags ??
        entry.storedDetails?.tags ??
        entry.summary.previewTags;
    if (tags == null || tags.values.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    return SliverToBoxAdapter(
      child: RawTagsTile(
        title: Text(context.t.tags.counter(n: tags.values.length)),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final tag in tags.values)
                  if (tag.displayName ?? tag.name case final name?
                      when name.isNotEmpty)
                    KurumiCompactChip(label: name),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final _genericPostDetailsUiBuilder = PostDetailsUIBuilder(
  preview: {
    DetailsPart.info: (context) =>
        const DefaultInheritedInformationSection<Post>(showSource: true),
  },
  full: {
    DetailsPart.info: (context) =>
        const DefaultInheritedInformationSection<Post>(showSource: true),
    DetailsPart.tags: (context) => const _GenericPostTagsSection(),
    DetailsPart.fileDetails: (context) =>
        const DefaultInheritedFileDetailsSection<Post>(),
  },
);

class _GenericPostTagsSection extends StatelessWidget {
  const _GenericPostTagsSection();

  @override
  Widget build(BuildContext context) {
    final post = InheritedPost.of(context);
    final tags = post.tags.toList()..sort();

    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t.post.detail.widgets.tags,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final tag in tags)
                  Chip(label: Text(tag.replaceAll('_', ' '))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class PostPresentationFallbackWarning extends StatelessWidget {
  const PostPresentationFallbackWarning({
    required this.reason,
    this.onRetry,
    super.key,
  });

  final PostPresentationFallbackReason reason;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final message = switch (reason) {
      PostPresentationFallbackReason.missingProfile =>
        context.t.post.detail.fallback.missing_profile,
      PostPresentationFallbackReason.ambiguousProfile =>
        context.t.post.detail.fallback.ambiguous_profile,
      PostPresentationFallbackReason.unavailableEngine =>
        context.t.post.detail.fallback.unavailable_engine,
      PostPresentationFallbackReason.malformedData =>
        context.t.post.detail.fallback.malformed_data,
      PostPresentationFallbackReason.unsupportedVersion =>
        context.t.post.detail.fallback.unsupported_version,
      PostPresentationFallbackReason.removedUpstreamPost =>
        context.t.post.detail.fallback.removed_upstream_post,
      PostPresentationFallbackReason.refreshFailed =>
        context.t.post.detail.fallback.refresh_failed,
      PostPresentationFallbackReason.incompatiblePresentation =>
        context.t.post.detail.site_features_unavailable,
    };

    return SafeArea(
      minimum: const EdgeInsets.all(12),
      child: Material(
        color: Kurumi.themeOf(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Symbols.warning, fill: 1),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                ),
              ),
              if (onRetry != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onRetry,
                  child: Text(context.t.generic.action.retry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
