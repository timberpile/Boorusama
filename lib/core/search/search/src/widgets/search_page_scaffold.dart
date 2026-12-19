import '../../../options/media_format_catalog.dart';
import '../../../../posts/filter/src/types/post_media_filter.dart';
import '../../../../posts/filter/src/widgets/media_filter_view.dart';
import '../../../options/media_filter_query.dart';

import 'dart:async';

import '../../../../selection/ordered_selection_controller.dart';
import '../../../../navigation/destination_profile_scope.dart';
import '../../../../navigation/navigation_controller.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';
import 'package:rich_text_controller/rich_text_controller.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../../../../boorus/nhentai/search/query.dart';
import '../../../../analytics/providers.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../configs/config/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../navigation/destination_activity.dart';
import '../../../../posts/count/widgets.dart';
import '../../../../posts/listing/providers.dart';
import '../../../../posts/listing/src/types/post_search_actions.dart';
import '../../../../posts/listing/types.dart';
import '../../../../configs/manage/providers.dart';
import '../../../../posts/post/types.dart';
import '../../../../posts/links/boorusama_search_link.dart';
import '../../../../posts/links/share_search_link_button.dart';
import '../../../../settings/providers.dart';
import '../../../../tags/metatag/providers.dart';
import '../../../../tags/autocompletes/types.dart';
import '../../../../widgets/widgets.dart';
import '../../../histories/providers.dart';
import '../../../options/providers.dart';
import '../../../options/catalog/aliases.dart';
import '../../../options/search_auto_commit.dart';
import '../../../options/search_option.dart';
import '../../../options/search_options_section.dart';
import '../../../options/search_suggestion_panel.dart';
import '../../../selected_tags/providers.dart';
import '../../../selected_tags/types.dart';
import '../../../suggestions/providers.dart';
import '../../../following_topics/types.dart';
import '../../../following_topics/providers.dart';
import '../../../following_topics/src/widgets/topic_follow_control.dart';
import '../routes/params.dart';
import '../types/topic_search_origin.dart';
import '../types/search_bar_position.dart';
import '../views/search_landing_view.dart';
import 'raw_search_page_scaffold.dart';
import 'raw_search_region.dart';
import 'post_id_search_filter.dart';
import 'search_results_toolbar.dart';
import 'search_controller.dart';
import 'search_profile_session.dart';
import 'selected_tag_list_with_data.dart';

class SearchPageScaffold<T extends Post> extends ConsumerStatefulWidget {
  const SearchPageScaffold({
    required this.fetcher,
    required this.params,
    super.key,
    this.textMatchers,
    this.extraHeaders,
    this.itemBuilder,
    this.resultGridBuilder,
    this.nativeResultBuilder,
    this.preserveOriginalQuery = false,
    this.siteLocal = false,
    this.parseRawInput,
    this.searchRegionBuilder,
    this.landingViewBuilder,
    this.refreshAtStart = true,
    this.retainResultsOnRefresh = false,
    this.showResultHeader = true,
    this.gridHeaderBuilder,
    this.onResultControllerCreated,
  });

  final Widget Function(
    BuildContext context,
    String query,
    int initialPage,
    int? initialScrollPosition,
    PageMode? pageMode,
    Widget header,
    Widget? leadingSliver,
    ({Widget follow, Widget share}) toolbarActions,
  )?
  nativeResultBuilder;

  final SearchParams params;

  /// Account lists use the search editor without exposing a public search link.
  final bool siteLocal;
  final List<TagSearchItem> Function(String)? parseRawInput;
  final bool preserveOriginalQuery;

  String? get initialQuery => params.query;
  int? get initialPage => params.page;
  int? get initialScrollPosition => params.scrollPosition;

