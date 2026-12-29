import '../../../../content/content_access_provider.dart';
import '../../../../content/content_access.dart';
import '../../../../blacklists/session.dart';

import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../foundation/loggers.dart';
import '../../../../blacklists/providers.dart';
import '../../../../bookmarks/providers.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../configs/config/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../settings/providers.dart';
import '../../../post/types.dart';
import '../../../filter/src/providers/original_gif_timing.dart';
import '../../../filter/src/types/post_media_filter.dart';
import '../../../filter/src/widgets/media_filter_view.dart';
import '../types/page_mode.dart';
import 'post_duplicate_checker.dart';
import 'post_grid_controller.dart';

typedef PostScopeReader = R Function<R>(ProviderListenable<R> provider);

/// Shares the same filter policy for mounted and prepared grid controllers.
PostGridController<T> createScopedPostGridController<T extends Post>({
  required PostScopeReader read,
  required BooruConfigFilter Function() filter,
  BooruConfigAuth Function()? auth,
  required PostGridFetcher<T> fetcher,
  required PageMode pageMode,
  required bool Function() mounted,
  DuplicateCheckMode duplicateCheckMode = DuplicateCheckMode.id,
  Object? Function(T)? duplicateIdentity,
  int? initialPage,
  bool forcedPageMode = false,
  VoidCallback? onRefresh,
  List<Object> Function(List<T>)? selectionKeysBuilder,
  bool Function()? hasUnresolvedMembers,
  Map<String, bool> initialFilterSelection = const {},
  bool retainItemsOnContinuationError = false,
  bool retainItemsOnRefresh = false,
  bool cancelRefreshRequests = false,
  Future<Set<String>> Function()? requiredBlacklistedTags,
}) => PostGridController<T>(
  fetcher: fetcher,
  readGifTiming: (post) =>
      readOriginalGifTiming(read, post, activeConfig: auth?.call()),
  duplicateTracker: PostDuplicateTracker<T>(
    mode: duplicateCheckMode,
    identityExtractor: duplicateIdentity,
  ),
  blacklistedTagsFetcher: () => mounted()
      ? requiredBlacklistedTags?.call() ??
            read(blacklistTagsProvider(filter()).future)
      : Future.value({}),
  requiredBlacklistedTags: requiredBlacklistedTags,
  pageMode: pageMode,
  blacklistedUrlsFetcher: () async {
    try {
      if (!read(settingsProvider).bookmarkFilterType.shouldFilterBookmarks) {
        return const {};
      }
      final bookmarks = await read(bookmarkProvider.future);
      return bookmarks.items.map((bookmark) => bookmark.originalUrl).toSet();
    } catch (_) {
      return const {};
    }
  },
  mountedChecker: mounted,
  forcedPageMode: forcedPageMode,
  initialPage: initialPage,
  onRefresh: onRefresh,
  selectionKeysBuilder: selectionKeysBuilder,
  hasUnresolvedMembers: hasUnresolvedMembers,
  onError: (message) => read(loggerProvider).error('Posts', message),
  initialFilterSelection: initialFilterSelection,
  retainItemsOnContinuationError: retainItemsOnContinuationError,
  retainItemsOnRefresh: retainItemsOnRefresh,
  cancelRefreshRequests: cancelRefreshRequests,
);

class PostScope<T extends Post> extends ConsumerStatefulWidget {
  const PostScope({
    required this.fetcher,
    required this.builder,
    super.key,
    this.duplicateCheckMode = DuplicateCheckMode.id,
    this.pageMode,
    this.cancelRefreshRequests = false,
    this.retainItemsOnRefresh = false,
    this.mandatoryTags = const {},
    this.requiredBlacklist,
    this.onBlacklistRetry,
    this.nativeMediaQuery,
    this.initialPage,
    this.duplicateIdentity,
    this.onRefresh,
    this.selectionKeysBuilder,
  });

  final PostGridFetcher<T> fetcher;
  final Widget Function(
    BuildContext context,
    PostGridController<T> controller,
  )
  builder;
  final Object? Function(T item)? duplicateIdentity;
  final VoidCallback? onRefresh;
  final List<Object> Function(List<T>)? selectionKeysBuilder;
  final PageMode? pageMode;
  final bool cancelRefreshRequests;
  final bool retainItemsOnRefresh;
  final Set<String> mandatoryTags;
  final AutoDisposeFutureProvider<Set<String>>? requiredBlacklist;

  /// Starts explicit recovery and returns the owning destination's guard.
  final bool Function() Function()? onBlacklistRetry;

  /// Identity of a server-side media query that can change within this scope.
  final String? nativeMediaQuery;
  final int? initialPage;
  final DuplicateCheckMode duplicateCheckMode;

