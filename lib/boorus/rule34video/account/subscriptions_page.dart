import 'package:flutter/foundation.dart' show listEquals;

import 'dart:async';

import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/http/client/coordination.dart';
import '../../../core/http/client/providers.dart';
import '../../../core/errors/types.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/navigation/destination_activity.dart';
import '../../../core/navigation/destination_profile_scope.dart';
import '../../../core/search/options/collapsible_search_section.dart';
import '../../../core/search/options/search_modal_back_handler.dart';
import '../../../core/search/options/labels.dart';
import '../../../core/search/options/search_option.dart';
import '../../../core/posts/listing/types.dart';
import '../../../core/posts/listing/widgets.dart';
import '../../../core/posts/listing/src/widgets/post_grid_controller.dart';
import '../../../core/posts/listing/src/widgets/timeline_option_selector.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/search/search/routes.dart';
import '../../../core/search/search/widgets.dart';
import '../../../core/search/selected_tags/types.dart';
import '../../../core/search/suggestions/providers.dart';
import '../client_provider.dart';
import '../rule34video_repository.dart';
import '../search/query.dart';
import '../search/options.dart';
import 'account_page.dart';
import 'collections_page.dart';

List<TagSearchItem> _parseInput(String input) => [
  for (final (source, kind) in splitRule34VideoSubscriptionInput(input))
    if (kind != null)
      TagSearchItem.fromString(
        source,
        category: rule34VideoSuggestionCategory(kind),
      )
    else if (isRule34VideoSubscriptionOption(source))
      TagSearchItem.fromString(source)
    else
      TagSearchItem.raw(tag: source),
];

enum Rule34VideoSubscriptionSort {
  newest,
  oldest,
  mostViewed,
  topRated,
  longest,
  title;

  IconData get icon => switch (this) {
    newest => Icons.schedule,
    oldest => Icons.history,
    mostViewed => Icons.visibility_outlined,
    topRated => Icons.star_outline,
    longest => Icons.timelapse,
    title => Icons.sort_by_alpha,
  };
}

enum Rule34VideoSubscriptionDuration {
  any(0, null),
  underMinute(0, 60),
  oneToFive(60, 300),
  fiveToTwenty(300, 1200),
  overTwenty(1200, null);

  const Rule34VideoSubscriptionDuration(this.minimum, this.maximum);
  final int minimum;
  final int? maximum;
  bool includes(double seconds) =>
      seconds >= minimum && (maximum == null || seconds < maximum!);
}

List<Rule34VideoItem> rule34VideoProjectSubscriptionPage(
  List<Rule34VideoItem> items,
  Rule34VideoSubscriptionSort sort,
  Rule34VideoSubscriptionDuration duration,
) {
  final visible = items.indexed
      .where((entry) => duration.includes(entry.$2.listingDurationSeconds ?? 0))
      .toList();
  visible.sort((a, b) {
    final left = a.$2;
    final right = b.$2;
    final i = left.listingIndex ?? a.$1;
    final j = right.listingIndex ?? b.$1;
    final comparison = switch (sort) {
      Rule34VideoSubscriptionSort.newest => i.compareTo(j),
      Rule34VideoSubscriptionSort.oldest => j.compareTo(i),
      Rule34VideoSubscriptionSort.mostViewed => (right.views ?? 0).compareTo(
        left.views ?? 0,
      ),
      Rule34VideoSubscriptionSort.topRated => (right.rating ?? 0).compareTo(
        left.rating ?? 0,
      ),
      Rule34VideoSubscriptionSort.longest =>
        (right.listingDurationSeconds ?? 0).compareTo(
          left.listingDurationSeconds ?? 0,
        ),
      Rule34VideoSubscriptionSort.title =>
        (left.listingTitle ?? left.title).toLowerCase().compareTo(
          (right.listingTitle ?? right.title).toLowerCase(),
        ),
    };
    return comparison != 0 ? comparison : i.compareTo(j);
  });
  return [for (final entry in visible) entry.$2];
}

