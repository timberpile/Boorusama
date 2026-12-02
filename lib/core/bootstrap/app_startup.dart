import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_scope.dart';
import '../backups/export_import/import/import_recovery_gate.dart';
import '../backups/mitemite/background_sync.dart';
import '../downloads/background/providers.dart';
import '../router.dart';
import 'bootstrap_host.dart';
import 'production_boorusama_bootstrap.dart';

void startBoorusama(
  ProductionBoorusamaBootstrap bootstrap, {
  required bool androidRuntime,
}) {
  WidgetsFlutterBinding.ensureInitialized();
  if (androidRuntime) {
    unawaited(_AndroidRuntime(bootstrap).start());
  } else {
    runApp(BoorusamaBootstrapHost(bootstrap: bootstrap));
  }
}

class _AndroidRuntime {
  _AndroidRuntime(this.bootstrap);

  static const _channel = MethodChannel('boorusama/mitemite_background');
  final ProductionBoorusamaBootstrap bootstrap;
  late final Future<BoorusamaRuntimeScope> _scope = bootstrap
      .initializeRuntime(deferUiEffects: true)
      .then(
        (runtime) => BoorusamaRuntimeScope(
          runtime,
          beforeRetire: (retired) async {
            final work = _run;
            if (work != null && identical(work.owner, retired)) {
              await work.result;
            }
          },
        ),
      );

  _BackgroundRun? _run;
  int? _activity;
  var _lastActivity = 0;

  bool get _foreground =>
      _activity != null &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  var _uiStarted = false;
  var _uiReady = false;
  String? _pendingRoute;

  Future<void> start() async {
    _channel.setMethodCallHandler(_handle);
    final attached = await _channel.invokeMapMethod<Object?, Object?>('ready');
    if (attached != null) _attach(attached);
  }

  Future<Object?> _handle(MethodCall call) async {
    final arguments = call.arguments as Map<Object?, Object?>;
    switch (call.method) {
      case 'attached':
        _attach(arguments);
        return null;
      case 'detached':
        final id = arguments['id']! as int;
        if (_activity == id) _activity = null;
        if (_lastActivity < id) _lastActivity = id;
        return null;
      case 'run':
        return _startRun(arguments['id']! as String);
      case 'cancel':
        final run = _run;
        if (run != null && run.id == arguments['id']) run.cancelled = true;
        return null;
      default:
        throw MissingPluginException();
    }
  }

  void _attach(Map<Object?, Object?> arguments) {
    final id = arguments['id']! as int;
    if (id <= _lastActivity) return;
    _lastActivity = id;
    _activity = id;
    if (arguments['route'] case final String route) _pendingRoute = route;
    if (!_uiStarted) {
      _uiStarted = true;
      runApp(
        BoorusamaBootstrapHost(
          bootstrap: bootstrap,
          runtimeScope: _scope.then((scope) async {
            await bootstrap.prepareAndroidUi(scope.runtime);
            return scope;
          }),
          onUiReady: _onUiReady,
        ),
      );
    }
    unawaited(_activateUi(id));
  }

  Future<void> _activateUi(int id) async {
    try {
      final scope = await _scope;
      if (_activity != id) return;
      final container = scope.active;
      if (container != null) {
        unawaited(
          container
              .read(downloadNotificationsProvider)
              .captureAndroidLaunchNotification(activityId: id)
              .catchError((Object _) {}),
        );
      }
      if (_activity != id) return;
      await bootstrap.activateAndroidUi(scope.runtime);
    } catch (_) {
      // The bootstrap host reports initialization errors. UI effects can retry
      // on the next Activity attach without replacing the runtime.
    }
    await _dispatchRoute();
  }

  void _onUiReady() {
    _uiReady = true;
    unawaited(_dispatchRoute());
  }

  Future<void> _dispatchRoute() async {
    if (!_uiReady || _activity == null || _pendingRoute == null) return;
    final scope = await _scope;
    final container = await scope.current;
    final route = _pendingRoute;
    if (_activity == null || route == null || !scope.owns(container)) return;
    _pendingRoute = null;
    final uri = Uri.tryParse(route);
    if (uri == null) return;
    final provider = container.read(routerProvider).routeInformationProvider;
    await provider.didPushRouteInformation(RouteInformation(uri: uri));
  }

  Future<bool> _startRun(String id) {
    final active = _run;
    if (active != null) return active.result;
    if (_foreground) return Future.value(true);
    final next = _BackgroundRun(id);
    _run = next;
    return next.result = _sync(next).whenComplete(() {
      if (identical(_run, next)) _run = null;
    });
  }

  Future<bool> _sync(_BackgroundRun run) async {
    try {
      final scope = await _scope;
      final container = scope.active;
      if (container == null) return true;
      run.owner = container;
      bool current() =>
          scope.owns(container) && (!run.cancelled || _foreground);
      if (!current()) return true;
      final recovery = await container.read(importRecoveryProvider.future);
      if (!current() || recovery.failures.isNotEmpty) return true;
      final keepSchedule = await runMiteMiteBackgroundSync(container, current);
      if (!keepSchedule && current()) {
        await _channel.invokeMethod<void>('schedule', {'enabled': false});
      }
      return true;
    } catch (_) {
      return run.cancelled;
    }
  }
}

class _BackgroundRun {
  _BackgroundRun(this.id);

  final String id;
  late Future<bool> result;
  ProviderContainer? owner;
  var cancelled = false;
}
