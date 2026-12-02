import 'package:boorusama/core/backups/mitemite/providers.dart';
import 'package:boorusama/core/downloads/background/notification.dart';
import 'package:boorusama/core/downloads/background/providers.dart';
import 'package:boorusama/core/navigation/android_notification_effects.dart';
import 'package:boorusama/core/navigation/destination_id.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/settings/src/pages/backup_and_restore_page.dart';
import 'package:boorusama/foundation/platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../application/support/headless_app_harness.dart';

void main() {
  for (final (coldLaunch, beforeMount) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets(
      'native backup tap opens and reopens Backup & Restore '
      '(cold=$coldLaunch, before mount=$beforeMount)',
      (tester) async {
        const channel = MethodChannel(
          'dexterous.com/flutter/local_notifications',
        );
        const response = {
          'notificationId': 0x17300000,
          'notificationResponseType': 0,
          'payload': DownloadNotifications.autoBackupFailurePayload,
        };
        var activityHasLaunch = coldLaunch;
        AndroidFlutterLocalNotificationsPlugin.registerWith();
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => switch (call.method) {
            'initialize' => true,
            'getNotificationAppLaunchDetails' => {
              'notificationLaunchedApp': activityHasLaunch,
              if (activityHasLaunch) 'notificationResponse': response,
            },
            _ => null,
          },
        );
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final native = DownloadNotifications.uninitialized(
          platform: AppPlatform.android,
        );
        addTearDown(native.dispose);
        await native.captureAndroidLaunchNotification(activityId: 1);

        Future<void> tap() async {
          await messenger.handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('didReceiveNotificationResponse', response),
            ),
            (_) {},
          );
        }

        if (beforeMount) {
          await native.initialize();
          await tap();
        }
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final harness = await HeadlessAppHarness.mount(
          tester,
          viewportSize: kMobileViewport,
          appWrapper: (child) => AndroidNotificationEffects(child: child),
          additionalOverrides: [
            downloadNotificationsProvider.overrideWithValue(native),
            appPlatformProvider.overrideWithValue(AppPlatform.android),
            miteMiteActivationProvider.overrideWith((_) => false),
          ],
        );
        await harness.settle(tester);

        if (!coldLaunch && !beforeMount) {
          await tap();
          await harness.settle(tester);
        }
        final backup = find.byType(BackupAndRestorePage);
        expect(backup, findsOneWidget);
        final container = ProviderScope.containerOf(tester.element(backup));
        final controller = container.read(
          navigationControllerProvider.notifier,
        );
        const id = DestinationId.app(AppDestination.backups);
        expect(controller.binding?.currentDestination, id);
        expect(
          container.read(destinationRootRequestsProvider)[id]?.revision,
          1,
        );

        activityHasLaunch = true;
        await native.captureAndroidLaunchNotification(activityId: 1);
        await harness.settle(tester);
        expect(
          container.read(destinationRootRequestsProvider)[id]?.revision,
          1,
        );

        final popped = await harness.pumpUntilComplete(
          tester,
          controller.selectDestination(controller.browseDestination),
        );
        expect(popped, isTrue);
        await harness.settle(tester);
        expect(backup, findsNothing);

        await native.captureAndroidLaunchNotification(activityId: 2);
        await harness.settle(tester);
        expect(backup, findsOneWidget);
        expect(controller.binding?.currentDestination, id);
        expect(
          container.read(destinationRootRequestsProvider)[id]?.revision,
          2,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
