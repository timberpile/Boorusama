import 'dart:async';

import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/configs/config/providers.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/configs/manage/providers.dart';
import '../../../core/content/content_access_provider.dart';
import '../../../core/content/content_media_access.dart';
import '../../../core/errors/types.dart';
import '../../../core/navigation/destination_activity.dart';
import '../../../core/posts/details/types.dart';
import '../../../core/posts/details_parts/src/toolbars/customizable_post_toolbar.dart';
import '../../../core/posts/details_parts/src/toolbars/viewer_toolbar_profile_actions.dart';
import '../../../core/posts/details_parts/widgets.dart';
import '../../../core/posts/favorites/widgets.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/posts/votes/types.dart';
import '../../../core/posts/votes/widgets.dart';
import '../../../core/themes/theme/types.dart';
import '../../../core/widgets/adaptive_button_row.dart';
import '../rule34video_repository.dart';
import '../viewer/providers.dart';
import 'actions.dart';
import 'automatic_sign_in.dart';
import 'session.dart';

ViewerToolbarProfileActions rule34VideoViewerToolbarActions(
  Ref ref,
  BooruConfig profile,
) {
  final configured =
      ref.watch(rule34VideoCredentialAccountProvider(profile.id)).valueOrNull !=
      null;
  final common = standardViewerToolbarActions(
    ref,
    profile.auth,
    favorite: false,
  );
  return (
    visibleCount: configured ? 7 : common.visibleCount,
    actions: [
      if (configured) ...const [
        ViewerToolbarAction.favorite,
        ViewerToolbarAction.upvote,
        ViewerToolbarAction.downvote,
      ],
      ...common.actions,
    ],
  );
}

class _PostActions {
  _PostActions(this.profile, this.accountId, this.request, this._canStart);

  final BooruConfig profile;
  final String accountId;
  final Rule34VideoViewerRequest request;
  final bool Function(_PostActions) _canStart;
  bool canStart() => _canStart(this);
  final cancellation = CancelToken();
  final accessSubscriptions = <void Function()>[];
  ProviderSubscription<AsyncValue<Rule34VideoActionState>>? subscription;
  Rule34VideoActions? controller;
  Object? generation;
  Future<Rule34VideoActions?>? connecting;
  var prepared = false;
  var writingFavorite = false;
  var writingVote = false;
  bool? desiredFavorite;
  Rule34VideoVote? desiredVote;
  var favoriteRevision = 0;
  bool? confirmedFavorite;
  Rule34VideoAccountVideoState? confirmedVoteState;

  bool get writing => writingFavorite || writingVote;
  Rule34VideoActionState? get state => subscription?.read().valueOrNull;
  bool get favorite =>
      desiredFavorite ?? state?.favorite ?? confirmedFavorite ?? false;
  Rule34VideoVote get vote =>
      desiredVote ??
      state?.vote ??
      confirmedVoteState?.vote ??
      Rule34VideoVote.none;
  bool get voteUnavailable {
    final confirmed = state?.confirmed ?? confirmedVoteState;
    return confirmed != null && confirmed.vote == null;
  }

  void disconnect() {
    controller?.suspend();
    subscription?.close();
    controller = null;
    subscription = null;
    generation = null;
  }

  void close() {
    cancellation.cancel();
    for (final close in accessSubscriptions) {
      close();
    }
    disconnect();
  }
}

class _ViewerAccountScope extends InheritedNotifier<ChangeNotifier> {
  const _ViewerAccountScope({
    required this.owner,
    required super.notifier,
    required super.child,
  });

  final _Rule34VideoViewerAccountState owner;
}

/// Keeps user-initiated writes bound to the originating post across swipes.
class Rule34VideoViewerAccount extends ConsumerStatefulWidget {
  const Rule34VideoViewerAccount({
    required this.profile,
    required this.post,
    required this.child,
    super.key,
  });

  final BooruConfig profile;
  final Post post;
  final Widget child;

  @override
  ConsumerState<Rule34VideoViewerAccount> createState() =>
      _Rule34VideoViewerAccountState();
}