  final List<Widget> Function(
    BuildContext context,
    PostGridController<T> postController,
  )?
  extraHeaders;
  final PostsOrErrorCore<T> Function(
    int page,
    SearchTagSet selectedTags,
  )
  fetcher;
  final List<TextMatcher>? textMatchers;
  final IndexedSelectableSearchWidgetBuilder<T>? itemBuilder;
  final Widget Function(
    BuildContext,
    PostGridController<T>,
    IndexedWidgetBuilder,
  )?
  resultGridBuilder;
  final Widget Function(
    ValueNotifier<PostGridController<T>?> postController,
    SearchPageController controller,
  )?
  searchRegionBuilder;
  final Widget Function(SearchPageController controller)? landingViewBuilder;
  final bool refreshAtStart;
  final bool retainResultsOnRefresh;
  final bool showResultHeader;
  final Widget Function(
    PostGridController<T>,
    SelectionModeController,
  )?
  gridHeaderBuilder;
  final ValueChanged<PostGridController<T>>? onResultControllerCreated;

  @override
  ConsumerState<SearchPageScaffold<T>> createState() =>
      _SearchPageScaffoldState<T>();
}

class _SearchPageScaffoldState<T extends Post>
    extends ConsumerState<SearchPageScaffold<T>> {
  late final SelectedTagController _tagsController;
  late final SearchPageController _controller;
  SuggestionsNotifier? _nativeSuggestions;
  late final SelectionModeController _searchModeController;
  late final ValueNotifier<PostGridController<T>?> _postController;
  late final SearchAutoCommit _autoCommit;
  final _topicFeedback = ValueNotifier<String?>(null);
  final _invalidFollowQuery = ValueNotifier(false);
  final _failedTopicChecks = <String, FollowingTopic>{};
  ProviderSubscription<AsyncValue<FollowingTopicsState>>? _checkFeedbackWatch;
  ValueNotifier<TopicSearchOrigin?>? _followOrigin;
  var _followOperation = 0;
  var _adoptingFollowOrigin = false;

  var _mediaFilter = const PostMediaFilter();

  @override
  void initState() {
    super.initState();
    _searchModeController = OrderedSelectionController<Object>();
    final extractor = ref.read(metatagExtractorProvider(ref.readConfigAuth));
    _tagsController = SelectedTagController(
      metatagExtractor: extractor,
      preserveOriginalQuery: widget.preserveOriginalQuery,
    );
    _controller = SearchPageController(
      onSearch: () {
        if (widget.siteLocal) return;
        ref
            .read(searchHistoryProvider.notifier)
            .addHistoryFromController(_tagsController, ref.readConfigAuth);
      },
      metatagExtractor: extractor,
      textMatchers: widget.textMatchers,
      parseRawInput: widget.parseRawInput,
      tagsController: _tagsController,
      optionAliases: searchOptionAliasesFor(ref.readConfigAuth.booruType),
      optionKeys: ref
          .read(searchCapabilitiesProvider(ref.readConfigAuth))
          .options
          .map((option) => option.key)
          .toSet(),
    );
    // Equal text can switch between raw and typed applied tags. The
    // controller publishes that change without a new results request.
    void appliedChanged() => _clearFollowFeedback(clearValidation: false);
    _controller.tagString.addListener(appliedChanged);
    _controller.addListener(appliedChanged);
    _controller.textController.addListener(_clearFollowValidation);
    _tagsController.addListener(_clearFollowValidation);
    ref.listenManual(
      currentReadOnlyBooruConfigProvider.select(
        (profile) => (profile.id, profile.auth, profile.search),
      ),
      (_, _) => _clearFollowFeedback(),
    );
    final session = SearchProfileSession.maybeOf(context);
    session?.snapshot?.restore(_controller);
    _postController = ValueNotifier(null);
    _autoCommit = SearchAutoCommit(
      readQuery: () => _tagsController.rawTagsString,
      readApplied: () => _controller.tagString.value,
      onUnchanged: _controller.setAppliedSelection,
      commit: () {
        if (!mounted) return;
        if ((session?.closeOnClear ?? false) &&
            _controller.tagString.value.isNotEmpty &&
            _tagsController.tags.isEmpty &&
            !_mediaFilter.isActive) {
          final route = ModalRoute.of(context);
          if (route != null &&
              route.isCurrent &&
              route.impliesAppBarDismissal &&
              NavigationActivity.of(context)) {
            final origin = DestinationScope.maybeOf(context)?.id;
            final profile = ref.readConfig;
            if (origin != null && origin.profileId != profile.id) {
              // Commit the empty editor before attempting navigation, so a
              // veto or a concurrently removed profile cannot restore a query.
              _controller.commitSelection();
              unawaited(
                ref
                    .read(navigationControllerProvider.notifier)
                    .finishBrowseSearch(
                      origin: origin,
                      route: route,
                      profileId: profile.id,
                    ),
              );
              return;
            }
            Navigator.of(context).pop();
            return;
          }
          _controller.commitSelection();
          return;
        }
        _controller.commitSelection();
      },
      schedule: (callback) {
        WidgetsBinding.instance.addPostFrameCallback((_) => callback());
        WidgetsBinding.instance.ensureVisualUpdate();
      },
    );
    _controller.inputIsRaw.addListener(_requestSuggestions);
    // RawSearchPageScaffold restores route parameters in its first initState.
    // Restoration must not be mistaken for a user-confirmed query mutation.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.setAppliedSelection();
      _tagsController.addListener(_autoCommit.changed);
      if (_controller.textController.text.isNotEmpty) _requestSuggestions();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final origin = TopicSearchOriginScope.of(context);
    if (origin != _followOrigin) {
      _followOrigin?.removeListener(_onFollowOriginChanged);
      _followOrigin = origin;
      origin?.addListener(_onFollowOriginChanged);
      _clearFollowFeedback();
    }
    if (widget.siteLocal && !NavigationActivity.of(context)) {
      _nativeSuggestions?.cancelPending();
    }
  }

  void _requestSuggestions() {
    if (!mounted) return;
    final config = ref.readConfigAuth;
    final query = _controller.textController.text;
    final option =
        widget.preserveOriginalQuery && !NhentaiSearchTerm.isSingle(query)
        ? null
        : ref
              .read(searchCapabilitiesProvider(config))
              .contextFor(query)
              ?.option;
    final suggestions = ref.read(suggestionsForAuthProvider(config).notifier);
    if (widget.preserveOriginalQuery) _nativeSuggestions = suggestions;
    suggestions.getSuggestions(
      option != null &&
              option.kind != SearchOptionKind.native &&
              option.input != SearchOptionInput.text
          ? ''
          : query,
    );
  }

  @override
  void dispose() {
    _followOrigin?.removeListener(_onFollowOriginChanged);
    _nativeSuggestions?.cancelPending();
    _autoCommit.dispose();
    _tagsController.removeListener(_autoCommit.changed);
    _controller.inputIsRaw.removeListener(_requestSuggestions);
    _tagsController.dispose();
    _controller.dispose();
    _searchModeController.dispose();
    _postController.dispose();
    _topicFeedback.dispose();
    _invalidFollowQuery.dispose();
    super.dispose();
  }

  void _onFollowOriginChanged() {
    if (!_adoptingFollowOrigin) _clearFollowFeedback();
  }

  void _clearFollowValidation() => _invalidFollowQuery.value = false;

  void _clearFollowFeedback({bool clearValidation = true}) {
    _followOperation++;
    _failedTopicChecks.clear();
    _clearCheckFeedback();
    if (clearValidation) _clearFollowValidation();
  }

  void _clearCheckFeedback() {
    _checkFeedbackWatch?.close();
    _checkFeedbackWatch = null;
    _topicFeedback.value = null;
  }

  bool _needsCheckFeedback(FollowingTopic saved, FollowingTopicsState? state) {
    final current = state?.topics
        .where((topic) => topic.id == saved.id)
        .firstOrNull;
    return current != null &&
        current.createdAt == saved.createdAt &&
        current.runtimeRevision == saved.runtimeRevision &&
        current.lastSuccessfulCheckAt == saved.lastSuccessfulCheckAt &&
        current.lastErrorKind != SearchRefreshErrorKind.unsupported;
  }

  Future<void> _openFollow({String? appliedQuery}) async {
    _clearFollowFeedback();
    final origin = _followOrigin;
    // The result header is replaced when committing a query. Own the modal
    // flow here so including pending input cannot dispose its context/ref.
    if (origin?.value != null && !_controller.commitPendingInput()) {
      _invalidFollowQuery.value = true;
      _controller.focus.requestFocus();
      return;
    }
    final useDraft = origin?.value != null || appliedQuery == null;
    final query = useDraft ? _tagsController.rawTagsString : appliedQuery;
    if (query.trim().isEmpty) {
      _invalidFollowQuery.value = true;
      return;
    }
    // Apply accepted pending input before capturing the operation. The
    // scheduled auto-commit then observes that the query is already applied.
    if (useDraft) {
      if (_controller.tagString.value != query) {
        _controller.commitSelection();
      } else {
        _controller.setAppliedSelection();
      }
    }
    final operation = _followOperation;
    bool isCurrent() => mounted && operation == _followOperation;
    await showTopicFollowFlow(
      context,
      ref,
      profileId: ref.readConfig.id,
      query: query,
      queryStructure: useDraft
          ? _queryStructure
          : _structureFor(_controller.appliedTags.tags),
      originatingTopicId: origin?.value?.topic.id,
      original: origin?.value,
      onOriginChanged: (updated) {
        if (!isCurrent() || origin == null) return;
        // This change belongs to the active operation. An independent
        // change to the same origin notifier still invalidates its feedback.
        _adoptingFollowOrigin = true;
        try {
          origin.value = updated;
        } finally {
          _adoptingFollowOrigin = false;
        }
      },
      onSaveFailed: (message) {
        if (isCurrent()) _topicFeedback.value = message;
      },
      onInitialCheckFailed: (topic) {
        if (isCurrent() &&
            _needsCheckFeedback(
              topic,
              ref.read(followingTopicsProvider).valueOrNull,
            )) {
          _failedTopicChecks[topic.id] = topic;
          _topicFeedback.value =
              context.t.following_topics.initial_check_failed;
          _checkFeedbackWatch ??= ref.listenManual(
            followingTopicsProvider,
            (_, next) {
              if (!next.hasValue) return;
              _failedTopicChecks.removeWhere(
                (_, topic) => !_needsCheckFeedback(topic, next.requireValue),
              );
              if (_failedTopicChecks.isEmpty) _clearCheckFeedback();
            },
          );
        }
      },
    );
  }

  SearchQueryStructure? get _queryStructure =>
      _structureFor(_tagsController.tags);

  SearchQueryStructure? _structureFor(List<TagSearchItem> tags) {
    if (tags.isEmpty || tags.any((tag) => tag.isRaw)) return null;
    final terms = tags.map(
      (tag) => widget.preserveOriginalQuery ? tag.originalTag : tag.toString(),
    );
    if (terms.any((term) => term.trim().isEmpty)) return null;
    return SearchQueryStructure.typedTags(terms);
  }

  @override
  Widget build(BuildContext context) {
    final origin = _followOrigin;
    final profile = ref.watchConfig;
    final options = ref.watch(searchCapabilitiesProvider(profile.auth));
    final idOption = options.options
        .where(
          (option) =>
              option.kind == SearchOptionKind.postId && option.key == 'id',
        )
        .firstOrNull;
    final canModifyId =
        idOption?.compose('>=1') != null && idOption?.compose('<=1') != null;
    bool stillSearching() =>
        mounted &&
        _controller.didSearchOnce.value &&
        _controller.textController.text.trim().isEmpty &&
        _controller.textController.value.composing.isCollapsed &&
        _controller.editingTag.value == null &&
        _controller.tagString.value == _tagsController.rawTagsString &&
        ref.readConfig.id == profile.id &&
        idOption != null &&
        refinePostIdSearch(
              tags: _tagsController.tags,
              option: idOption,
              postId: 1,
              direction: PostIdSearchDirection.fromHere,
            ) !=
            null;
    final actions = PostSearchActions(
      profileId: profile.id,
      isActive: () => canModifyId && stillSearching(),
      apply: (post, direction) {
        if (!canModifyId || !stillSearching()) return false;
        if (const PostOriginResolver().resolve(
              post.origin,
              ref.read(booruConfigProvider),
            )
            case ResolvedPostOrigin(:final config) when config == profile) {
          final updated = refinePostIdSearch(
            tags: _tagsController.tags,
            option: idOption!,
            postId: post.id,
            direction: direction,
          );
          if (updated == null) return false;
          _tagsController
            ..clear()
            ..addTags(updated);
          _controller.commitSelection();
          _controller.closeEditor();
          return true;
        }
        return false;
      },
    );
    Widget followAction(
      String query, {
      bool useApplied = false,
      bool iconOnly = false,
    }) => FollowTopicButton(
      query: query,
      queryStructure: useApplied
          ? _structureFor(_controller.appliedTags.tags)
          : _queryStructure,
      originatingTopicId: origin?.value?.topic.id,
      original: origin?.value,
      onOpen: () => _openFollow(appliedQuery: useApplied ? query : null),
      compact: true,
      iconOnly: iconOnly,
      showCount: false,
    );
    Widget topicFeedback(String query) => ValueListenableBuilder(
      valueListenable: _topicFeedback,
      builder: (context, error, _) => switch (error) {
        final message? when query.trim().isNotEmpty => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: _clearFollowFeedback,
                icon: const Icon(Icons.close),
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(48),
                  visualDensity: VisualDensity.standard,
                ),
              ),
            ],
          ),
        ),
        _ => const SizedBox.shrink(),
      },
    );

    final nativeResults = widget.nativeResultBuilder;
    final useResultsToolbar =
        nativeResults == null &&
        widget.gridHeaderBuilder == null &&
        widget.showResultHeader &&
        !widget.siteLocal;
    final search = RawSearchPageScaffold<T>(
      fetcher: widget.fetcher,
      params: widget.params,
      tagsController: _tagsController,
      controller: _controller,
      selectionModeController: _searchModeController,
      onQueryChanged: (_) => _requestSuggestions(),
      extraHeaders: widget.extraHeaders,
      landingView:
          widget.landingViewBuilder?.call(_controller) ??
          DefaultMobileSearchLandingView(controller: _controller),
      itemBuilder: widget.itemBuilder,
      resultGridBuilder: widget.resultGridBuilder,
      nativeResultBuilder: nativeResults == null
          ? null
          : (context, query, page, position, mode, header, leadingSliver) =>
                SearchLinkShareMenu(
                  profileName: profile.name,
                  link: BoorusamaSearchLink.fromRaw(
                    auth: profile.auth,
                    query: query,
                  ),
                  actionBuilder: (context, onShare) => nativeResults(
                    context,
                    query,
                    page,
                    position,
                    mode,
                    header,
                    leadingSliver,
                    (
                      follow: ListenableBuilder(
                        listenable: _tagsController,
                        builder: (context, _) => followAction(query),
                      ),
                      share: KurumiPopupMenuItem(
                        title: Text(context.t.post.action.share),
                        icon: const Icon(Icons.share, size: 18),
                        onTap: onShare,
                      ),
                    ),
                  ),
                ),
      searchSuggestions: DefaultSearchSuggestions(
        multiSelectController: _searchModeController,
        config: ref.watchConfigAuth,
        siteLocal: widget.siteLocal,
      ),
      siteLocal: widget.siteLocal,
      refreshAtStart: widget.refreshAtStart,
      retainResultsOnRefresh: widget.retainResultsOnRefresh,
      gridHeaderBuilder: widget.gridHeaderBuilder,
      resultsToolbarBuilder: useResultsToolbar
          ? (postController, selection, query, requestTags) =>
                ListenableBuilder(
                  listenable: _controller,
                  builder: (context, _) => SearchResultsToolbar<T>(
                    controller: postController,
                    selection: selection,
                    requestTags: requestTags,
                    follow: (iconOnly) => followAction(
                      query,
                      useApplied: true,
                      iconOnly: iconOnly,
                    ),
                    shareLink: switch (_structureFor(
                      _controller.appliedTags.tags,
                    )) {
                      final structure? => BoorusamaSearchLink.fromTags(
                        auth: profile.auth,
                        tags: structure.typedTags,
                      ),
                      null => BoorusamaSearchLink.fromRaw(
                        auth: profile.auth,
                        query: query,
                      ),
                    },
                  ),
                )
          : null,
      resultHeader: MultiValueListenableBuilder2(
        first: _controller.tagString,
        second: _tagsController,
        builder: (context, value, _) => ValueListenableBuilder(
          valueListenable: _postController,
          builder: (context, postController, child) => useResultsToolbar
              ? topicFeedback(value)
              : widget.showResultHeader && postController != null
              ? LayoutBuilder(
                  builder: (context, constraints) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child:
                                (MediaFilterScope.maybeOf(context)
                                        ?.localFilter
                                        .isActive ??
                                    false)
                                ? const SizedBox.shrink()
                                : switch (ref
                                      .watchConfigAuth
                                      .booruType
                                      .postCountMethod) {
                                    PostCountMethod.endpoint =>
                                      ResultHeaderWithProvider(
                                        selectedTagsString:
                                            appendMediaFilterTerms(
                                              value,
                                              MediaFilterScope.maybeOf(
                                                    context,
                                                  )?.nativeTerms ??
                                                  const [],
                                            ),
                                        onRefresh: null,
                                        fallback: ResultHeaderFromController(
                                          controller: postController,
                                          onRefresh: null,
                                          hasCount: true,
                                        ),
                                      ),
                                    PostCountMethod.search =>
                                      ResultHeaderFromController(
                                        controller: postController,
                                        onRefresh: null,
                                        hasCount: true,
                                      ),
                                    PostCountMethod.notSupported =>
                                      const SizedBox.shrink(),
                                  },
                          ),
                          if (!widget.siteLocal)
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth * 0.55,
                              ),
                              child: IntrinsicWidth(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SearchLinkShareMenu(
                                      profileName: ref.watchConfig.name,
                                      link: switch (_queryStructure) {
                                        final structure? =>
                                          BoorusamaSearchLink.fromTags(
                                            auth: ref.watchConfigAuth,
                                            tags: structure.typedTags,
                                          ),
                                        null => BoorusamaSearchLink.fromRaw(
                                          auth: ref.watchConfigAuth,
                                          query: value,
                                        ),
                                      },
                                    ),
                                    Flexible(
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxWidth: constraints.maxWidth * 0.55,
                                        ),
                                        child: followAction(value),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      topicFeedback(value),
                    ],
                  ),
                )
              : nativeResults != null
              ? topicFeedback(value)
              : const SizedBox.shrink(),
        ),
      ),
      searchRegion: ValueListenableBuilder(
        valueListenable: _invalidFollowQuery,
        child:
            widget.searchRegionBuilder?.call(_postController, _controller) ??
            DefaultSearchRegion(
              controller: _controller,
              siteLocal: widget.siteLocal,
              initialQuery: widget.initialQuery,
              fromSearchBar: widget.params.fromSearchBar ?? false,
              postController: _postController,
            ),
        builder: (context, invalid, child) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            child!,
            if (invalid)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    context.t.following_topics.edit_invalid_query,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      onPostControllerCreated: (controller) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _postController.value = controller;
          widget.onResultControllerCreated?.call(controller);
        });
      },
    );
    return MediaFilterView(
      key: MediaFilterViewKey((profile.id, profile.auth)),
      availableFormats: mediaFormatsFor(profile.auth.booruType),
      resolve: widget.siteLocal || nativeResults != null
          ? null
          : (filter) => resolveMediaFilter(
              profile.search,
              filter,
              _controller.tagString.value,
            ),
      onApplied: (filter) {
        _mediaFilter = filter;
        if (filter.isActive) _controller.didSearchOnce.value = true;
        _controller.closeEditor();
      },
      child: PostSearchActionsScope(
        actions: actions,
        child: search,
      ),
    );
  }
}

