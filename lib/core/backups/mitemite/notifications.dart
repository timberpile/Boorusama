import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';

import '../../downloads/background/providers.dart';
import '../../downloads/background/notification.dart';
import 'notification_intent.dart';
import 'notification_delivery.dart';
import 'notification_copy.dart';
import 'notification_outbox.dart';
import 'protocol.dart';
import 'service.dart';

final miteMiteNotificationSenderProvider = Provider<MiteMiteNotificationSender>(
  (ref) => MiteMiteNotificationSender(ref.watch(downloadNotificationsProvider)),
);

/// Shared outbox delivery for foreground scans and the Android daily worker.
final class MiteMiteNotificationSender {
  MiteMiteNotificationSender(this._notifications);

  final DownloadNotifications _notifications;
  final _delivery = SyncNotificationDelivery();

  Future<void> deliver({
    required MiteMiteService service,
    required Translations translations,
    required bool Function() current,
    bool requestPermissionIfNeeded = true,
  }) => _delivery.deliver(
    events: service.events,
    enabled: () => service.discoveryNotifications,
    current: () =>
        current() && service.enabled && !service.busy && !service.isReconciling,
    requestPermission: _notifications.requestDeviceNotificationPermission,
    requestPermissionIfNeeded: requestPermissionIfNeeded,
    allowed: (notice) =>
        notice.kind == SyncNoticeKind.device ||
        notice.items.every((item) {
          final key = service.gate.approvedKey(item.publisher);
          return key != null && syncDigest(key) == item.fingerprint;
        }),
    show: (notice) {
      final copy = syncNotificationCopy(translations, notice);
      return _notifications.showMiteMiteNotification(
        id: syncNoticeId(notice),
        tag: syncNoticeTag(notice),
        title: copy.title,
        body: copy.body,
        intent: syncNotificationIntent(notice),
        channelName: translations.mitemite.title,
        channelDescription: translations.mitemite.notifications_description,
      );
    },
  );
}