class _Rule34VideoViewerAccountState
    extends ConsumerState<Rule34VideoViewerAccount>
    with WidgetsBindingObserver {
  final _updates = ValueNotifier(0);
  final _posts = <Rule34VideoViewerRequest, _PostActions>{};
  Rule34VideoViewerRequest? _selected;
  String? _accountId;
  NavigationIntentScope? _intent;
  ModalRoute<dynamic>? _route;
  var _active = false;
  var _ownsPopup = false;
  var _notificationScheduled = false;
  CancelToken? _recoveryToken;
  Future<Rule34VideoSession?>? _recovery;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant Rule34VideoViewerAccount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.profile != oldWidget.profile) _clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _clear();
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clear();
    _updates.dispose();
    super.dispose();
  }

  void _clear() {
    _recoveryToken?.cancel();
    _recoveryToken = null;
    _recovery = null;
    for (final entry in _posts.values) {
      entry.close();
    }
    _posts.clear();
  }

  void _changed() {
    if (_notificationScheduled || !mounted) return;
    _notificationScheduled = true;
    scheduleMicrotask(() {
      _notificationScheduled = false;
      if (mounted) _updates.value++;
    });
  }

  bool get _routeAlive =>
      mounted &&
      (_route?.isActive ?? true) &&
      !(_intent?.notifier?.value ?? false) &&
      (_active || _ownsPopup || _route?.isCurrent == false) &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  bool _canInteract(Rule34VideoViewerRequest request) =>
      _routeAlive && (_active || _ownsPopup) && request == _selected;

  bool _canRun(_PostActions entry) {
    if (!_routeAlive ||
        (!entry.writing && (!_active || entry.request != _selected)) ||
        !identical(_posts[entry.request], entry) ||
        entry.cancellation.isCancelled ||
        ref
                .read(rule34VideoCredentialAccountProvider(entry.profile.id))
                .valueOrNull !=
            entry.accountId ||
        !ref.read(booruConfigProvider).contains(entry.profile)) {
      return false;
    }
    final access = entry.request.access;
    if (access == null) return true;
    return ref.read(contentAccessContextProvider(access))?.config?.auth ==
            entry.profile.auth &&
        ref.read(rule34VideoViewerProvider(entry.request)).failure !=
            Rule34VideoViewerFailure.contentBlocked;
  }

  _PostActions _entry(
    BooruConfig profile,
    String accountId,
    Rule34VideoViewerRequest request,
  ) {
    final entry =
        _posts.remove(request) ??
        _PostActions(profile, accountId, request, _canRun);
    _posts[request] = entry;
    if (_posts.length > 12) {
      for (final old in _posts.values.toList()) {
        if (_posts.length <= 12) break;
        if (old.request != _selected && !old.writing) {
          _posts.remove(old.request)?.close();
        }
      }
    }
    return entry;
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final request = watchRule34VideoViewerRequest(ref, widget.post, profile);
    final account = request == null
        ? null
        : ref
              .watch(rule34VideoCredentialAccountProvider(profile.id))
              .valueOrNull;
    if (_accountId != account || request == null) _clear();
    _accountId = account;
    _intent = context
        .dependOnInheritedWidgetOfExactType<NavigationIntentScope>();
    _route = ModalRoute.of(context);
    final activity = context
        .dependOnInheritedWidgetOfExactType<NavigationActivity>();
    _active = NavigationActivity.of(context) && (_route?.isCurrent ?? true);
    _ownsPopup =
        (_route?.isActive ?? false) &&
        (activity?.selectionChromeActive ?? false);

    final viewer = request == null
        ? null
        : ref.watch(rule34VideoViewerProvider(request));
    final eligible =
        account != null &&
        request != null &&
        rule34VideoAllowsExplicit(profile.search.filter) &&
        watchContentMediaAccess(ref, profile.auth, post: widget.post).allowed &&
        viewer?.failure != Rule34VideoViewerFailure.contentBlocked;
    final previous = _selected;
    _selected = eligible ? request : null;
    if (!_routeAlive) {
      _clear();
    } else {
      if (_posts[previous] case final old?
          when previous != _selected && !old.writing) {
        old.controller?.suspend();
        old.prepared = false;
      }
      if (_selected case final selected?
          when account != null &&
              _active &&
              (selected.access == null || viewer?.presentation != null)) {
        final entry = _entry(profile, account, selected);
        if (!entry.prepared) {
          entry.prepared = true;
          scheduleMicrotask(() {
            if (!_canRun(entry)) {
              entry.prepared = false;
              return;
            }
            unawaited(
              _connect(entry).then((controller) {
                if (controller == null && !_active) entry.prepared = false;
              }),
            );
          });
        }
      }
    }
    return _ViewerAccountScope(
      owner: this,
      notifier: _updates,
      child: widget.child,
    );
  }

  Future<Rule34VideoSession?> _getSession(_PostActions entry) async {
    final provider = rule34VideoSessionProvider(entry.profile.id);
    final loaded = await ref.read(provider.future).onError((_, _) => null);
    if (!_canRun(entry)) return null;
    if (loaded?.accountId == entry.accountId) return loaded;

    final current = _recovery;
    if (current != null) return current;
    if (!entry.writing &&
        ref.read(rule34VideoRecoveryStatusProvider(entry.profile.id)) ==
            Rule34VideoRecoveryStatus.failed) {
      return null;
    }
    final token = _recoveryToken = CancelToken();
    final pending = ref
        .read(provider.notifier)
        .recover(expected: null, token: token)
        .then(
          (ok) => ok && mounted && !token.isCancelled
              ? ref.read(provider).valueOrNull
              : null,
        );
    _recovery = pending;
    try {
      return await pending;
    } finally {
      if (identical(_recoveryToken, token)) {
        _recoveryToken = null;
        _recovery = null;
      }
    }
  }

  Future<bool> _verifyContent(_PostActions entry) async {
    final request = entry.request;
    if (request.access == null) return true;
    final provider = rule34VideoViewerProvider(request);
    final snapshot = ref.read(provider);
    if (snapshot.presentation != null) return true;
    if (!entry.writing || snapshot.failure != null) return false;

    final done = Completer<bool>();
    final preparation = Object();
    final viewer = ref.read(provider.notifier);
    final subscription = ref.listenManual(provider, (_, next) {
      if (done.isCompleted) return;
      if (next.presentation != null || next.failure != null) {
        done.complete(next.presentation != null);
      }
    });
    try {
      viewer.prepare(preparation);
      return await Future.any([
        done.future,
        entry.cancellation.whenCancel.then((_) => false),
      ]);
    } finally {
      viewer.stopPreparing(preparation);
      subscription.close();
    }
  }

  Future<Rule34VideoActions?> _connect(_PostActions entry) =>
      entry.connecting ??= _open(entry)
          .whenComplete(() => entry.connecting = null);

  void _watchAccess(_PostActions entry) {
    final access = entry.request.access;
    if (access == null || entry.accessSubscriptions.isNotEmpty) return;
    void revoke() {
      if (identical(_posts[entry.request], entry)) {
        _posts.remove(entry.request)?.close();
        _changed();
      }
    }

    final context = ref.listenManual(contentAccessContextProvider(access), (
      _,
      next,
    ) {
      if (next?.config?.auth != entry.profile.auth) revoke();
    });
    final detail = ref.listenManual(rule34VideoViewerProvider(entry.request), (
      _,
      next,
    ) {
      if (next.failure == Rule34VideoViewerFailure.contentBlocked) revoke();
    });
    entry.accessSubscriptions.addAll([context.close, detail.close]);
  }

  Future<Rule34VideoActions?> _open(_PostActions entry) async {
    try {
      _watchAccess(entry);
      if (!await _verifyContent(entry) || !_canRun(entry)) return null;
      final session = await _getSession(entry);
      if (session?.accountId != entry.accountId || !_canRun(entry)) return null;
      final generation = session!.generation;
      final provider = rule34VideoActionsProvider(
        Rule34VideoActionTarget(
          profile: entry.profile,
          generation: generation,
          postId: entry.request.id,
          path: entry.request.path,
          viewer: entry.request.viewer,
          viewerRequest: entry.request,
          canStart: entry.canStart,
        ),
      );
      if (!identical(entry.generation, generation)) {
        entry.disconnect();
        entry.generation = generation;
        entry.subscription = ref.listenManual(provider, (_, next) {
          final confirmed = next.valueOrNull?.confirmed;
          entry.confirmedFavorite =
              confirmed?.favorite ?? entry.confirmedFavorite;
          if (confirmed != null) entry.confirmedVoteState = confirmed;
          _changed();
        }, fireImmediately: true);
        entry.controller = ref.read(provider.notifier);
      }
      final controller = entry.controller!;
      await ref.read(provider.future);
      if (!_canRun(entry)) return null;
      if (controller.suspended) {
        await controller.resume(canStart: () => _canRun(entry));
      }
      return controller;
    } catch (_) {
      return null;
    }
  }

  void _retire(_PostActions entry) {
    if (!entry.writing && _selected != entry.request) {
      entry.controller?.suspend();
      entry.prepared = false;
    }
    _changed();
  }

  Rule34VideoActionResult _unavailable(_PostActions entry) => (
    outcome:
        ref.read(rule34VideoSessionProvider(entry.profile.id)).valueOrNull ==
            null
        ? Rule34VideoActionOutcome.sessionExpired
        : Rule34VideoActionOutcome.unavailable,
    retryAt: null,
  );

  Future<void> favorite(Rule34VideoViewerRequest request) async {
    final account = _accountId;
    if (account == null || !_canInteract(request)) return;
    final entry = _entry(widget.profile, account, request);
    entry.desiredFavorite = !entry.favorite;
    entry.favoriteRevision++;
    _changed();
    if (entry.writingFavorite) return;
    entry.writingFavorite = true;
    try {
      while (_canRun(entry) && entry.desiredFavorite != null) {
        final revision = entry.favoriteRevision;
        final desired = entry.desiredFavorite!;
        final controller = await _connect(entry);
        if (!_canRun(entry)) return;
        Rule34VideoActionResult result;
        if (controller == null) {
          result = _unavailable(entry);
        } else {
          final current = entry.state;
          if (current?.pendingFavorite != null ||
              current?.confirmed?.favorite == null) {
            await controller.refresh();
          }
          if (!_canRun(entry)) return;
          if (entry.favoriteRevision != revision) continue;
          final verified = entry.state;
          result = switch (verified) {
            Rule34VideoActionState(pendingFavorite: final bool _) => (
              outcome: Rule34VideoActionOutcome.unconfirmed,
              retryAt: null,
            ),
            Rule34VideoActionState(
              confirmed: Rule34VideoAccountVideoState(
                favorite: final bool known,
              ),
            ) =>
              known == desired
                  ? (outcome: Rule34VideoActionOutcome.success, retryAt: null)
                  : await controller.setFavorite(desired),
            _ => _unavailable(entry),
          };
        }
        if (!_canRun(entry)) return;
        if (entry.favoriteRevision != revision) continue;
        entry.desiredFavorite = null;
        _showFailure(entry, result, voting: false);
      }
    } finally {
      entry.writingFavorite = false;
      entry.desiredFavorite = null;
      _retire(entry);
    }
  }

  Future<void> vote(
    Rule34VideoViewerRequest request,
    Rule34VideoVote value,
  ) async {
    final account = _accountId;
    if (account == null || !_canInteract(request)) return;
    final entry = _entry(widget.profile, account, request);
    if (entry.writingVote ||
        entry.voteUnavailable ||
        (entry.vote != Rule34VideoVote.none &&
            entry.state?.pendingVote != value)) {
      return;
    }
    entry.writingVote = true;
    entry.desiredVote = value;
    _changed();
    try {
      final controller = await _connect(entry);
      if (!_canRun(entry)) return;
      Rule34VideoActionResult result;
      if (controller == null) {
        result = _unavailable(entry);
      } else if (entry.state?.pendingVote != null) {
        result = await controller.refresh();
      } else {
        if (entry.state?.confirmed == null) await controller.refresh();
        if (!_canRun(entry)) return;
        result = switch (entry.state?.confirmed?.vote) {
          Rule34VideoVote.none => await controller.setVote(value),
          final voted? => (
            outcome: voted == value
                ? Rule34VideoActionOutcome.success
                : Rule34VideoActionOutcome.rejected,
            retryAt: null,
          ),
          null => _unavailable(entry),
        };
      }
      if (_canRun(entry)) _showFailure(entry, result, voting: true);
    } finally {
      entry.desiredVote = null;
      entry.writingVote = false;
      _retire(entry);
    }
  }

  void _showFailure(
    _PostActions entry,
    Rule34VideoActionResult result, {
    required bool voting,
  }) {
    if (!_routeAlive) return;
    final outcome = result.outcome;
    if (outcome == Rule34VideoActionOutcome.success ||
        outcome == Rule34VideoActionOutcome.ignored &&
            ref
                    .read(rule34VideoSessionProvider(entry.profile.id))
                    .valueOrNull !=
                null) {
      return;
    }
    final t = context.t;
    final auth = t.booru.authentication.rule34video;
    final message = switch (outcome) {
      Rule34VideoActionOutcome.sessionExpired ||
      Rule34VideoActionOutcome.ignored => auth.failed,
      Rule34VideoActionOutcome.rejected => t.post.action.remote_action_rejected,
      Rule34VideoActionOutcome.unavailable =>
        t.post.action.remote_action_unavailable,
      Rule34VideoActionOutcome.unconfirmed => auth.action_unconfirmed,
      Rule34VideoActionOutcome.cooldown => rateLimitWaitText(
        context,
        result.retryAt!,
      ),
      _ => voting ? t.post.action.vote_failed : t.favorites.update.failure,
    };
    Kurumi.showErrorToast(
      context,
      message,
      duration: KurumiDurations.longToast,
    );
  }
}

