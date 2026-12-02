import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../foundation/platform.dart';
import '../backups/mitemite/notification_intent.dart';
import '../backups/mitemite/notifications.dart';
import '../backups/mitemite/page.dart';
import '../backups/mitemite/providers.dart';
import '../downloads/background/notification.dart';
import '../downloads/background/providers.dart';
import 'app_navigation.dart';
import 'destination_activity.dart';
import 'destination_id.dart';
import 'navigation_chrome_controller.dart';
import 'navigation_controller.dart';

/// Routes notification taps after the application has built its navigation.
class AndroidNotificationEffects extends ConsumerStatefulWidget {
  const AndroidNotificationEffects({required this.child, super.key});
  final Widget child;
  @override
  ConsumerState<AndroidNotificationEffects> createState() =>
      _AndroidNotificationEffectsState();
}

class _AndroidNotificationEffectsState
    extends ConsumerState<AndroidNotificationEffects>
    with WidgetsBindingObserver {
  final _tapBlocked = ValueNotifier(false);
  var _scheduled = false;
  final _taps = SyncNotificationTapQueue();
  NavigationController? _navigation;
  final _routeSignals = <ValueNotifier<Route<dynamic>?>>[];
  var _opening = false;
  var _backupTapPending = false;

  bool get _hasPending => _backupTapPending || !_taps.isEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _navigation = ref.read(navigationControllerProvider.notifier);
    _navigation!.bindingChanges.addListener(_bindingChanged);
    _bindingChanged();
    if (ref.read(appPlatformProvider) == AppPlatform.android) {
      _tapBlocked.value = true;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _navigation?.bindingChanges.removeListener(_bindingChanged);
    for (final signal in _routeSignals) {
      signal.removeListener(_schedule);
    }
    _tapBlocked.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _schedule();
  }

  bool get _foreground =>
      mounted &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _bindingChanged() {
    for (final signal in _routeSignals) {
      signal.removeListener(_schedule);
    }
    _routeSignals.clear();
    final binding = _navigation?.binding;
    if (binding != null) {
      for (final id in binding.destinations) {
        _routeSignals.add(binding.observerFor(id)!.topRoute);
      }
      if (binding.rootObserver case final observer?) {
        _routeSignals.add(observer.topRoute);
      }
      for (final signal in _routeSignals) {
        signal.addListener(_schedule);
      }
    }
    _schedule();
  }

  bool _acceptPayload(String? payload) {
    if (payload == DownloadNotifications.autoBackupFailurePayload) {
      _backupTapPending = true;
      _tapBlocked.value = true;
      _schedule();
      return true;
    }
    if (!ref.read(miteMiteActivationProvider)) return false;
    if (SyncNotificationIntent.tryParse(payload) case final intent?) {
      _acceptTap(intent);
      return true;
    }
    return false;
  }

  Future<void> _openPendingBackup() async {
    if (!_foreground || _opening || _navigation?.binding == null) return;
    _opening = true;
    try {
      final opened = await _navigation!.openAppRoot(AppDestination.backups);
      if (mounted && opened && _foreground) _backupTapPending = false;
    } finally {
      _opening = false;
      if (mounted) {
        _tapBlocked.value = false;
        if (!_backupTapPending && !_taps.isEmpty) _schedule();
      }
    }
  }

  void _acceptTap(SyncNotificationIntent intent) {
    if (!_taps.add(intent)) return;
    _tapBlocked.value = true;
    _schedule();
  }

  Future<void> _openPending() async {
    final intent = _taps.first;
    if (!_foreground || _opening || intent == null) return;
    final navigation = _navigation!;
    if (navigation.binding == null) return;
    _opening = true;
    _tapBlocked.value = true;
    try {
      final accepted = await navigation.openAppRoot(
        switch (intent.destination) {
          SyncNotificationDestination.bookmarks => AppDestination.bookmarks,
          SyncNotificationDestination.following => AppDestination.following,
          SyncNotificationDestination.subscriptions ||
          SyncNotificationDestination.devices => AppDestination.settings,
        },
      );
      if (!mounted || !accepted || !_foreground) return;
      if (intent.destination == SyncNotificationDestination.subscriptions ||
          intent.destination == SyncNotificationDestination.devices) {
        final navigator = ref
            .read(appNavigationProvider)
            .navigatorKey
            .currentState;
        if (navigator == null) return;
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => MiteMitePage(
              section:
                  intent.destination ==
                      SyncNotificationDestination.subscriptions
                  ? 'receive'
                  : 'devices',
              focusPublisher: intent.publisher,
            ),
          ),
        );
        await WidgetsBinding.instance.endOfFrame;
      }
      if (mounted) _taps.accepted(intent);
    } finally {
      _opening = false;
      if (mounted) {
        _tapBlocked.value = false;
        if (_backupTapPending ||
            (_taps.first != null && _taps.first != intent)) {
          _schedule();
        }
      }
    }
  }

  void _schedule() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _scheduled = false;
      if (!mounted ||
          !_foreground ||
          ref.read(appPlatformProvider) != AppPlatform.android) {
        return;
      }
      final notifications = ref.read(downloadNotificationsProvider);
      try {
        await notifications.initialize();
        if (!mounted || !_foreground) return;
        final payload = notifications.launchPayload;
        if (payload != null && _acceptPayload(payload)) {
          notifications.consumeLaunchPayload(payload);
        }
        if (_backupTapPending) {
          await _openPendingBackup();
        } else if (!_taps.isEmpty) {
          await _openPending();
        } else {
          _tapBlocked.value = false;
        }
        if (!_foreground || !ref.read(miteMiteActivationProvider)) return;
        final service = ref.read(currentMiteMiteServiceProvider);
        if (service == null ||
            !service.enabled ||
            service.busy ||
            service.isReconciling ||
            service.events.pendingNotifications.isEmpty) {
          return;
        }
        final navigation = ref.read(appNavigationProvider);
        final anchor =
            navigation.feedbackKey.currentContext ??
            navigation.navigatorKey.currentContext;
        if (anchor == null || !anchor.mounted) return;
        await ref
            .read(miteMiteNotificationSenderProvider)
            .deliver(
              service: service,
              translations: anchor.t,
              current: () =>
                  mounted &&
                  identical(
                    ref.read(currentMiteMiteServiceProvider),
                    service,
                  ) &&
                  _foreground &&
                  ref.read(miteMiteActivationProvider),
            );
      } catch (_) {
        if (mounted && !_hasPending) _tapBlocked.value = false;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(appPlatformProvider) == AppPlatform.android) {
      if (ref.watch(miteMiteActivationProvider)) {
        ref.listen(miteMiteChangesProvider, (_, _) => _schedule());
      }
      ref.listen(navigationChromeProvider, (_, _) {
        if (_hasPending) _schedule();
      });
      ref.listen(downloadNotificationTapProvider, (_, value) {
        final payload = value.valueOrNull;
        if (payload != null && _acceptPayload(payload)) {
          ref.read(downloadNotificationsProvider).consumeLaunchPayload(payload);
        }
      });
      _schedule();
    }
    return NavigationIntentScope(blocked: _tapBlocked, child: widget.child);
  }
}
