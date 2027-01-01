// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';

// Project imports:
import '../../../../configs/auth/types.dart';
import '../../../../configs/config/providers.dart';
import '../../../../../foundation/loggers/providers.dart';
import '../../../../navigation/destination_activity.dart';
import '../data/favorite_update_log.dart';
import '../providers/favorites_notifier.dart';
import '../types/types.dart';
import 'favorite_action.dart';

extension FavX on WidgetRef {
  void toggleFavorite(int postId) {
    if (!favoriteDestinationActive(context)) return;
    final config = readConfigAuth;
    final profileId = readConfig.id;
    final feedback = context;
    final foreground = NavigationActivity.captureForeground(feedback);
    bool isCurrent() =>
        favoriteDestinationActive(feedback) &&
        foreground() &&
        readConfigAuth == config &&
        readConfig.id == profileId;

    if (read(favoriteVerificationProvider((config, postId)))
        case final check?) {
      Kurumi.showErrorToast(feedback, check.label(feedback));
      return;
    }
    if (read(favoriteNeedsWebsiteLoginProvider(config))) {
      showFavoriteActionFailure(
        feedback,
        FavoriteActionFailure.websiteLoginRequired,
      );
      return;
    }
    guardLogin(this, () async {
      if (!isCurrent() ||
          read(favoriteVerificationProvider((config, postId))) != null) {
        return;
      }
      final notifier = read(favoritesProvider(config).notifier);
      if (read(favoriteWriteBlockProvider((config, postId))) != null) {
        await runFavoriteAction(
          feedback,
          () => checkFavoriteStatus(
            notifier,
            postId,
            () =>
                isCurrent() &&
                read(favoriteVerificationProvider((config, postId))) == null,
          ),
          isCurrent: isCurrent,
        );
        return;
      }
      final isFaved = read(favoriteProvider((config, postId)));
      final logger = read(loggerProvider);
      try {
        final result = await runFavoriteAction(
          feedback,
          () => confirmFavoriteUpdate(
            logger,
            () => notifier.setFavorite(
              postId,
              favorited: !isFaved,
              profileId: profileId,
            ),
          ),
          isCurrent: isCurrent,
        );
        if (result == null || result.cleanupInterrupted) return;
      } catch (_) {
        if (feedback.mounted && isCurrent()) {
          showFavoriteActionFailure(
            feedback,
            FavoriteActionFailure.unconfirmed,
          );
        }
        return;
      }
      if (!feedback.mounted || !isCurrent()) return;
      final update = feedback.t.favorites.update;
      showSuccessSnackBar(feedback, isFaved ? update.removed : update.added);
    });
  }
}