  static Widget borrow<T extends Post>({
    required PostGridController<T> controller,
    required WidgetBuilder builder,
  }) => _PostScope<T>(
    controller: controller,
    child: Builder(builder: builder),
  );

  static PostGridController<T>? maybeOf<T extends Post>(BuildContext context) {
    final inherited = context
        .dependOnInheritedWidgetOfExactType<_PostScope<T>>();

    return inherited?.controller;
  }

  static PostGridController<T> of<T extends Post>(BuildContext context) {
    final inherited = context
        .dependOnInheritedWidgetOfExactType<_PostScope<T>>();

    if (inherited == null) {
      throw Exception('No PostScope found in the widget tree');
    }

    return inherited.controller;
  }

  @override
  ConsumerState<PostScope<T>> createState() => _PostScopeState();
}

class _PostScopeState<T extends Post> extends ConsumerState<PostScope<T>> {
  late final PostGridController<T> _controller;
  late PostGridFetcher<T> _queryFetcher;

  @override
  void initState() {
    super.initState();

    _queryFetcher = widget.fetcher;
    final requiredBlacklist = widget.requiredBlacklist;
    bool Function()? retryIsCurrent;
    _controller = createScopedPostGridController<T>(
      read: ref.read,
      filter: () => ref.readConfigFilter,
      auth: () => ref.readConfigAuth,
      fetcher: widget.nativeMediaQuery != null
          ? (page) => _queryFetcher(page)
          : widget.cancelRefreshRequests
          ? (page) => widget.fetcher(page)
          : widget.fetcher,
      cancelRefreshRequests: widget.cancelRefreshRequests,
      retainItemsOnRefresh: widget.retainItemsOnRefresh,
      requiredBlacklistedTags: requiredBlacklist == null
          ? null
          : () async {
              final current = retryIsCurrent;
              retryIsCurrent = null;
              final tags = await ref.read(requiredBlacklist.future);
              if (current != null && !current()) {
                throw const FormatException('Filter check interrupted');
              }
              return tags;
            },
      duplicateIdentity: widget.duplicateIdentity,
      duplicateCheckMode: widget.duplicateCheckMode,
      pageMode:
          widget.pageMode ??
          ref.read(
            imageListingSettingsProvider.select((value) => value.pageMode),
          ),
      mounted: () => mounted,
      forcedPageMode: widget.pageMode != null,
      initialPage: widget.initialPage,
      onRefresh: requiredBlacklist == null
          ? widget.onRefresh
          : () {
              // The grid also refreshes on mount. Only an explicit retry of a
              // failed page should replace a settled account failure.
              retryIsCurrent =
                  _controller.errors.value is BlacklistVerificationError
                  ? widget.onBlacklistRetry?.call()
                  : null;
              widget.onRefresh?.call();
            },
      selectionKeysBuilder: widget.selectionKeysBuilder,
      retainItemsOnContinuationError:
          ref.readConfigAuth.booruType == BooruType.rule34video,
    );
  }

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _applyMediaFilter(
      context,
      _controller,
      () => mounted,
      retainNativeProjection: widget.nativeMediaQuery != null,
    );
  }

  @override
  void didUpdateWidget(PostScope<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final query = widget.nativeMediaQuery;
    if (query == null || query == oldWidget.nativeMediaQuery) return;
    final scope = MediaFilterScope.maybeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || query != widget.nativeMediaQuery) return;
      _queryFetcher = widget.fetcher;
      unawaited(
        _controller.replaceQuery(
          filter: scope?.localFilter ?? const PostMediaFilter(),
          retainedFilter: scope?.filter ?? const PostMediaFilter(),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(
        imageListingSettingsProvider.select((value) => value.pageMode),
        (previous, next) {
          if (widget.pageMode != null) return; // Skip if pageMode is forced
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _controller.setPageMode(next);
          });
        },
      )
      ..listen(
        widget.requiredBlacklist ??
            blacklistTagsProvider(ref.watchConfigFilter),
        (previous, next) {
          if (previous != next) {
            next.when(
              data: (tags) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  _controller.setBlacklistedTags(tags);
                });
              },
              error: (error, st) {},
              loading: () {},
            );
          }
        },
      );

    final profile = ref.watchConfig;
    final key = ref.watch(contentProfileAccessProvider(profile.id))?.key;
    bindGridBlacklist(
      ref,
      _controller,
      profile,
      key,
      () => mounted,
      mandatoryTags: widget.mandatoryTags,
    );
    return _PostScope<T>(
      controller: _controller,
      child: widget.builder(context, _controller),
    );
  }
}

