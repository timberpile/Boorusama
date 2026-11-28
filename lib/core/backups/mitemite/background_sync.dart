import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';

import 'notifications.dart';
import 'providers.dart';
import 'service.dart';

/// Returns false when stored settings no longer authorize a scheduled job.
Future<bool> runMiteMiteBackgroundSync(
  ProviderContainer container,
  bool Function() current,
) async {
  if (!current()) return true;
  if (!container.read(miteMiteActivationProvider)) return false;
  final service = await container.read(miteMiteServiceProvider.future);
  bool active() =>
      current() &&
      identical(container.read(currentMiteMiteServiceProvider), service);
  if (!active()) return true;
  if (!service.backgroundSyncEnabled) return false;
  if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
    return true;
  }
  service.setForeground(false);
  try {
    await service.synchronize(
      trigger: SyncTrigger.background,
      backgroundCurrent: active,
    );
  } on SyncBackgroundCancelled {
    return !active() || service.backgroundSyncEnabled;
  } finally {
    if (active() && service.backgroundSyncEnabled) {
      await container
          .read(miteMiteNotificationSenderProvider)
          .deliver(
            service: service,
            translations: currentTranslations,
            current: () => active() && service.backgroundSyncEnabled,
            requestPermissionIfNeeded: false,
          );
    }
  }
  return !active() || service.backgroundSyncEnabled;
}