class Rule34VideoActionToolbar extends ConsumerWidget {
  const Rule34VideoActionToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);
    final profile = ref.watchConfig;
    final request = watchRule34VideoViewerRequest(ref, post, profile);
    final account = ref.watch(rule34VideoCredentialAccountProvider(profile.id));
    if (account.isLoading && !account.hasValue) {
      return const SliverToBoxAdapter(child: SizedBox(height: 48));
    }
    if (request == null ||
        account.valueOrNull == null ||
        !rule34VideoAllowsExplicit(profile.search.filter) ||
        !watchContentMediaAccess(ref, profile.auth, post: post).allowed ||
        ref.watch(rule34VideoViewerProvider(request)).failure ==
            Rule34VideoViewerFailure.contentBlocked) {
      return SliverToBoxAdapter(
        child: DefaultPostActionToolbar<Post>(post: post, forceHideFav: true),
      );
    }
    final owner = context
        .dependOnInheritedWidgetOfExactType<_ViewerAccountScope>()
        ?.owner;
    final entry = owner?._posts[request];
    final vote = entry?.vote ?? Rule34VideoVote.none;
    final voteState = switch (vote) {
      Rule34VideoVote.up => VoteState.upvoted,
      Rule34VideoVote.down => VoteState.downvoted,
      Rule34VideoVote.none => VoteState.unvote,
    };

    ViewerToolbarButtonData voteButton(Rule34VideoVote value) {
      final up = value == Rule34VideoVote.up;
      final selected = vote == value;
      final pending = entry?.state?.pendingVote == value;
      final label = pending
          ? context.t.post.action.vote_pending
          : up
          ? context.t.post.action.like
          : context.t.post.action.dislike;
      final enabled =
          entry?.writingVote != true &&
          entry?.voteUnavailable != true &&
          (vote == Rule34VideoVote.none || pending);
      void tap() => unawaited(owner?.vote(request, value));

      Widget button({required bool menuItem, required VoidCallback? onTap}) =>
          up
          ? UpvotePostButton(
              voteState: voteState,
              onUpvote: onTap,
              onRemoveUpvote: pending ? onTap : null,
              label: label,
              menuItem: menuItem,
            )
          : DownvotePostButton(
              voteState: voteState,
              onDownvote: onTap,
              onRemoveDownvote: pending ? onTap : null,
              label: label,
              menuItem: menuItem,
            );

      return ViewerToolbarButtonData(
        action: up ? ViewerToolbarAction.upvote : ViewerToolbarAction.downvote,
        required:
            PostActionToolbarScope.maybeOf(context)?.groupBookmarkButton ==
            null,
        title: label,
        icon: Icon(
          up ? Symbols.arrow_upward : Symbols.arrow_downward,
          color: selected
              ? (up ? context.colors.upvoteColor : context.colors.downvoteColor)
              : null,
        ),
        onTap: enabled ? tap : null,
        enabled: enabled,
        widget: Semantics(
          toggled: selected,
          child: button(menuItem: false, onTap: enabled ? tap : null),
        ),
        menuBuilder: (_, close) => button(
          menuItem: true,
          onTap: enabled
              ? () {
                  tap();
                  close();
                }
              : null,
        ),
      );
    }

    Future<void> favoriteAction() async {
      await owner?.favorite(request);
    }

    Widget toolbar(BuildContext context, List<ButtonData> groupActions) =>
        SimplePostActionToolbar<Post>(
          post: post,
          maxVisibleButtons: 7,
          pinMediaActions: false,
          onStartSlideshow: PostDetailsPageViewScope.of(context).startSlideshow,
          favoriteButton: FavoritePostButton(
            isFaved: entry?.favorite ?? false,
            isAuthorized: true,
            isCurrent: () => owner?._canInteract(request) ?? false,
            addFavorite: favoriteAction,
            removeFavorite: favoriteAction,
          ),
          favoriteActions: groupActions,
          voteActions: [
            voteButton(Rule34VideoVote.up),
            voteButton(Rule34VideoVote.down),
          ],
        );
    final group = PostActionToolbarScope.maybeOf(context)
        ?.buildGroupFavoriteActions;
    return SliverToBoxAdapter(
      child: group?.call(toolbar) ?? toolbar(context, const []),
    );
  }
}
