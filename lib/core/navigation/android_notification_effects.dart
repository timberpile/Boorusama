import 'dart:collection';

import 'package:flutter/services.dart';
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
import 'destination_router.dart';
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
  final _taps = Queue<_NavigationTap>();
  final _routeSignals = <ValueNotifier<Route<dynamic>?>>[];
  late final NavigationController _navigation;
  DownloadNotifications? _notifications;
  Route<dynamic>? _blocker;
  RoutePopDisposition? _blockedDisposition;
  var _scheduled = false;
  var _opening = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _navigation = ref.read(navigationControllerProvider.notifier);
    _navigation.bindingChanges.addListener(_bindingChanged);
    _navigation.readinessChanges.addListener(_routeChanged);
    _navigation.userNavigation.addListener(_supersede);
    if (ref.read(appPlatformProvider) == AppPlatform.android) {
      _tapBlocked.value = true;
      _notifications = ref.read(downloadNotificationsProvider);
      _notifications!.navigationTapChanges.addListener(_acceptTaps);
      _acceptTaps();
    }
    _bindingChanged();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notifications?.navigationTapChanges.removeListener(_acceptTaps);
    _navigation.bindingChanges.removeListener(_bindingChanged);
    _navigation.readinessChanges.removeListener(_routeChanged);
    _navigation.userNavigation.removeListener(_supersede);
    for (final signal in _routeSignals) {
      signal.removeListener(_routeChanged);
    }
    _tapBlocked.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _schedule();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    // Let Navigator own the gesture and its animation. Starting it supersedes
    // older notification work before a route can be popped directly.
    if (_taps.isNotEmpty || _opening) {
      _navigation.supersedeNotificationNavigation();
    }
    return false;
  }

  bool get _foreground =>
      mounted &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _bindingChanged() {
    for (final signal in _routeSignals) {
      signal.removeListener(_routeChanged);
    }
    _routeSignals.clear();
    _blocker = null;
    final binding = _navigation.binding;
    if (binding != null) {
      for (final id in binding.destinations) {
        _routeSignals.add(binding.observerFor(id)!.topRoute);
      }
      if (binding.rootObserver case final observer?) {
        _routeSignals.add(observer.topRoute);
      }
      for (final signal in _routeSignals) {
        signal.addListener(_routeChanged);
      }
    }
    _schedule();
  }

  void _routeChanged() {
    if (_taps.isNotEmpty) _schedule();
  }

  void _supersede() {
    _taps.clear();
    _blocker = null;
    _tapBlocked.value = false;
  }

  void _acceptTaps() {
    for (final payload in _notifications!.takeNavigationTaps()) {
      if (payload == DownloadNotifications.autoBackupFailurePayload) {
        _taps.add(_NavigationTap(AppDestination.backups));
      } else if (SyncNotificationIntent.tryParse(payload) case final intent?
          when ref.read(miteMiteActivationProvider)) {
        _taps.add(
          _NavigationTap(switch (intent.destination) {
            SyncNotificationDestination.bookmarks => AppDestination.bookmarks,
            SyncNotificationDestination.following => AppDestination.following,
            SyncNotificationDestination.subscriptions ||
            SyncNotificationDestination.devices => AppDestination.settings,
          }, detail: intent),
        );
      }
    }
    if (_taps.isEmpty) return;
    _tapBlocked.value = true;
    _schedule();
  }

  Future<void> _openPending() async {
    if (_opening ||
        !_foreground ||
        _navigation.selecting ||
        _navigation.binding?.currentDestination == null ||
        _taps.isEmpty) {
      return;
    }
    if (_blocker case final blocker?) {
      if (blocker.isCurrent && blocker.popDisposition == _blockedDisposition) {
        _tapBlocked.value = false;
        return;
      }
      _blocker = null;
    }
    final tap = _taps.first;
    final generation = _navigation.userNavigation.value;
    bool current() => mounted && _navigation.userNavigation.value == generation;
    _opening = true;
    _tapBlocked.value = true;
    try {
      final result = await _navigation.openNotificationRoot(
        tap.destination,
        current: current,
        ready: () => _foreground,
      );
      if (!current()) return;
      switch (result.status) {
        case RootOpenStatus.waiting:
          return;
        case RootOpenStatus.blocked:
          _blocker = result.blocker;
          _blockedDisposition = _blocker!.popDisposition;
          return;
        case RootOpenStatus.superseded:
          _taps.removeFirst();
        case RootOpenStatus.applied:
          _taps.removeFirst();
          if (tap.detail case final intent?
              when tap.destination == AppDestination.settings) {
            ref
                .read(appNavigationProvider)
                .navigatorKey
                .currentState
                ?.push(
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
          }
          // Hold content activity through the root widget's reset. The tap has
          // already been consumed, even if Android pauses during this frame.
          await WidgetsBinding.instance.endOfFrame;
      }
    } catch (error, stack) {
      if (current() && identical(_taps.firstOrNull, tap)) _taps.removeFirst();
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    } finally {
      _opening = false;
      if (mounted) {
        _tapBlocked.value = false;
        if (_taps.isNotEmpty && (!current() || !identical(_taps.first, tap))) {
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
      try {
        await _notifications!.initializeNavigationTaps();
        if (!mounted || !_foreground) return;
        if (_taps.isEmpty && !_opening) _tapBlocked.value = false;
        await _openPending();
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
        if (mounted && !_opening) _tapBlocked.value = false;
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
      _schedule();
    }
    return NavigationIntentScope(blocked: _tapBlocked, child: widget.child);
  }
}

class _NavigationTap {
  _NavigationTap(this.destination, {this.detail});

  final AppDestination destination;
  final SyncNotificationIntent? detail;
}