class RawPostScope<T extends Post> extends ConsumerStatefulWidget {
  const RawPostScope({
    required this.fetcher,
    required this.builder,
    required this.onError,
    super.key,
    this.duplicateCheckMode = DuplicateCheckMode.id,
    this.duplicateIdentity,
  });

  final PostGridFetcher<T> fetcher;
  final Widget Function(
    BuildContext context,
    PostGridController<T> controller,
  )
  builder;

  final DuplicateCheckMode duplicateCheckMode;
  final Object? Function(T item)? duplicateIdentity;
  final void Function(String message) onError;

  @override
  ConsumerState<RawPostScope<T>> createState() => _RawPostScopeState();
}

class _RawPostScopeState<T extends Post>
    extends ConsumerState<RawPostScope<T>> {
  late final _controller = PostGridController<T>(
    fetcher: widget.fetcher,
    readGifTiming: (post) => readOriginalGifTiming(ref.read, post),
    duplicateTracker: PostDuplicateTracker<T>(
      mode: widget.duplicateCheckMode,
      identityExtractor: widget.duplicateIdentity,
    ),
    blacklistedTagsFetcher: () async => {},
    pageMode: ref.read(
      imageListingSettingsProvider.select((value) => value.pageMode),
    ),
    mountedChecker: () => mounted,
    onError: widget.onError,
  );

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _applyMediaFilter(context, _controller, () => mounted);
  }

  @override
  Widget build(BuildContext context) {
    return _PostScope<T>(
      controller: _controller,
      child: widget.builder(context, _controller),
    );
  }
}

void _applyMediaFilter(
  BuildContext context,
  PostGridController<Post> controller,
  bool Function() mounted, {
  bool retainNativeProjection = false,
}) {
  final scope = MediaFilterScope.maybeOf(context);
  if (scope == null && !controller.hasLocalMediaFilter) return;
  final filter = scope?.localFilter ?? const PostMediaFilter();
  final retainedFilter = retainNativeProjection ? scope?.filter : null;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted()) {
      controller.setMediaFilter(filter, retainedFilter: retainedFilter);
    }
  });
}

class _PostScope<T extends Post> extends InheritedWidget {
  const _PostScope({
    required this.controller,
    required super.child,
    super.key,
  });
  final PostGridController<T> controller;

  @override
  bool updateShouldNotify(_PostScope oldWidget) {
    return controller != oldWidget.controller;
  }
}

void bindGridBlacklist(
  WidgetRef ref,
  PostGridController<Post> controller,
  BooruConfig config,
  ContentAccessKey? key,
  bool Function() current, {
  Set<String> mandatoryTags = const {},
}) {
  final context = ref.context;
  final session = ref.watch(blacklistSessionProvider);
  final selection = session[key] ?? const DisplayExceptions();
  final origins = ref.watch(blacklistTagEntriesProvider(config.filter));
  final entries = origins.asData?.value;
  final tags =
      ref.watch(blacklistTagsProvider(config.filter)).asData?.value ??
      const <String>{};
  final keys = tags.map(blacklistRuleKey).toSet();
  final locked = <String>{
    ...mandatoryTags,
    ...effectiveBlacklistTags(keys, entries ?? const {}, keys),
    for (final entry in entries ?? const <BlacklistedTagEntry>[])
      if (entry.source == BlacklistSource.mandatory)
        blacklistRuleKey(entry.tag),
  };
  controller.resetSession = ref.read(blacklistSessionProvider.notifier).reset;
  controller.applyDisabledRules = (proposed) {
    if (!current() ||
        key == null ||
        entries == null ||
        origins.isLoading ||
        !identical(
          ref.read(blacklistTagEntriesProvider(config.filter)),
          origins,
        ) ||
        ref.read(contentAccessContextProvider(key)) == null) {
      return const {};
    }
    final allowed = proposed
        .difference(mandatoryTags)
        .difference(
          effectiveBlacklistTags(proposed, entries, proposed),
        );
    final store = ref.read(blacklistSessionProvider.notifier);
    final removed = selection.paused
        .difference(allowed)
        .intersection(controller.activeFilters.value.keys.toSet());
    if (removed.isNotEmpty) store.pause(key, removed, false);
    if (allowed.isNotEmpty) store.pause(key, allowed, true);
    return allowed;
  };
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted ||
        !identical(ref.read(blacklistSessionProvider), session)) {
      return;
    }
    controller.synchronizeSession(
      key,
      origins.isLoading || entries == null
          ? const DisplayExceptions()
          : selection,
      locked,
      session.isNotEmpty,
    );
  });
}
