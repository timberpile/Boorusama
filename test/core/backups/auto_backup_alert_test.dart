import 'dart:async';

import 'package:boorusama/core/analytics/providers.dart';
import 'package:boorusama/core/backups/auto/alert.dart';
import 'package:boorusama/core/backups/auto/failure.dart';
import 'package:boorusama/core/backups/auto/providers.dart';
import 'package:boorusama/core/backups/auto/repo.dart';
import 'package:boorusama/core/backups/auto/service.dart';
import 'package:boorusama/core/backups/auto/types.dart';
import 'package:boorusama/core/backups/zip/providers.dart';
import 'package:boorusama/core/backups/zip/types.dart';
import 'package:boorusama/core/search/following_topics/providers.dart';
import 'package:boorusama/core/search/following_topics/src/types/topic_organization.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:boorusama/foundation/platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/boorusama_test_runtime.dart';

const _channel = MethodChannel('dexterous.com/flutter/local_notifications');

AutoBackupFailure _folderFailure() => AutoBackupFailure.fromError(
  PlatformException(
    code: 'backup_folder_access_required',
    message: 'content://private/path',
    details: {'stage': 'check_persisted_permission'},
  ),
);

class _Store implements AutoBackupAlertStore {
  String? snapshot;
  var rejectWrite = false;

  @override
  Future<AutoBackupFailure?> load() async =>
      snapshot == null ? null : AutoBackupFailure.decodeAlert(snapshot!);

  @override
  Future<void> save(AutoBackupFailure? failure) async {
    if (rejectWrite) throw StateError('Test write failure');
    snapshot = AutoBackupFailure.encodeAlert(failure);
  }
}

class _Notifications {
  _Notifications() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'initialize':
          return true;
        case 'areNotificationsEnabled':
          return permission;
        case 'getNotificationChannels':
          return blockedChannel
              ? [
                  {
                    'id': 'auto_backup.failure.v1',
                    'name': 'Backup failures',
                    'importance': 0,
                    'showBadge': true,
                    'bypassDnd': false,
                    'playSound': false,
                    'enableLights': false,
                    'enableVibration': false,
                    'ledColor': 0,
                  },
                ]
              : [];
        case 'show':
          showing?.complete();
          await finishShowing?.future;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  final calls = <MethodCall>[];
  var permission = true;
  var blockedChannel = false;
  Completer<void>? showing;
  Completer<void>? finishShowing;

  Iterable<Map> get posted => calls
      .where((call) => call.method == 'show')
      .map((call) => call.arguments as Map);
  Iterable<Map> get cancelled => calls
      .where((call) => call.method == 'cancel')
      .map((call) => call.arguments as Map);
}

