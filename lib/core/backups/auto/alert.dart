import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';

import '../../../foundation/data_mutation_coordinator.dart';
import '../../../foundation/loggers.dart';
import '../../downloads/background/providers.dart';
import 'failure.dart';

final autoBackupAlertStoreProvider = Provider<AutoBackupAlertStore?>(
  (_) => null,
);

final autoBackupAlertProvider =
    NotifierProvider<AutoBackupAlertNotifier, AutoBackupFailure?>(
      AutoBackupAlertNotifier.new,
    );

abstract interface class AutoBackupAlertStore {
  Future<AutoBackupFailure?> load();
  Future<void> save(AutoBackupFailure? failure);
}

class AndroidAutoBackupAlertStore implements AutoBackupAlertStore {
  const AndroidAutoBackupAlertStore();

  static const _channel = MethodChannel('boorusama/auto_backup_alert');

  @override
  Future<AutoBackupFailure?> load() async {
    final raw = await _channel.invokeMethod<String>('read');
    return raw == null ? null : AutoBackupFailure.decodeAlert(raw);
  }

  @override
  Future<void> save(AutoBackupFailure? failure) => _channel.invokeMethod<void>(
    'write',
    AutoBackupFailure.encodeAlert(failure),
  );
}

typedef _AlertChange = AutoBackupFailure? Function(AutoBackupFailure?);

/// The recorded automatic failure survives manual attempts and picker errors.
/// The OS notification is a projection of this state.
class AutoBackupAlertNotifier extends Notifier<AutoBackupFailure?> {
  final _queue = DataMutationCoordinator();
  final _pending = <_AlertChange>[];
  var _active = true;
  var _loaded = false;
  var _writePending = false;
  var _cancelPending = true;

  @override
  AutoBackupFailure? build() {
    ref.onDispose(() => _active = false);
    return null;
  }

  Future<void> reconcile() => _update();

  Future<void> requestPermission() async {
    if (ref.read(autoBackupAlertStoreProvider) == null) return;
    final logger = ref.read(loggerProvider);
    try {
      final notifications = ref.read(downloadNotificationsProvider);
      if (await notifications.requestDeviceNotificationPermission() &&
          _active) {
        await reconcile();
      }
    } catch (_) {
      logger.warn(
        'Backup.Auto',
        'Could not request backup notification permission',
      );
    }
  }

  Future<void> automaticFailed(AutoBackupFailure failure) =>
      _update((_) => failure);

  Future<void> backupSucceeded() => _update((_) => null);

  Future<void> folderAccessRestored() => _update(
    (previous) => (previous?.requiresFolderAccess ?? false) ? null : previous,
  );

  Future<void> _update([_AlertChange? change]) {
    final store = ref.read(autoBackupAlertStoreProvider);
    if (store == null) return Future.value();
    final notifications = ref.read(downloadNotificationsProvider);
    final logger = ref.read(loggerProvider);
    return _queue.runExclusive(() async {
      if (!_active) return;
      if (change != null) _pending.add(change);
      try {
        if (!_loaded) {
          final saved = await store.load();
          if (!_active) return;
          state = saved;
          _loaded = true;
        }
        final previous = state;
        final next = _pending.fold(previous, (value, apply) => apply(value));
        _pending.clear();
        if (!identical(next, previous)) {
          state = next;
          _cancelPending = true;
          _writePending |=
              next?.code != previous?.code || next?.stage != previous?.stage;
        }
        if (_writePending) {
          await store.save(next);
          _writePending = false;
        }
        if (!_active) return;
        if (next != null) {
          final copy = currentTranslations.settings.auto_backup;
          await notifications.showAutoBackupFailure(
            title: copy.notification_title,
            body: next.requiresFolderAccess
                ? copy.notification_folder_access
                : copy.notification_retry,
            channelName: copy.notification_channel,
            silent: change == null || previous != null,
          );
        } else if (_cancelPending) {
          await notifications.cancelAutoBackupFailure();
          _cancelPending = false;
        }
      } catch (_) {
        logger.warn(
          'Backup.Auto',
          'Could not reconcile the backup failure alert',
        );
      }
    });
  }
}
