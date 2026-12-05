// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../foundation/boot/crash_report_writer.dart';
import '../../foundation/boot/failsafe.dart';
import '../../foundation/boot/file_system_crash_report_writer.dart';
import '../../foundation/boot/runtime_error_widget.dart';
import '../../foundation/info/device_info.dart';
import '../app.dart';
import '../app_external_effects.dart';
import '../app_scope.dart';
import 'boorusama_bootstrap.dart';
import 'boorusama_runtime.dart';

class BoorusamaBootstrapHost extends StatefulWidget {
  const BoorusamaBootstrapHost({
    required this.bootstrap,
    this.loading,
    this.runtimeScope,
    this.onUiReady,
    this.crashReportWriter = const FileSystemCrashReportWriter(),
    super.key,
  });

  final BoorusamaBootstrap bootstrap;
  final Widget? loading;
  final Future<BoorusamaRuntimeScope>? runtimeScope;
  final VoidCallback? onUiReady;
  final CrashReportWriter crashReportWriter;

  @override
  State<BoorusamaBootstrapHost> createState() => _BoorusamaBootstrapHostState();
}

class _BoorusamaBootstrapHostState extends State<BoorusamaBootstrapHost> {
  late final Future<(BoorusamaRuntime, BoorusamaRuntimeScope?)> _runtimeFuture;

  @override
  void initState() {
    super.initState();
    initializeRuntimeErrorWidget();
    _runtimeFuture =
        widget.runtimeScope?.then((scope) => (scope.runtime, scope)) ??
        widget.bootstrap.initialize().then((runtime) => (runtime, null));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(BoorusamaRuntime, BoorusamaRuntimeScope?)>(
      future: _runtimeFuture,
      builder: (context, snapshot) => switch (snapshot) {
        AsyncSnapshot(hasError: true, :final error, :final stackTrace) =>
          _buildError(error!, stackTrace),
        AsyncSnapshot(hasData: true, data: (final runtime, final scope)) =>
          _buildApp(runtime, scope),
        _ => widget.loading ?? const _DefaultLoading(),
      },
    );
  }

  Widget _buildError(Object error, StackTrace? stackTrace) {
    final failure = error is BoorusamaBootstrapFailure ? error : null;

    return ProviderScope(
      overrides: [
        deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
      ],
      child: MaterialApp(
        theme: ThemeData.dark(),
        debugShowCheckedModeBanner: false,
        home: AppFailedToInitialize(
          error: failure?.error ?? error,
          stackTrace: failure?.stackTrace ?? stackTrace,
          logs: failure?.logs ?? '',
          crashReportWriter: widget.crashReportWriter,
        ),
      ),
    );
  }

  Widget _buildApp(
    BoorusamaRuntime runtime,
    BoorusamaRuntimeScope? scope,
  ) {
    return BoorusamaAppScope(
      runtime: runtime,
      runtimeScope: scope,
      child: BoorusamaExternalEffects(
        child: _UiReady(
          onReady: widget.onUiReady,
          child: const BoorusamaCoreApp(),
        ),
      ),
    );
  }
}

class _DefaultLoading extends StatelessWidget {
  const _DefaultLoading();

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

class _UiReady extends StatefulWidget {
  const _UiReady({required this.onReady, required this.child});

  final VoidCallback? onReady;
  final Widget child;

  @override
  State<_UiReady> createState() => _UiReadyState();
}

class _UiReadyState extends State<_UiReady> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onReady?.call();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
