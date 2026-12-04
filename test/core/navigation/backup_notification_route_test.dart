import 'package:boorusama/core/backups/mitemite/providers.dart';
import 'package:boorusama/core/downloads/background/notification.dart';
import 'package:boorusama/core/downloads/background/providers.dart';
import 'package:boorusama/core/navigation/android_notification_effects.dart';
import 'package:boorusama/core/navigation/destination_id.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/settings/src/pages/backup_and_restore_page.dart';
import 'package:boorusama/foundation/platform.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../application/support/headless_app_harness.dart';
import '../../support/navigation_notification_channel.dart';

const _backup = DestinationId.app(AppDestination.backups);
const _following = DestinationId.app(AppDestination.following);
const _payload = DownloadNotifications.autoBackupFailurePayload;

void main() {
  for (final (cold, beforeMount) in [
    (true, false),
    (false, true),
    (false, false),
  ]) {
    testWidgets(
      'one backup tap per delivery (cold=$cold, pre-mount=$beforeMount)',
      (
        tester,
      ) async {
        final channel = NavigationNotificationChannel();
        final native = _mockNotifications(tester);
        final downloadEvents = <String>[];
        addTearDown(native.tapStream.listen(downloadEvents.add).cancel);
        if (cold) {
          channel.enqueue(_payload);
        } else {
          await native.initializeNavigationTaps();
          if (beforeMount) await channel.tap(_payload);
        }
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final harness = await _mount(tester, native);
        if (!cold && !beforeMount) await channel.tap(_payload);
        // Startup read plus a signal for the same native queue entry.
        await channel.signal();
        await harness.settle(tester);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(BackupAndRestorePage)),
        );
        final navigation = container.read(
          navigationControllerProvider.notifier,
        );
        expect(navigation.binding?.currentDestination, _backup);
        expect(_revision(container), 1);

        for (final (index, exit) in ['browse', 'following', 'back'].indexed) {
          if (exit == 'back') {
            await tester.binding.handlePopRoute();
            await harness.settle(tester);
            expect(find.byType(BackupAndRestorePage), findsNothing);
            expect(navigation.binding?.currentDestination, _backup);
            await tester.binding.handlePopRoute();
          } else {
            await tester.tap(find.byKey(ValueKey('nav-shortcut-$exit')));
          }
          await harness.settle(tester);
          final destination = exit == 'following'
              ? _following
              : navigation.browseDestination;
          expect(navigation.binding?.currentDestination, destination);
          // Picker return/resume and a redundant native signal with no fresh intent.
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await channel.signal();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await harness.settle(tester);
          expect(navigation.binding?.currentDestination, destination);
          expect(_revision(container), index + 1);
          expect(find.byType(BackupAndRestorePage), findsNothing);
          await channel.tap(_payload);
          await harness.settle(tester);
          expect(navigation.binding?.currentDestination, _backup);
          expect(_revision(container), index + 2);
          expect(find.byType(BackupAndRestorePage), findsOneWidget);
        }
        expect(downloadEvents, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('the startup tap survives a failed native queue read', (
    tester,
  ) async {
    final channel = NavigationNotificationChannel(failFirstRead: true);
    final native = _mockNotifications(tester);
    channel.enqueue(_payload);
    await expectLater(
      native.initializeNavigationTaps(),
      throwsA(isA<PlatformException>()),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final harness = await _mount(tester, native);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AndroidNotificationEffects)),
    );
    await harness.settle(tester);
    expect(_revision(container), 1);
    expect(find.byType(BackupAndRestorePage), findsOneWidget);
    await channel.signal();
    await harness.settle(tester);
    expect(_revision(container), 1);
  });

  testWidgets('a pause during branch selection cannot requeue an applied tap', (
    tester,
  ) async {
    final channel = NavigationNotificationChannel();
    final native = _mockNotifications(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final harness = await _mount(tester, native);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AndroidNotificationEffects)),
    );
    final router = container.read(routerProvider);
    var paused = false;
    void pauseOnSelection() {
      if (paused ||
          router.routeInformationProvider.value.uri.path != _backup.location) {
        return;
      }
      paused = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    }

    router.routeInformationProvider.addListener(pauseOnSelection);
    await channel.tap(_payload);
    await harness.settle(tester);
    router.routeInformationProvider.removeListener(pauseOnSelection);
    expect(paused, isTrue);
    expect(_revision(container), 1);
    await tester.tap(find.byKey(const Key('nav-shortcut-following')));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await harness.settle(tester);
    expect(_revision(container), 1);
    expect(
      container
          .read(navigationControllerProvider.notifier)
          .binding
          ?.currentDestination,
      _following,
    );
  });

  testWidgets(
    'a visible Following tap supersedes an in-flight backup root request',
    (tester) async {
      final channel = NavigationNotificationChannel();
      final native = _mockNotifications(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final harness = await _mount(tester, native);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AndroidNotificationEffects)),
      );
      final router = container.read(routerProvider);
      final navigation = container.read(navigationControllerProvider.notifier);
      await channel.tap(_payload);
      await tester.pump();
      expect(router.routeInformationProvider.value.uri.path, _backup.location);
      expect(_revision(container), isNull);
      await tester.tap(find.byKey(const Key('nav-shortcut-following')));
      await harness.settle(tester);
      expect(navigation.binding?.currentDestination, _following);
      expect(_revision(container), isNull);
      await channel.tap(_payload);
      await harness.settle(tester);
      expect(navigation.binding?.currentDestination, _backup);
      expect(_revision(container), 1);
    },
  );

  for (final supersede in [false, true]) {
    testWidgets('protected editor defers the tap (supersede=$supersede)', (
      tester,
    ) async {
      final channel = NavigationNotificationChannel();
      final native = _mockNotifications(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final harness = await _mount(tester, native);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AndroidNotificationEffects)),
      );
      final navigation = container.read(navigationControllerProvider.notifier);
      final navigator = container
          .read(appNavigationProvider)
          .navigatorKey
          .currentState!;
      final canPop = ValueNotifier(false);
      addTearDown(canPop.dispose);
      var popAttempts = 0;
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => ValueListenableBuilder(
            valueListenable: canPop,
            builder: (_, allowed, _) => PopScope(
              canPop: allowed,
              onPopInvokedWithResult: (_, _) => popAttempts++,
              child: const Scaffold(body: Text('Protected editor')),
            ),
          ),
        ),
      );
      await harness.settle(tester);
      await channel.tap(_payload);
      await harness.settle(tester);
      expect(find.text('Protected editor'), findsOneWidget);
      expect(_revision(container), isNull);
      expect(popAttempts, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await harness.settle(tester);
      expect(popAttempts, 1);
      if (supersede) {
        await tester.binding.handlePopRoute();
        await harness.settle(tester);
        expect(find.text('Protected editor'), findsOneWidget);
      }
      canPop.value = true;
      await harness.settle(tester);
      if (supersede) await tester.binding.handlePopRoute();
      await harness.settle(tester);
      expect(find.text('Protected editor'), findsNothing);
      expect(_revision(container), supersede ? null : 1);
      expect(
        navigation.binding?.currentDestination,
        supersede ? navigation.browseDestination : _backup,
      );
    });
  }
}