ProviderContainer _container(
  _Store store, [
  List<Override> overrides = const [],
]) {
  final container = ProviderContainer(
    overrides: [
      appPlatformProvider.overrideWithValue(AppPlatform.android),
      autoBackupAlertStoreProvider.overrideWithValue(store),
      loggerProvider.overrideWithValue(
        ConsoleLogger(options: const ConsoleLoggerOptions.defaults()),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  return container;
}

class _ReadyFollowing extends FollowingTopicsNotifier {
  @override
  Future<FollowingTopicsState> build() async => FollowingTopicsState(
    topics: const [],
    refreshingIds: const {},
    batchCompleted: 0,
    batchTotal: 0,
    organization: TopicOrganization(folders: const []),
  );
}

class _BackupAttempt extends Fake implements AutoBackupService {
  final requests = StreamController<Completer<BulkExportResult>>();

  @override
  Future<BulkExportResult> performBackup(
    AutoBackupSettings settings, {
    void Function(double progress)? onProgress,
  }) {
    final reply = Completer<BulkExportResult>();
    requests.add(reply);
    return reply.future;
  }
}

class _Directory extends Fake implements AutoBackupRepository {
  var usable = false;

  @override
  Future<String> getBackupDirectoryPath(String? path) async {
    if (!usable) throw PlatformException(code: 'backup_folder_access_required');
    return path!;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('restores a single private ongoing notification, respecting app and channel permission', () async {
    final store = _Store();
    final native = _Notifications()..permission = false;
    final container = _container(store);
    final alert = container.read(autoBackupAlertProvider.notifier);
    await alert.automaticFailed(_folderFailure());
    expect(store.snapshot, contains('check_persisted_permission'));
    expect(store.snapshot, isNot(contains('content://private')));
    expect(native.posted, isEmpty);
    expect(
      native.calls.map((call) => call.method),
      isNot(contains('requestNotificationsPermission')),
    );

    final restarted = _container(store);
    final restored = restarted.read(autoBackupAlertProvider.notifier);
    native.permission = true;
    native.blockedChannel = true;
    await restored.reconcile();
    expect(
      restarted.read(autoBackupAlertProvider)?.requiresFolderAccess,
      isTrue,
    );
    expect(native.posted, isEmpty);
    native.blockedChannel = false;
    await restored.reconcile();
    await restored.automaticFailed(
      AutoBackupFailure.fromError(StateError('private content')),
    );
    expect(native.posted, hasLength(2));
    expect(native.posted.map((notice) => notice['id']).toSet(), hasLength(1));
    expect(native.posted.map((notice) => notice['payload']).toSet(), {
      'auto_backup.failure.v1',
    });
    for (final notice in native.posted) {
      final details = notice['platformSpecifics'] as Map;
      expect(details['ongoing'], isTrue);
      expect(details['autoCancel'], isFalse);
      expect(details['onlyAlertOnce'], isTrue);
      expect(details['silent'], isTrue);
      expect(notice['body'], isNot(contains('private')));
    }
    await restored.folderAccessRestored();
    expect(native.cancelled, isEmpty);
    await restored.backupSucceeded();
    expect(store.snapshot, 'null');
    expect(native.cancelled.single['id'], native.posted.first['id']);
    expect(
      native.cancelled.single['tag'],
      (native.posted.first['platformSpecifics'] as Map)['tag'],
    );
  });

  test('serializes a delayed post and retries failed persistence before updating Android', () async {
    final store = _Store()..rejectWrite = true;
    final native = _Notifications();
    final container = _container(store);
    final alert = container.read(autoBackupAlertProvider.notifier);
    await alert.automaticFailed(_folderFailure());
    expect(
      container.read(autoBackupAlertProvider)?.requiresFolderAccess,
      isTrue,
    );
    expect(native.posted, isEmpty);
    store.rejectWrite = false;

    native.showing = Completer<void>();
    native.finishShowing = Completer<void>();
    final posting = alert.reconcile();
    await native.showing!.future;
    final recovery = alert.folderAccessRestored();
    expect(native.cancelled, isEmpty);
    native.finishShowing!.complete();
    await Future.wait([posting, recovery]);
    expect(store.snapshot, 'null');
    expect(native.cancelled, hasLength(1));
    expect(container.read(autoBackupAlertProvider), isNull);
  });

  testWidgets(
    'alert follows the actual automatic, manual and folder recovery entry points',
    (tester) async {
      final store = _Store();
      final native = _Notifications();
      final backup = _BackupAttempt();
      final requests = StreamIterator(backup.requests.stream);
      addTearDown(() async {
        await requests.cancel();
        await backup.requests.close();
      });
      final directory = _Directory();
      final settings = Settings.defaultSettings.copyWith(
        autoBackup: Settings.defaultSettings.autoBackup.copyWith(
          enabled: true,
          userSelectedPath: () => 'content://test/tree/old',
        ),
      );
      final container = _container(store, [
        settingsNotifierProvider.overrideWith(() => SettingsNotifier(settings)),
        settingsRepoProvider.overrideWithValue(
          MemorySettingsRepository(settings),
        ),
        followingTopicsProvider.overrideWith(_ReadyFollowing.new),
        autoBackupServiceProvider.overrideWithValue(backup),
        autoBackupRepositoryProvider.overrideWithValue(directory),
        analyticsProvider.overrideWith((_) => Future.value()),
      ]);
      final subscription = container.listen(backupProvider, (_, _) {});
      addTearDown(subscription.close);
      final notifier = container.read(backupProvider.notifier);
      final alert = container.read(autoBackupAlertProvider.notifier);
      final repair = container.read(autoBackupDirectoryRecoveryProvider);
      var current = settings.autoBackup;

      Future<void> finish(Future<void> attempt) async {
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await attempt;
        await alert.reconcile();
      }

      final automatic = notifier.performAutoBackupIfNeeded(current);
      expect(await requests.moveNext(), isTrue);
      requests.current.completeError(
        PlatformException(code: 'backup_folder_access_required'),
      );
      await finish(automatic);
      expect(
        (native.posted.first['platformSpecifics'] as Map)['silent'],
        isFalse,
      );
      expect(
        container.read(autoBackupAlertProvider)?.requiresFolderAccess,
        isTrue,
      );
      expect(
        await repair.selectDirectory('content://test/tree/replacement'),
        isFalse,
      );
      expect(
        container.read(autoBackupAlertProvider)?.requiresFolderAccess,
        isTrue,
      );
      current = container.read(settingsProvider).autoBackup;

      final manual = notifier.performManualAutoBackup(current);
      expect(await requests.moveNext(), isTrue);
      expect(
        container.read(autoBackupAlertProvider)?.requiresFolderAccess,
        isTrue,
      );
      requests.current.completeError(StateError('manual attempt failed'));
      await finish(manual);
      expect(
        container.read(autoBackupAlertProvider)?.requiresFolderAccess,
        isTrue,
      );

      directory.usable = true;
      expect(
        await repair.selectDirectory('content://test/tree/replacement'),
        isTrue,
      );
      await alert.reconcile();
      expect(container.read(autoBackupAlertProvider), isNull);
      current = container.read(settingsProvider).autoBackup;

      final manualOnly = notifier.performManualAutoBackup(current);
      expect(await requests.moveNext(), isTrue);
      requests.current.completeError(StateError('manual attempt failed'));
      await finish(manualOnly);
      expect(container.read(autoBackupAlertProvider), isNull);

      final stale = notifier.performAutoBackupIfNeeded(current);
      expect(await requests.moveNext(), isTrue);
      expect(
        await repair.selectDirectory('content://test/tree/current'),
        isTrue,
      );
      requests.current.completeError(StateError('stale attempt failed'));
      await finish(stale);
      expect(container.read(autoBackupAlertProvider), isNull);
      current = container.read(settingsProvider).autoBackup;

      final general = notifier.performAutoBackupIfNeeded(current);
      expect(await requests.moveNext(), isTrue);
      requests.current.completeError(StateError('automatic attempt failed'));
      await finish(general);
      expect(container.read(autoBackupAlertProvider)?.code, 'backup_failed');

      final success = notifier.performManualAutoBackup(current);
      expect(await requests.moveNext(), isTrue);
      expect(container.read(autoBackupAlertProvider)?.code, 'backup_failed');
      requests.current.complete(
        const BulkExportResult(
          success: true,
          exported: [],
          failed: [],
          skipped: [],
          filePath: 'fixture',
        ),
      );
      await finish(success);
      expect(container.read(autoBackupAlertProvider), isNull);
      expect(container.read(autoBackupFailureProvider), isNull);
    },
  );
}
