// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'package:boorusama/core/app.dart';
import 'package:boorusama/core/app_scope.dart';
import 'package:boorusama/core/bootstrap/boorusama_bootstrap.dart';
import 'package:boorusama/core/bootstrap/boorusama_runtime.dart';
import 'package:boorusama/core/bootstrap/bootstrap_host.dart';
import 'package:boorusama/core/bootstrap/production_boorusama_bootstrap.dart';
import 'package:boorusama/foundation/boot/crash_report_writer.dart';
import 'package:boorusama/foundation/filesystem.dart';

import '../../support/boorusama_test_runtime.dart';

void main() {
  _testWidgetsRestoringErrorBuilder(
    'renders the app after bootstrap succeeds',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: BoorusamaBootstrapHost(
            bootstrap: _ImmediateBootstrap(createTestBoorusamaRuntime()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BoorusamaCoreApp), findsOneWidget);
    },
  );

  _testWidgetsRestoringErrorBuilder(
    'renders its loading widget while bootstrap is pending',
    (
      tester,
    ) async {
      final completer = Completer<BoorusamaRuntime>();
      await tester.pumpWidget(
        MaterialApp(
          home: BoorusamaBootstrapHost(
            bootstrap: _DeferredBootstrap(completer),
            loading: const Text('Loading test'),
          ),
        ),
      );

      expect(find.text('Loading test'), findsOneWidget);
      completer.complete(createTestBoorusamaRuntime());
      await tester.pumpAndSettle();

      expect(find.byType(BoorusamaCoreApp), findsOneWidget);
    },
  );

  _testWidgetsRestoringErrorBuilder(
    'Android UI waits for startup cache clearing and opens if the cache is unavailable',
    (tester) async {
      final state = createTestBoorusamaRuntime().initialState;
      final runtime = createTestBoorusamaRuntime(
        initialState: BoorusamaInitialState(
          initialConfig: state.initialConfig,
          configs: state.configs,
          settings: state.settings.copyWith(clearImageCacheOnStartup: true),
          developerOptions: state.developerOptions,
        ),
      );
      final fileSystem = _StartupCacheFileSystem();
      final bootstrap = ProductionBoorusamaBootstrap(
        fileSystem: fileSystem,
        iapFactory: runtime.dependencies.iapFactory,
      );
      final scope = BoorusamaRuntimeScope(runtime, beforeRetire: (_) async {});
      addTearDown(() => scope.active?.dispose());
      const loadingKey = ValueKey('waiting-for-startup-cache');
      await tester.pumpWidget(
        BoorusamaBootstrapHost(
          bootstrap: bootstrap,
          runtimeScope: bootstrap.prepareAndroidUi(runtime).then((_) => scope),
          loading: const SizedBox(key: loadingKey),
        ),
      );

      expect(find.byKey(loadingKey), findsOneWidget);
      expect(find.byType(BoorusamaCoreApp), findsNothing);

      fileSystem.temporaryPath.complete(null);
      await tester.pumpAndSettle();

      expect(find.byType(BoorusamaCoreApp), findsOneWidget);
    },
  );

  _testWidgetsRestoringErrorBuilder(
    'renders the crash report UI when bootstrap fails',
    (
      tester,
    ) async {
      final writer = _RecordingCrashReportWriter();
      await tester.pumpWidget(
        MaterialApp(
          home: BoorusamaBootstrapHost(
            bootstrap: _FailingBootstrap(),
            crashReportWriter: writer,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('error=StateError'), findsOneWidget);
      expect(find.textContaining('test failure'), findsNothing);
      await tester.tap(find.byIcon(Icons.download));
      await tester.pump();

      expect(writer.savedData, contains('known test log'));
      expect(writer.savedData, contains('error=StateError'));
      expect(writer.savedData, isNot(contains('test failure')));
    },
  );
}

void _testWidgetsRestoringErrorBuilder(
  String description,
  WidgetTesterCallback callback,
) {
  testWidgets(description, (tester) async {
    final originalBuilder = ErrorWidget.builder;
    try {
      await callback(tester);
    } finally {
      ErrorWidget.builder = originalBuilder;
    }
  });
}

final class _ImmediateBootstrap implements BoorusamaBootstrap {
  const _ImmediateBootstrap(this.runtime);

  final BoorusamaRuntime runtime;

  @override
  Future<BoorusamaRuntime> initialize() async => runtime;
}

final class _DeferredBootstrap implements BoorusamaBootstrap {
  const _DeferredBootstrap(this.completer);

  final Completer<BoorusamaRuntime> completer;

  @override
  Future<BoorusamaRuntime> initialize() => completer.future;
}

final class _FailingBootstrap implements BoorusamaBootstrap {
  @override
  Future<BoorusamaRuntime> initialize() {
    final failure = BoorusamaBootstrapFailure(
      error: StateError('test failure'),
      stackTrace: StackTrace.current,
      logs: 'known test log',
    );
    return Future<BoorusamaRuntime>.error(failure, failure.stackTrace);
  }
}

final class _RecordingCrashReportWriter implements CrashReportWriter {
  String? savedData;

  @override
  Future<void> save(BuildContext context, String data) {
    savedData = data;
    return Future.value();
  }
}

final class _StartupCacheFileSystem extends Fake implements AppFileSystem {
  final temporaryPath = Completer<String?>();

  @override
  Future<String?> getTemporaryPath() => temporaryPath.future;
}