class DefaultMobileSearchLandingView extends ConsumerWidget {
  const DefaultMobileSearchLandingView({
    super.key,
    this.notice,
    required this.controller,
  });
  final SearchPageController controller;
  final Widget? notice;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SearchLandingView(
    child: DefaultSearchLandingChildren(
      notice: notice,
      children: [
        DefaultMobileQueryActionSection(controller: controller),
        DefaultMobileFavoriteTagsSection(controller: controller),
        DefaultMobileSearchHistorySection(controller: controller),
      ],
    ),
  );
}

class DefaultMobileSearchHistorySection extends StatelessWidget {
  const DefaultMobileSearchHistorySection({
    super.key,
    required this.controller,
  });
  final SearchPageController controller;
  @override
  Widget build(BuildContext context) =>
      DefaultSearchHistorySection(onHistoryTap: controller.tapHistoryTag);
}

class DefaultMobileFavoriteTagsSection extends StatelessWidget {
  const DefaultMobileFavoriteTagsSection({super.key, required this.controller});
  final SearchPageController controller;
  @override
  Widget build(BuildContext context) =>
      DefaultFavoriteTagsSection(onTagTap: controller.tapFavTag);
}

class DefaultMobileQueryActionSection extends StatelessWidget {
  const DefaultMobileQueryActionSection({super.key, required this.controller});
  final SearchPageController controller;
  @override
  Widget build(BuildContext context) =>
      SearchOptionsSection(controller: controller);
}

