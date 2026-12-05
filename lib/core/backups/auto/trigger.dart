// Dart imports:
import 'dart:async';

// Flutter imports:
import 'package:flutter/widgets.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import '../../settings/providers.dart';
import '../zip/providers.dart';
import 'alert.dart';

final backupTriggerProvider =
    NotifierProvider<BackupTriggerNotifier, BackupTriggerState>(
      BackupTriggerNotifier.new,
    );

class BackupTriggerState {
  const BackupTriggerState({
    required this.lastTriggerTime,
    required this.hasTriggeredOnce,
  });

  final DateTime? lastTriggerTime;
  final bool hasTriggeredOnce;

  BackupTriggerState copyWith({
    DateTime? Function()? lastTriggerTime,
    bool? hasTriggeredOnce,
  }) {
    return BackupTriggerState(
      lastTriggerTime: lastTriggerTime != null
          ? lastTriggerTime()
          : this.lastTriggerTime,
      hasTriggeredOnce: hasTriggeredOnce ?? this.hasTriggeredOnce,
    );
  }
}

class BackupTriggerNotifier extends Notifier<BackupTriggerState> {
  @override
  BackupTriggerState build() {
    return const BackupTriggerState(
      lastTriggerTime: null,
      hasTriggeredOnce: false,
    );
  }

  Future<void> triggerOnAppLaunch() async {
    await _performTrigger(isInitialTrigger: true);
  }

  Future<void> _performTrigger({required bool isInitialTrigger}) async {
    final logger = ref.read(loggerProvider);

    try {
      state = state.copyWith(
        lastTriggerTime: () => DateTime.now(),
        hasTriggeredOnce: isInitialTrigger ? true : null,
      );

      final autoBackupSettings = ref.read(settingsProvider).autoBackup;
      await ref
          .read(backupProvider.notifier)
          .performAutoBackupIfNeeded(autoBackupSettings);
    } catch (error, stackTrace) {
      logger.handledError(
        'Automatic Backup',
        'trigger_auto_backup',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}

class AutoBackupAppLifecycle extends ConsumerStatefulWidget {
  const AutoBackupAppLifecycle({
    required this.child,
    super.key,
    this.onAppLaunch,
  });

  final Widget child;

  /// Runs a custom launch action in place of the provider-backed lifecycle.
  final Future<void> Function()? onAppLaunch;

  @override
  ConsumerState<AutoBackupAppLifecycle> createState() =>
      _AutoBackupAppLifecycleState();
}

class _AutoBackupAppLifecycleState extends ConsumerState<AutoBackupAppLifecycle>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final onAppLaunch = widget.onAppLaunch;
      if (onAppLaunch != null) {
        unawaited(onAppLaunch());
      } else {
        _reconcileAlert();
        unawaited(
          ref.read(backupTriggerProvider.notifier).triggerOnAppLaunch(),
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.onAppLaunch == null) {
      _reconcileAlert();
    }
  }

  void _reconcileAlert() {
    unawaited(ref.read(autoBackupAlertProvider.notifier).reconcile());
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