int? _revision(ProviderContainer container) =>
    container.read(destinationRootRequestsProvider)[_backup]?.revision;

DownloadNotifications _mockNotifications(WidgetTester tester) {
  const plugin = MethodChannel('dexterous.com/flutter/local_notifications');
  AndroidFlutterLocalNotificationsPlugin.registerWith();
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(plugin, (call) async {
    return switch (call.method) {
      'initialize' => true,
      // A stale plugin launch snapshot must not produce an ingress command.
      'getNotificationAppLaunchDetails' => {
        'notificationLaunchedApp': true,
        'notificationResponse': {
          'notificationId': 0x17300000,
          'notificationResponseType': 0,
          'payload': _payload,
        },
      },
      _ => null,
    };
  });
  addTearDown(() => messenger.setMockMethodCallHandler(plugin, null));
  final native = DownloadNotifications.uninitialized(
    platform: AppPlatform.android,
  );
  addTearDown(native.dispose);
  return native;
}

Future<HeadlessAppHarness> _mount(
  WidgetTester tester,
  DownloadNotifications native,
) => HeadlessAppHarness.mount(
  tester,
  viewportSize: kMobileViewport,
  appWrapper: (child) => AndroidNotificationEffects(child: child),
  additionalOverrides: [
    downloadNotificationsProvider.overrideWithValue(native),
    appPlatformProvider.overrideWithValue(AppPlatform.android),
    miteMiteActivationProvider.overrideWith((_) => false),
  ],
);
