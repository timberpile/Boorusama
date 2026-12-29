// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../core/configs/config/providers.dart';
import '../../../../../core/navigation/destination_activity.dart';
import '../../../../../core/navigation/destination_profile_scope.dart';
import '../../../../../core/posts/favorites/providers.dart';
import '../../../../../core/posts/favorites/widgets.dart';
import '../../../../../core/posts/favorites/src/widgets/favorite_action.dart';
import '../../../../../core/posts/post/types.dart';
import '../../../../../core/posts/post/src/widgets/thumbnail_overlay.dart';
import '../../../../../core/themes/theme/types.dart';
import '../../../../../foundation/loggers.dart';
import '../../../users/user/providers.dart';

class DanbooruQuickFavoriteButton extends ConsumerWidget {
  const DanbooruQuickFavoriteButton({
    required this.post,
    required this.isBanned,
    super.key,
  });

  final Post post;
  final bool isBanned;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfigAuth;
    if (isBanned || !ref.watch(canFavoriteProvider(config))) {
      return const SizedBox.shrink();
    }

    final status = ref.watch(favoriteStatusProvider((config, post.id)));
    // A verified value mounts a fresh heart. Receiving an existing favorite
    // must not replay the animation for a user's successful tap.
    if (status == null) {
      return _UnknownFavorite(
        key: ValueKey((config.computeHash(), ref.watchConfig.id, post.id)),
        postId: post.id,
      );
    }
    return Semantics(
      // Kurumi exposes the confirmed toggled state, even during a mutation.
      label: context.t.post.action.favorite,
      child: DefaultQuickFavoriteButton(post: post),
    );
  }
}

class _UnknownFavorite extends ConsumerStatefulWidget {
  const _UnknownFavorite({required this.postId, required super.key});

  final int postId;

  @override
  ConsumerState<_UnknownFavorite> createState() => _UnknownFavoriteState();
}

class _UnknownFavoriteState extends ConsumerState<_UnknownFavorite> {
  var _checking = false;
  var _activityRevision = 0;
  var _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active =
        (DestinationScope.maybeOf(context)?.active ?? true) &&
        NavigationActivity.of(context);
    // A retained page may become active again before the response arrives.
    if (!_active) _activityRevision++;
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watchConfigAuth;
    final account = danbooruCurrentUserProvider(auth);
    // Only the first passive read belongs to every heart. An explicit retry
    // keeps the other unknown hearts usable (they can join the same read).
    final state = ref.exists(account) ? ref.watch(account) : null;
    final waitingForAccount =
        state != null && state.isLoading && !state.hasValue && !state.hasError;
    final notifier = ref.watch(favoritesProvider(auth).notifier);
    return FutureBuilder<void>(
      future: notifier.pendingLookup(widget.postId),
      builder: (context, snapshot) {
        final waiting =
            waitingForAccount ||
            _checking ||
            snapshot.connectionState == ConnectionState.waiting;
        final label = waiting
            ? context.t.favorites.checking_status
            : context.t.favorites.check_status;
        return SizedBox.square(
          dimension: ThumbnailOverlayDimensions.favoriteTouchTarget,
          child: Tooltip(
            message: label,
            excludeFromSemantics: true,
            triggerMode: waiting
                ? TooltipTriggerMode.tap
                : TooltipTriggerMode.longPress,
            child: IconButton(
              alignment: Alignment.bottomRight,
              padding: const EdgeInsets.all(
                ThumbnailOverlayDimensions.favoritePadding,
              ),
              onPressed: waiting ? null : _check,
              icon: Icon(
                waiting ? Icons.hourglass_empty : Icons.help_outline,
                semanticLabel: label,
                size: ThumbnailOverlayDimensions.favoriteIcon,
                color: context.extendedColorScheme.onSurfaceContainerOverlay,
                shadows: const [mediaOverlayIconShadow],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _check() async {
    if (_checking || !_active) return;
    final foreground = NavigationActivity.captureForeground(context);
    if (!foreground()) return;
    final revision = _activityRevision;
    final auth = ref.readConfigAuth;
    final profileId = ref.readConfig.id;
    final id = widget.postId;
    bool current() =>
        mounted &&
        _active &&
        foreground() &&
        revision == _activityRevision &&
        ref.readConfig.id == profileId &&
        ref.readConfigAuth == auth;
    setState(() => _checking = true);
    try {
      final result = await runFavoriteAction(
        context,
        () async {
          final user = await ref
              .read(danbooruRetryCurrentUserProvider(auth))()
              .onError((_, _) => null);
          if (user == null || !current()) return;
          await ref
              .read(favoritesProvider(auth).notifier)
              .checkFavorites(
                [id],
                canApply: current,
                retryWhile: current,
              );
        },
        isCurrent: current,
      );
      if (result != null &&
          mounted &&
          current() &&
          ref.read(favoriteStatusProvider((auth, id))) == null) {
        ref
            .read(loggerProvider)
            .warn('Danbooru Browse', 'Favorite status check failed');
        Kurumi.showErrorToast(
          context,
          context.t.favorites.status_failed,
          duration: KurumiDurations.shortToast,
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }
}
