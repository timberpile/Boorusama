// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

// Project imports:
import '../../../../configs/config/providers.dart';
import '../../../../navigation/destination_activity.dart';
import '../../../../themes/colors/src/colors.dart';
import '../providers/favorites_notifier.dart';
import '../types/types.dart';
import 'favorite_action.dart';

class FavoritePostButton extends StatelessWidget {
  const FavoritePostButton({
    required this.isFaved,
    required this.isAuthorized,
    required this.addFavorite,
    required this.removeFavorite,
    this.isCurrent,
    this.checkStatus,
    this.showUnknownStatus = false,
    this.onLongPress,
    this.tooltip,
    this.enabled = true,
    super.key,
  });

  /// Use the same originating profile and confirmation contract as grid taps.
  factory FavoritePostButton.forPost(
    WidgetRef ref,
    int postId, {
    required bool isAuthorized,
    bool Function()? isCurrentPost,
  }) {
    final auth = ref.watchConfigAuth;
    final profileId = ref.watchConfig.id;
    final params = (auth, postId);
    final check = ref.watch(favoriteVerificationProvider(params));
    final notifier = ref.watch(favoritesProvider(auth).notifier);
    final context = ref.context;
    final unknown =
        isAuthorized &&
        check == null &&
        ref.watch(favoriteWriteBlockProvider(params)) != null;
    bool current() =>
        context.mounted &&
        (isCurrentPost?.call() ?? true) &&
        ref.readConfigAuth == auth &&
        ref.readConfig.id == profileId &&
        ref.read(favoriteVerificationProvider(params)) == null;
    Future<void> change(bool value) async {
      if (ref.read(favoriteWriteBlockProvider(params)) != null) return;
      if (!await notifier.setFavorite(
        postId,
        favorited: value,
        profileId: profileId,
      )) {
        throw FavoriteActionFailure.unconfirmed;
      }
    }

    return FavoritePostButton(
      key: ValueKey((auth.computeHash(), profileId, postId)),
      isFaved: check == null && !unknown
          ? ref.watch(favoriteProvider(params))
          : null,
      isAuthorized: isAuthorized,
      enabled: check == null,
      tooltip:
          check?.label(context) ??
          (unknown ? context.t.favorites.check_status : null),
      isCurrent: current,
      showUnknownStatus: unknown,
      checkStatus: unknown
          ? () {
              final foreground = NavigationActivity.captureForeground(context);
              return checkFavoriteStatus(
                notifier,
                postId,
                () => current() && foreground(),
              );
            }
          : null,
      addFavorite: () => change(true),
      removeFavorite: () => change(false),
    );
  }

  final bool? isFaved;
  final bool isAuthorized;
  final Future<void> Function() addFavorite;
  final Future<void> Function() removeFavorite;
  final bool Function()? isCurrent;
  final Future<void> Function()? checkStatus;
  final VoidCallback? onLongPress;
  final String? tooltip;
  final bool enabled;
  final bool showUnknownStatus;

  VoidCallback? action(BuildContext context) =>
      !enabled || (isFaved == null && checkStatus == null)
      ? null
      : () {
          if (!favoriteDestinationActive(context) ||
              isCurrent?.call() == false) {
            return;
          }
          if (!isAuthorized) {
            Kurumi.showSimpleSnackBar(
              context: context,
              content: Text(context.t.post.detail.login_required_notice),
              duration: KurumiDurations.shortToast,
            );
            return;
          }
          unawaited(
            runFavoriteAction(
              context,
              checkStatus ?? (isFaved! ? removeFavorite : addFavorite),
              isCurrent: isCurrent,
            ),
          );
        };

  @override
  Widget build(BuildContext context) {
    final isFavorited = isFaved ?? false;
    final button = KurumiTooltip(
      message:
          tooltip ??
          (isFavorited
              ? context.t.post.action.unfavorite
              : context.t.post.action.favorite),
      child: IconButton(
        splashRadius: 16,
        onPressed: action(context),
        onLongPress: onLongPress,
        icon: isFaved == null && (!enabled || showUnknownStatus)
            ? const Icon(Icons.help_outline, size: 20)
            : isFavorited
            ? Icon(
                Symbols.favorite,
                fill: 1,
                color:
                    Kurumi.themeOf(context)
                        .extension<BoorusamaColors>()
                        ?.upvoteColor ??
                    Theme.of(context).colorScheme.primary,
                size: 20,
              )
            : const Icon(
                Symbols.favorite,
                size: 20,
              ),
      ),
    );
    return showUnknownStatus ? MergeSemantics(child: button) : button;
  }
}