class Rule34VideoSubscriptionsPage extends StatelessWidget {
  const Rule34VideoSubscriptionsPage({super.key});

  @override
  Widget build(BuildContext context) => Rule34VideoAccountPage(
    title: context.t.rule34video.subscriptions,
    builder: (_, access) => _Timeline(access),
  );
}

class _Timeline extends ConsumerStatefulWidget {
  const _Timeline(this.access);
  final Rule34VideoAccountAccess access;

  @override
  ConsumerState<_Timeline> createState() => _TimelineState();
}

typedef _SubscriptionSeed = ({String key, int index, Rule34VideoPage page});

class _TimelineState extends ConsumerState<_Timeline> {
  var _sort = Rule34VideoSubscriptionSort.newest;
  var _duration = Rule34VideoSubscriptionDuration.any;
  var _types = const <Rule34VideoType>[];
  _SubscriptionSeed? _seed;
  _SubscriptionSeed? _firstPage;
  _SubscriptionSeed? _lastPage;
  (List<String>, Rule34VideoQuery)? _appliedQuery;
  int? _revision;
  PostGridController<Post>? _grid;
  var _active = false;
  var _selected = false;
  var _activityRevision = 0;
  var _refreshPending = false;
  var _refreshScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final selected = DestinationScope.maybeOf(context)?.active ?? true;
    final active = NavigationActivity.of(context);
    if (_active != active) _activityRevision++;
    if (selected && !_selected) _invalidateListing();
    _active = active;
    _selected = selected;
    _scheduleRefresh();
  }

  void _invalidateListing() {
    _firstPage = null;
    _lastPage = null;
    _seed = null;
    _refreshPending = true;
  }

  void _onGridCreated(PostGridController<Post> grid) {
    // When a query changes, its grid owns the new first read and any matching
    // filter-preview seed. The previous grid must never publish to this one.
    _grid = grid;
    _refreshPending = true;
    _scheduleRefresh();
  }

  void _scheduleRefresh() {
    if (!_active || !_refreshPending || _refreshScheduled || _grid == null) {
      return;
    }
    _refreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshScheduled = false;
      if (!mounted || !_refreshPending || !widget.access.current()) return;
      final grid = _grid;
      if (grid == null) return;
      _refreshPending = false;
      unawaited(_refresh(grid));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _refresh(PostGridController<Post> grid) async {
    final activity = _activityRevision;
    await grid.refresh(maintainPage: true);
    if (!mounted || !identical(grid, _grid)) return;
    final error = grid.errors.value ?? grid.refreshError.value;
    if (error is RequestCancelledError && activity != _activityRevision) {
      _refreshPending = true;
      _scheduleRefresh();
    }
  }

  Future<Rule34VideoQuery> _compile(
    List<String> tags,
    CancelToken token,
  ) {
    final profile = widget.access.profile;
    final client = ref.read(rule34VideoClientProvider(profile.auth));
    return Rule34VideoQuery.compile(
      [...?profile.search.filter.alwaysIncludeTags?.tags, ...tags],
      subscriptions: true,
      lookup: (kind, name) =>
          client.suggest(kind: kind, query: name, cancelToken: token),
    );
  }

  List<String> _queryTerms(List<TagSearchItem> tags) => [
    for (final tag in tags) tag.originalTag,
  ];

  String _queryKey(Rule34VideoQuery query) => Uri(
    queryParameters: rule34VideoSubscriptionParameters(
      query.text,
      query.filters,
    ),
  ).query;

  Future<Rule34VideoPage> _serverPage(
    int page,
    Rule34VideoQuery query,
    CancelToken token, {
    bool retryUnavailable = false,
  }) {
    var canRetry = retryUnavailable;
    return widget.access.read(
      (client, token) async {
        Future<Rule34VideoPage> fetch() => client.subscriptions(
          page: page,
          query: query.text,
          filters: query.filters,
          cancelToken: token,
        );
        try {
          return await fetch();
        } on DioException catch (error) {
          if (!canRetry || token.isCancelled || !widget.access.current()) {
            rethrow;
          }
          final cooldown = error.error;
          final delay = switch (cooldown) {
            ApiCooldownException(:final quota) =>
              ref.read(apiRequestCoordinatorProvider).cooldownRemaining(quota),
            _
                when const {
                  408,
                  500,
                  502,
                  503,
                  504,
                }.contains(error.response?.statusCode) =>
              Duration.zero,
            _ => null,
          };
          if (delay == null || delay > const Duration(seconds: 5)) rethrow;
          // Reuse the origin's own cooldown and keep the first load pending.
          canRetry = false;
          if (delay > Duration.zero) {
            final ready = Completer<void>();
            final timer = Timer(delay, ready.complete);
            try {
              await Future.any([ready.future, token.whenCancel]);
            } finally {
              timer.cancel();
            }
          }
          if (token.isCancelled || !widget.access.current()) {
            throw RequestCancelledError();
          }
          return fetch();
        }
      },
      cancelToken: token,
      allowPopup: true,
    );
  }

  PostsOrError<Post> _fetch(int page, List<TagSearchItem> tags) =>
      TaskEither.tryCatch(
        () async {
          final profile = widget.access.profile;
          if (!rule34VideoAllowsExplicit(profile.search.filter)) {
            return PostResult<Post>.empty();
          }
          final caller = ApiRequestContext.current();
          if (caller.isPassive || !widget.access.current(allowPopup: true)) {
            throw RequestCancelledError();
          }
          final token = caller.cancelToken ?? CancelToken();
          final sort = _sort;
          final duration = _duration;
          final revision = _revision;
          final terms = _queryTerms(tags);
          final compiled = _appliedQuery;
          final query = compiled != null && listEquals(terms, compiled.$1)
              ? compiled.$2
              : await _compile(terms, token);
          bool current() =>
              mounted &&
              !token.isCancelled &&
              widget.access.current(allowPopup: true) &&
              revision ==
                  ref.read(
                    rule34VideoSubscriptionsRevisionProvider(profile.id),
                  );
          if (!current()) throw RequestCancelledError();
          _appliedQuery = (terms, query);
          final key = _queryKey(query);
          final seed = _seed;
          final Rule34VideoPage result;
          if (seed != null && seed.index == page && seed.key == key) {
            _seed = null;
            result = seed.page;
          } else {
            result = await _serverPage(
              page,
              query,
              token,
              retryUnavailable: page == 1 && _firstPage?.key != key,
            );
          }
          if (!current()) throw RequestCancelledError();
          _lastPage = (key: key, index: page, page: result);
          if (page == 1) {
            _firstPage = _lastPage;
            if (result.videoTypes.isNotEmpty &&
                !listEquals(
                  result.videoTypes
                      .map((type) => (type.id, type.label))
                      .toList(),
                  _types.map((type) => (type.id, type.label)).toList(),
                )) {
              setState(() => _types = result.videoTypes);
            }
          }
          return rule34VideoListingResult(
            profile,
            page,
            result,
            total:
                result.total ??
                (_firstPage?.key == key ? _firstPage?.page.total : null),
            pageSize: switch (_firstPage) {
              final first?
                  when first.key == key &&
                      first.page.hasMore &&
                      first.page.items.isNotEmpty =>
                first.page.items.length,
              _ => null,
            },
            items: rule34VideoProjectSubscriptionPage(
              result.items,
              sort,
              duration,
            ),
          );
        },
        (error, stack) => switch (error) {
          final Rule34VideoQueryException query => UnknownError(
            error: query,
            message: 'Rule34Video subscriptions query could not be resolved',
          ),
          _ => rule34VideoListingError(error, stack),
        },
      );

  Future<_SubscriptionSeed> _preview(
    List<TagSearchItem> tags,
    CancelToken token,
  ) async {
    final terms = _queryTerms(tags);
    final compiled = _appliedQuery;
    final query = compiled != null && listEquals(terms, compiled.$1)
        ? compiled.$2
        : await _compile(terms, token);
    final key = _queryKey(query);
    if (_firstPage case final seed? when seed.key == key) return seed;
    return (key: key, index: 1, page: await _serverPage(1, query, token));
  }

  void _applyFilters(
    SearchPageController search,
    List<TagSearchItem> tags,
    _SubscriptionSeed? seed,
  ) {
    if (!widget.access.current()) return;
    search.tagsController
      ..clear()
      ..addTags(tags);
    if (search.tagsController.rawTagsString != search.tagString.value) {
      _seed = seed;
    }
    search.closeEditor();
    search.commitSelection();
  }

  void _reproject(PostGridController<Post> grid) {
    _seed = grid.pageMode == PageMode.paginated ? _lastPage : _firstPage;
    unawaited(_refresh(grid));
  }

  @override
  Widget build(BuildContext context) {
    final text = context.t.rule34video;
    String optionLabel(String key) =>
        searchOptionChoiceLabel(context, SearchOptionChoice(key, key));
    final revision = ref.watch(
      rule34VideoSubscriptionsRevisionProvider(widget.access.profile.id),
    );
    if (_revision != null && _revision != revision) _invalidateListing();
    _revision = revision;
    _scheduleRefresh();

    final sortLabels = [
      text.newest,
      text.oldest,
      optionLabel('rule34video_most_viewed'),
      optionLabel('rule34video_top_rated'),
      optionLabel('rule34video_longest'),
      text.title_az,
    ];
    final durationLabels = [
      text.any_length,
      text.under_minute,
      text.one_to_five,
      text.five_to_twenty,
      text.over_twenty,
    ];
    final filtersAllowed = rule34VideoAllowsExplicit(
      widget.access.profile.search.filter,
    );
    return Scaffold(
      appBar: KurumiAppBar(
        title: Text(
          text.subscriptions,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SearchOptionChipScope(
        capabilities: SearchCapabilities(rule34VideoSearchOptions(_types)),
        child: ProviderScope(
          overrides: [isolateRule34VideoSuggestions()],
          child: SearchPageScaffold<Post>(
            params: const SearchParams(query: ''),
            siteLocal: true,
            parseRawInput: _parseInput,
            preserveOriginalQuery: true,
            fetcher: (page, tags) => _fetch(page, tags.tags.toList()),
            refreshAtStart: false,
            retainResultsOnRefresh: true,
            showResultHeader: false,
            onResultControllerCreated: _onGridCreated,
            landingViewBuilder: (search) => filtersAllowed
                ? _SubscriptionFiltersPanel(
                    key: ValueKey((search.tagString.value, revision)),
                    initial: search.tagsController.tags.toList(),
                    types: _types,
                    showPreviewCount:
                        _duration == Rule34VideoSubscriptionDuration.any,
                    auth: widget.access.profile.auth,
                    suggest: (kind, query, token) => ref
                        .read(
                          rule34VideoClientProvider(widget.access.profile.auth),
                        )
                        .suggest(kind: kind, query: query, cancelToken: token),
                    preview: _preview,
                    onApply: (tags, seed) => _applyFilters(search, tags, seed),
                  )
                : SearchLandingView(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(context.t.rule34video.subscriptions_hidden),
                    ),
                  ),
            gridHeaderBuilder: (grid, selection) => PostGridConfigurationHeader(
              controller: grid,
              selectionModeController: selection,
              showCounter: _duration == Rule34VideoSubscriptionDuration.any,
              counterLabel: (controller) => switch (controller.count.value) {
                final total? => context.t.search.result_counter(n: total),
                _ => text.subscriptions_loaded(n: controller.total),
              },
              additionalControls: [
                const SizedBox(width: 2),
                TimelineOptionSelector(
                  label: sortLabels[_sort.index],
                  options: Rule34VideoSubscriptionSort.values,
                  value: _sort,
                  optionIcon: (sort) => sort.icon,
                  optionLabel: (sort) => sortLabels[sort.index],
                  onSelected: (value) {
                    if (value == _sort) return;
                    setState(() => _sort = value);
                    _reproject(grid);
                  },
                ),
                const SizedBox(width: 2),
                TimelineOptionSelector(
                  label: durationLabels[_duration.index],
                  options: Rule34VideoSubscriptionDuration.values,
                  value: _duration,
                  optionIcon: (_) => Icons.timer_outlined,
                  optionLabel: (duration) => durationLabels[duration.index],
                  onSelected: (value) {
                    if (value == _duration) return;
                    setState(() => _duration = value);
                    _reproject(grid);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef _EntitySelection = ({List<TagSearchItem> terms, String? match});

Rule34VideoTermKind? _wireKind(Rule34VideoTermKind? kind) =>
    kind == Rule34VideoTermKind.character ? Rule34VideoTermKind.tag : kind;

Rule34VideoSearchTerm? _entityTerm(TagSearchItem item) =>
    item.isRaw ? null : Rule34VideoSearchTerm.parse(item.originalTag);

String _matchKey(Rule34VideoTermKind kind) => '${kind.name}-match';

bool _isSubscriptionFilter(TagSearchItem item) =>
    _entityTerm(item) != null ||
    (!item.isRaw && isRule34VideoSubscriptionOption(item.originalTag));

String _entityGroupLabel(
  BuildContext context,
  Rule34VideoTermKind kind,
) => switch (kind) {
  Rule34VideoTermKind.tag => context.t.post.detail.widgets.tags,
  Rule34VideoTermKind.character => context.t.post.detail.tag_group_characters,
  Rule34VideoTermKind.artist => context.t.post.detail.tag_group_artists,
  Rule34VideoTermKind.category => context.t.post.detail.tag_group_categories,
};

class _SubscriptionFiltersPanel extends StatefulWidget {
  const _SubscriptionFiltersPanel({
    required this.initial,
    required this.types,
    required this.showPreviewCount,
    required this.auth,
    required this.suggest,
    required this.preview,
    required this.onApply,
    super.key,
  });

  final List<TagSearchItem> initial;
  final List<Rule34VideoType> types;
  final bool showPreviewCount;
  final BooruConfigAuth auth;
  final Future<List<Rule34VideoSuggestion>> Function(
    Rule34VideoTermKind kind,
    String query,
    CancelToken token,
  )
  suggest;
  final Future<_SubscriptionSeed> Function(List<TagSearchItem>, CancelToken)
  preview;
  final void Function(List<TagSearchItem>, _SubscriptionSeed?) onApply;

  @override
  State<_SubscriptionFiltersPanel> createState() =>
      _SubscriptionFiltersPanelState();
}

class _SubscriptionFiltersPanelState extends State<_SubscriptionFiltersPanel> {
  final _terms = <TagSearchItem>[];
  final _types = <int>{};
  final _matches = <Rule34VideoTermKind, String>{};
  Timer? _countDelay;
  CancelToken? _countToken;
  _SubscriptionSeed? _seed;

  static const _matchGroups = [
    Rule34VideoTermKind.tag,
    Rule34VideoTermKind.category,
    Rule34VideoTermKind.artist,
  ];

  @override
  void initState() {
    super.initState();
    for (final item in widget.initial.where(_isSubscriptionFilter)) {
      final value = item.originalTag;
      if (value.startsWith('type:')) {
        _types.addAll(value.substring(5).split(',').map(int.tryParse).nonNulls);
      } else if (_entityTerm(item) != null) {
        _terms.add(item);
      } else {
        for (final kind in _matchGroups) {
          final key = '${_matchKey(kind)}:';
          if (value.startsWith(key)) {
            final mode = value.substring(key.length);
            if (mode == 'all' || mode == 'any') _matches[kind] = mode;
          }
        }
      }
    }
    _scheduleCount();
  }

  List<TagSearchItem> _draft() => [
    ...widget.initial.where((item) => !_isSubscriptionFilter(item)),
    ..._terms,
    if (_types.isNotEmpty) TagSearchItem.fromString('type:${_types.join(',')}'),
    for (final match in _matches.entries)
      TagSearchItem.fromString('${_matchKey(match.key)}:${match.value}'),
  ];

  void _scheduleCount() {
    _countDelay?.cancel();
    _countToken?.cancel();
    _seed = null;
    _countDelay = Timer(const Duration(milliseconds: 350), () async {
      final token = _countToken = CancelToken();
      try {
        final seed = await widget.preview(_draft(), token);
        if (mounted && !token.isCancelled) setState(() => _seed = seed);
      } catch (_) {
        // Apply remains available if a preview cannot be loaded.
      }
    });
  }

  Future<void> _pickTypes() async {
    final text = context.t.rule34video;
    final selected = Set<int>.of(_types);
    final result = await _showFilterPicker<Set<int>>(
      context,
      (context) => StatefulBuilder(
        builder: (context, update) => _FilterPickerFrame(
          title: text.type,
          onDone: () => Navigator.pop(context, selected),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final type in widget.types)
                CheckboxListTile(
                  value: selected.contains(type.id),
                  title: Text(type.label),
                  onChanged: (enabled) => update(() {
                    if (enabled ?? false) {
                      selected.add(type.id);
                    } else {
                      selected.remove(type.id);
                    }
                  }),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _types
        ..clear()
        ..addAll(result);
      _scheduleCount();
    });
  }

  Iterable<TagSearchItem> _groupTerms(Rule34VideoTermKind kind) =>
      _terms.where((item) => _entityTerm(item)?.kind == kind);

  Future<void> _pickEntities(Rule34VideoTermKind kind) async {
    final matchGroup = _wireKind(kind)!;
    final related = _terms.where((item) {
      final term = _entityTerm(item);
      return term?.kind != kind && _wireKind(term?.kind) == matchGroup;
    }).toList();
    final result = await _showFilterPicker<_EntitySelection>(
      context,
      (context) => _EntityFilterPicker(
        group: kind,
        initial: (
          terms: _groupTerms(kind).toList(),
          match: _matches[matchGroup],
        ),
        related: related,
        auth: widget.auth,
        suggest: widget.suggest,
      ),
    );
    if (!mounted || result == null) return;
    final ids = result.terms
        .map((item) => _entityTerm(item)?.id)
        .nonNulls
        .toSet();
    setState(() {
      _terms
        ..removeWhere((item) {
          final term = _entityTerm(item);
          return term?.kind == kind ||
              (_wireKind(term?.kind) == matchGroup && ids.contains(term?.id));
        })
        ..addAll(result.terms);
      if (result.match case final match?) {
        _matches[matchGroup] = match;
      } else {
        _matches.remove(matchGroup);
      }
      _scheduleCount();
    });
  }

  @override
  void dispose() {
    _countDelay?.cancel();
    _countToken?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = context.t.rule34video;
    final total = widget.showPreviewCount ? _seed?.page.total : null;
    final hasFilters =
        _types.isNotEmpty || _terms.isNotEmpty || _matches.isNotEmpty;
    Widget option({
      required String title,
      required int selected,
      required IconData icon,
      required VoidCallback onTap,
    }) => KurumiSettingsCard(
      margin: const EdgeInsets.only(bottom: 6),
      padding: EdgeInsets.zero,
      child: ListTile(
        dense: true,
        leading: Icon(icon, size: 20),
        title: Text(title),
        subtitle: selected == 0
            ? null
            : Text(text.filters_selected(n: selected)),
        trailing: const Icon(Symbols.chevron_right, size: 20),
        onTap: onTap,
      ),
    );
    return SearchLandingView(
      disableAnimation: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: CollapsibleSearchSection(
          title: context.t.search_options.title,
          storageId: 'rule34video-subscription-search-options',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.types.isNotEmpty)
                option(
                  title: text.type,
                  selected: _types.length,
                  icon: Symbols.category,
                  onTap: _pickTypes,
                ),
              for (final (kind, icon) in const [
                (Rule34VideoTermKind.tag, Symbols.sell),
                (Rule34VideoTermKind.character, Symbols.face),
                (Rule34VideoTermKind.category, Symbols.grid_view),
                (Rule34VideoTermKind.artist, Symbols.person),
              ])
                option(
                  title: _entityGroupLabel(context, kind),
                  selected: _groupTerms(kind).length,
                  icon: icon,
                  onTap: () => _pickEntities(kind),
                ),
              const SizedBox(height: 4),
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowSpacing: 4,
                children: [
                  TextButton(
                    onPressed: !hasFilters
                        ? null
                        : () => setState(() {
                            _terms.clear();
                            _types.clear();
                            _matches.clear();
                            _scheduleCount();
                          }),
                    child: Text(text.clear_filters),
                  ),
                  FilledButton(
                    onPressed: () => widget.onApply(_draft(), _seed),
                    child: Text(
                      total == null ? text.apply : text.apply_count(n: total),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<T?> _showFilterPicker<T>(
  BuildContext context,
  WidgetBuilder builder,
) => Kurumi.showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (context) => SearchModalBackHandler(child: builder(context)),
);

class _FilterPickerFrame extends StatelessWidget {
  const _FilterPickerFrame({
    required this.title,
    required this.child,
    required this.onDone,
  });

  final String title;
  final Widget child;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SafeArea(
        top: false,
        bottom: keyboard == 0,
        child: LayoutBuilder(
          builder: (context, constraints) => ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: constraints.maxHeight * (keyboard > 0 ? 1 : .72),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: KurumiFittedText(
                            Text(
                              title,
                              maxLines: 1,
                              style: Kurumi.themeOf(context)
                                  .textTheme
                                  .titleLarge,
                            ),
                            minimumWrappingFontSizeGain: 1.5,
                          ),
                        ),
                      ),
                      CloseButton(onPressed: () => Navigator.pop(context)),
                    ],
                  ),
                ),
                Flexible(child: child),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FilledButton(
                      onPressed: onDone,
                      child: Text(context.t.generic.done),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EntityFilterPicker extends StatefulWidget {
  const _EntityFilterPicker({
    required this.group,
    required this.initial,
    required this.related,
    required this.auth,
    required this.suggest,
  });

  final Rule34VideoTermKind group;
  final _EntitySelection initial;
  final List<TagSearchItem> related;
  final BooruConfigAuth auth;
  final Future<List<Rule34VideoSuggestion>> Function(
    Rule34VideoTermKind,
    String,
    CancelToken,
  )
  suggest;

  @override
  State<_EntityFilterPicker> createState() => _EntityFilterPickerState();
}

class _EntityFilterPickerState extends State<_EntityFilterPicker> {
  late final _terms = List<TagSearchItem>.of(widget.initial.terms);
  late var _match = widget.initial.match;
  final _query = TextEditingController();
  var _exclude = false;
  List<Rule34VideoSuggestion>? _suggestions;
  var _suggestionsFailed = false;
  Timer? _suggestDelay;
  CancelToken? _suggestToken;

  @override
  void dispose() {
    _suggestDelay?.cancel();
    _suggestToken?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _suggest() {
    _suggestDelay?.cancel();
    _suggestToken?.cancel();
    final query = _query.text.trim();
    final kind = widget.group;
    setState(() {
      _suggestions = null;
      _suggestionsFailed = false;
    });
    if (query.length < 3 || query.length > 60) return;
    _suggestDelay = Timer(const Duration(milliseconds: 300), () async {
      final token = _suggestToken = CancelToken();
      try {
        final results = await widget.suggest(kind, query, token);
        if (mounted && !token.isCancelled) {
          setState(() => _suggestions = results);
        }
      } catch (_) {
        if (mounted && !token.isCancelled) {
          setState(() => _suggestionsFailed = true);
        }
      }
    });
  }

  void _pick(Rule34VideoSuggestion suggestion) {
    final current = {
      for (final item in [...widget.related, ..._terms])
        if (_entityTerm(item) case final term? when term.excluded == _exclude)
          ?term.id,
    };
    bool matches(TagSearchItem item) => _entityTerm(item)?.id == suggestion.id;

    if (current.length >= 20 && !current.contains(suggestion.id)) {
      Kurumi.showErrorToast(context, context.t.rule34video.filter_limit);
      return;
    }
    final token = rule34VideoEntityToken(
      suggestion.kind,
      suggestion.id,
      name: suggestion.name,
    );
    setState(() {
      _terms.removeWhere(matches);
      _terms.add(
        TagSearchItem.fromString(
          '${_exclude ? '-' : ''}$token',
          category: rule34VideoSuggestionCategory(suggestion.kind),
        ),
      );
    });
    _query.clear();
    _suggest();
  }

  @override
  Widget build(BuildContext context) {
    final text = context.t.rule34video;
    final options = context.t.search_options;
    final defaultMatch = widget.group == Rule34VideoTermKind.artist
        ? 'any'
        : 'all';
    final included = _terms.where(
      (item) => _entityTerm(item)?.excluded == false,
    );
    final relatedIncluded = widget.related.where(
      (item) => _entityTerm(item)?.excluded == false,
    );
    final includedIdentities = {
      for (final item in [...included, ...relatedIncluded])
        _entityTerm(item)?.id ?? item.originalTag,
    };
    final canMatch = included.isNotEmpty && includedIdentities.length >= 2;
    return _FilterPickerFrame(
      title: _entityGroupLabel(context, widget.group),
      onDone: () => Navigator.pop(context, (terms: _terms, match: _match)),
      child: ListView(
        shrinkWrap: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          KurumiTextField(
            controller: _query,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: text.find_filter,
            ),
            onChanged: (_) => _suggest(),
          ),
          if (_suggestionsFailed)
            TextButton(
              onPressed: _suggest,
              child: Text(context.t.generic.action.retry),
            ),
          if (_suggestions?.isEmpty ?? false)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(text.no_filter_matches),
            ),
          for (final suggestion
              in _suggestions?.take(12) ?? const <Rule34VideoSuggestion>[])
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              title: Text(suggestion.name),
              onTap: () => _pick(suggestion),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilterChip(
                  label: Text(options.exclude),
                  selected: _exclude,
                  onSelected: (value) => setState(() => _exclude = value),
                ),
              ],
            ),
          ),
          if (_terms.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final item in _terms)
                    CategoryAwareSelectedTagChip(
                      auth: widget.auth,
                      tagSearchItem: item,
                      textScaler: MediaQuery.textScalerOf(context),
                      onTap: () {
                        final term = _entityTerm(item);
                        if (term == null) return;
                        _exclude = term.excluded;
                        _query.text = term.displayName ?? '';
                        _suggest();
                      },
                      onDeleted: () => setState(() => _terms.remove(item)),
                    ),
                ],
              ),
            ),
          if (canMatch && relatedIncluded.isNotEmpty)
            Text(
              text.tags_and_characters,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          if (canMatch)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (value, label) in [
                  ('all', text.match_all),
                  ('any', text.match_any),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: (_match ?? defaultMatch) == value,
                    onSelected: (selected) {
                      if (selected) {
                        setState(
                          () => _match = value == defaultMatch ? null : value,
                        );
                      }
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