class DefaultSearchRegion extends ConsumerWidget {
  const DefaultSearchRegion({
    required this.controller,
    required this.postController,
    this.innerSearchButton,
    this.initialQuery,
    this.fromSearchBar = false,
    this.siteLocal = false,
    super.key,
  });
  final bool fromSearchBar;
  final bool siteLocal;
  final SearchPageController controller;
  final ValueNotifier<PostGridController?> postController;
  final String? initialQuery;
  final Widget? innerSearchButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final autoFocusSearchBar = ref.watch(
      settingsProvider.select((value) => value.autoFocusSearchBar),
    );
    final searchBarPosition = ref.watch(searchBarPositionProvider);
    return ValueListenableBuilder(
      valueListenable: postController,
      builder: (context, postControllerValue, _) => RawSearchRegion(
        searchBarPosition: searchBarPosition,
        autoFocusSearchBar: fromSearchBar || autoFocusSearchBar,
        controller: controller,
        tagList: SelectedTagListWithData(
          controller: controller.tagsController,
          config: ref.watchConfig,
          siteLocal: siteLocal,
        ),
        innerSearchButton: innerSearchButton ?? const SizedBox.shrink(),
        initialQuery: initialQuery,
      ),
    );
  }
}

class DefaultSearchSuggestions extends ConsumerWidget {
  const DefaultSearchSuggestions({
    required this.multiSelectController,
    required this.config,
    this.tagSuggestionConfig,
    this.tagSuggestions,
    this.allowRawQuery = true,
    this.siteLocal = false,
    super.key,
  });
  final SelectionModeController multiSelectController;
  final BooruConfigAuth config;
  final BooruConfigAuth? tagSuggestionConfig;
  final List<AutocompleteData> Function(String draft)? tagSuggestions;
  final bool allowRawQuery;
  final bool siteLocal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = InheritedSearchPageController.of(context);
    final colorScheme = Kurumi.themeOf(context).colorScheme;
    final searchBarPosition = ref.watch(searchBarPositionProvider);
    return SearchRegionSafeArea(
      selectionModeController: multiSelectController,
      child: MultiValueListenableBuilder2(
        first: controller.state,
        second: controller.didSearchOnce,
        builder: (_, state, searchOnce) => state == SearchState.suggestions
            ? ColoredBox(
                color: colorScheme.surface,
                child: Column(
                  children: [
                    ref
                        .watch(analyticsProvider)
                        .maybeWhen(
                          data: (analytics) => SearchViewAnalyticsAnchor(
                            routeName: '/search_suggestions',
                            previousRoute: !searchOnce
                                ? ModalRoute.of(context)?.settings
                                : const RouteSettings(name: '/search_result'),
                            analytics: analytics,
                          ),
                          orElse: () => const SizedBox.shrink(),
                        ),
                    Expanded(
                      child: SearchSuggestionPanel(
                        config: config,
                        tagSuggestionConfig: tagSuggestionConfig,
                        tagSuggestions: tagSuggestions,
                        allowRawQuery: allowRawQuery,
                        siteLocal: siteLocal,
                        controller: controller,
                        reverse: searchBarPosition == SearchBarPosition.bottom,
                      ),
                    ),
                  ],
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}
