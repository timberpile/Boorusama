import 'package:dio/dio.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../../../errors/types.dart';
import '../../../../http/client/coordination.dart';
import '../../../../navigation/destination_activity.dart';
import '../../../../navigation/destination_profile_scope.dart';
import '../providers/favorites_notifier.dart';
import '../types/favorite_interruption.dart';
import '../types/types.dart';

bool favoriteDestinationActive(BuildContext context) =>
    context.mounted &&
    (context.getInheritedWidgetOfExactType<DestinationScope>()?.active ?? true);

extension FavoriteVerificationLabel on FavoriteVerification {
  String label(BuildContext context) => switch (this) {
    FavoriteVerification.checking => context.t.favorites.checking,
    FavoriteVerification.failed => context.t.favorites.verification_failed,
  };
}

/// A check is a separate user intent. It never continues into a toggle.
Future<void> checkFavoriteStatus(
  FavoritesNotifier notifier,
  int postId,
  bool Function() current,
) async {
  if (!current() || notifier.pendingLookup(postId) != null) return;
  await runWithApiRequestContext(
    ApiRequestContext(
      requestClass: ApiRequestClass.userInitiated,
      canStart: current,
      allowCooldownRetry: false,
    ),
    () => notifier.checkFavorites(
      [postId],
      canApply: current,
      retryWhile: current,
    ),
  );
  if (current() && !notifier.hasStatus(postId)) {
    throw FavoriteActionFailure.statusUnavailable;
  }
}

/// A handled failure or interruption returns null. A completed cleanup
/// interruption still returns the acknowledged action's value.
Future<({T value, bool cleanupInterrupted})?> runFavoriteAction<T>(
  BuildContext context,
  Future<T> Function() action, {
  bool Function()? isCurrent,
}) async {
  final feedbackContext = Scaffold.maybeOf(context)?.context ?? context;
  final foreground = NavigationActivity.captureForeground(context);
  final active = DestinationScope.captureActivity(context);
  bool canShowFeedback() =>
      (active?.call() ?? true) && foreground() && (isCurrent?.call() ?? true);
  FavoriteCompletedWithInterruption? cleanup;
  try {
    final value = await collectFavoriteInterruptions(
      action,
      (e) => cleanup = e,
    );
    if (cleanup != null && feedbackContext.mounted && canShowFeedback()) {
      _showInterruption(feedbackContext, cleanup!.interruption);
    }
    return (value: value, cleanupInterrupted: cleanup != null);
  } on FavoriteActionFailure catch (failure) {
    if (feedbackContext.mounted && canShowFeedback()) {
      showFavoriteActionFailure(feedbackContext, failure);
    }
    return null;
  } on DioException catch (error) {
    if (feedbackContext.mounted && canShowFeedback()) {
      if (isFavoriteRequestInterruption(error)) {
        _showInterruption(feedbackContext, error);
      } else {
        showFavoriteActionFailure(
          feedbackContext,
          FavoriteActionFailure.unconfirmed,
        );
      }
    }
    return null;
  }
}

void showFavoriteActionFailure(
  BuildContext context,
  FavoriteActionFailure failure,
) {
  final update = context.t.favorites.update;
  final message = switch (failure) {
    FavoriteActionFailure.unconfirmed => update.failure,
    FavoriteActionFailure.statusUnavailable =>
      context.t.favorites.status_failed,
    FavoriteActionFailure.websiteLoginRequired => update.website_login_required,
    FavoriteActionFailure.websiteSessionRejected =>
      update.website_session_rejected(action: context.t.auth.relogin),
  };
  Kurumi.showErrorToast(
    context,
    message,
    duration: failure == FavoriteActionFailure.unconfirmed
        ? KurumiDurations.longToast
        : KurumiDurations.shortToast,
  );
}

bool _showInterruption(BuildContext context, DioException error) {
  if (error.type == DioExceptionType.cancel) return true;
  final cooldown = error.error;
  if (cooldown is! ApiCooldownException) return false;
  if (context.mounted) {
    Kurumi.showErrorToast(
      context,
      rateLimitWaitText(context, cooldown.retryAt),
      duration: KurumiDurations.shortToast,
    );
  }
  return true;
}
