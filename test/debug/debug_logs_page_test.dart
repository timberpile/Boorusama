import 'dart:async';

import 'package:boorusama/core/debug/data.dart';
import 'package:boorusama/core/debug/providers.dart';
import 'package:boorusama/core/debug/widgets.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:oktoast/oktoast.dart';

import '../support/fakes/memory_app_file_system.dart';

void main() {
  setUpAll(() => ensureI18nInitialized('en-US'));

  Future<void> mount(
    WidgetTester tester,
    AppLogger logger, {
    AppFileSystem? fileSystem,
  }) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(logger.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLoggerProvider.overrideWithValue(logger),
          if (fileSystem != null)
            appFileSystemProvider.overrideWithValue(fileSystem),
        ],
        child: BooruLocalization(
          child: OKToast(
            child: MaterialApp(
              builder: (context, child) => KurumiTheme(
                data: KurumiThemeData.fromMaterial(Theme.of(context)),
                child: MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
              ),
              home: const DebugLogsPage(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder searchField(String hint) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.hintText == hint,
  );

  String? clipboardText;
  void expectContainsOnlyMatchingRecord(String text) {
    expect(text, contains('recordScope: filtered'));
    expect(text, contains('recordCount: 1'));
    expect(text, contains('[warning][Network][request_rejected]'));
    expect(text, isNot(contains('Backup')));
    expect(text, isNot(contains('PRIVATE')));
    expect(text, isNot(contains('ReQuEsT')));
  }

  testWidgets('shows newest timestamps first, including newly published logs', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 2);
    final logger = AppLogger(now: () => now);
    final buffered = logger.captureEntry('Buffered', 'Captured earlier')!;
    now = now.add(const Duration(seconds: 1));
    logger
      ..info('Earlier', 'Published first')
      ..info('Same time', 'Published second')
      ..publishEntries([buffered]);
    await mount(tester, logger);

    double rowTop(String service) =>
        tester.getTopLeft(find.text('Info · $service')).dy;

    expect(rowTop('Same time'), lessThan(rowTop('Earlier')));
    expect(rowTop('Earlier'), lessThan(rowTop('Buffered')));

    now = now.add(const Duration(seconds: 1));
    logger.info('Latest', 'Published while the page is open');
    await tester.pumpAndSettle();
    expect(rowTop('Latest'), lessThan(rowTop('Same time')));
  });

  testWidgets('capture and sensitive options can be turned off from the page', (
    tester,
  ) async {
    final logger = AppLogger();
    await mount(tester, logger);
    final options = find.byTooltip('Log options');
    await tap(tester, options);
    await tap(tester, find.text('Capture Debug and Verbose for 15 minutes'));
    expect(find.text('Debug and Verbose capture active'), findsOneWidget);
    logger.verbose('Network', 'captured event');
    await tester.pumpAndSettle();
    expect(find.text('Verbose · Network'), findsOneWidget);
    await tap(tester, options);
    await tap(tester, find.text('Stop capture'));
    expect(find.text('Debug and Verbose capture active'), findsNothing);
    expect(find.text('Verbose · Network'), findsOneWidget);

    await tap(tester, options);
    await tap(tester, find.text('Include sensitive details'));
    expect(
      find.text('Sensitive details enabled for this session'),
      findsOneWidget,
    );
    logger.info('Network', 'safe', sensitiveMessage: 'PRIVATE_SENTINEL');
    await tester.pumpAndSettle();
    expect(logger.logs.last.message, 'PRIVATE_SENTINEL');
    await tap(tester, options);
    await tap(tester, find.text('Redact sensitive details'));
    expect(
      find.text('Sensitive details enabled for this session'),
      findsNothing,
    );
    expect(logger.logs.last.message, 'safe');
  });

  testWidgets(
    'service, severity and search combine and reset on a narrow page',
    (tester) async {
      final logger = AppLogger()
        ..logEvent(
          'Network',
          'http_failed',
          'Server rejected response',
          level: LogLevel.warning,
        )
        ..warn('Backup', 'Server unavailable')
        ..info('Network', 'Server reachable');
      await mount(tester, logger);
      await tap(tester, find.byTooltip('Service · All'));
      await tester.enterText(
        searchField('Search services'),
        'NET',
      );
      await tester.pumpAndSettle();
      expect(find.text('Backup'), findsNothing);
      await tap(tester, find.text('Network'));
      await tap(tester, find.byTooltip('Severity · All'));
      await tap(tester, find.text('Warning'));

      expect(find.text('Warning · Network · http_failed'), findsOneWidget);
      expect(find.text('Info · Network'), findsNothing);
      expect(find.text('Warning · Backup'), findsNothing);

      final search = searchField('Search logs');
      for (final query in ['hTtP_fAiLeD', 'nEtWoRk', 'rEjEcTeD']) {
        await tester.enterText(search, query);
        await tester.pumpAndSettle();
        expect(find.text('Warning · Network · http_failed'), findsOneWidget);
      }

      await tester.enterText(search, 'missing result');
      await tester.pumpAndSettle();
      expect(find.text('No matching logs'), findsOneWidget);
      await tap(tester, find.text('Reset filters'));
      expect(find.byTooltip('Service · All'), findsOneWidget);
      expect(find.byTooltip('Severity · All'), findsOneWidget);
      expect(find.text('Warning · Backup'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('clipboard and files use explicit all or filtered scopes', (
    tester,
  ) async {
    final fs = MemoryAppFileSystem();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final logger = AppLogger()
      ..logEvent(
        'Network',
        'request_rejected',
        'https://example.com/PRIVATE?tags=PRIVATE',
        level: LogLevel.warning,
        sensitiveMessage: 'PRIVATE',
      )
      ..info('Backup', 'Backup finished');
    await mount(tester, logger, fileSystem: fs);
    final field = searchField('Search logs');
    await tester.enterText(field, 'ReQuEsT');
    await tester.pumpAndSettle();

    Future<void> export(String action) async {
      await tap(tester, find.byTooltip('Export logs'));
      await tap(tester, find.text(action));
    }

    expect(find.textContaining('PRIVATE', findRichText: true), findsNothing);
    await export('Copy filtered');
    expectContainsOnlyMatchingRecord(clipboardText!);
    await export('Save filtered');
    await export('Copy all');
    expect(clipboardText, contains('recordScope: all'));
    expect(clipboardText, contains('recordCount: 2'));
    expect(clipboardText, contains('Backup finished'));
    await export('Save all');

    final files = await fs.listDirectory('/memory/downloads');
    expect(files, hasLength(2));
    final reports = await Future.wait(
      files.map((entry) => fs.readString(entry.path)),
    );
    expectContainsOnlyMatchingRecord(
      reports.singleWhere((report) => report.contains('recordScope: filtered')),
    );
    expect(
      reports.singleWhere((report) => report.contains('recordScope: all')),
      clipboardText,
    );
    await tester.pump(KurumiDurations.longToast);
  });

  testWidgets('pending saves respect redaction even if opt-in is re-enabled', (
    tester,
  ) async {
    final fs = _PendingLogFileSystem();
    final logger = AppLogger()
      ..setIncludeSensitiveDetails(true)
      ..info('Network', 'Safe report', sensitiveMessage: 'PRIVATE_SENTINEL');
    await mount(tester, logger, fileSystem: fs);
    await tap(tester, find.byTooltip('Export logs'));
    await tap(tester, find.text('Save all'));
    expect(fs.report, isNull);

    await tap(tester, find.byTooltip('Log options'));
    await tap(tester, find.text('Redact sensitive details'));
    await tap(tester, find.byTooltip('Log options'));
    await tap(tester, find.text('Include sensitive details'));
    logger.info(
      'Network',
      'New record',
      sensitiveMessage: 'NEW_PRIVATE_RECORD',
    );
    fs.downloadPath.complete('/memory/downloads');
    await tester.pumpAndSettle();

    expect(fs.report, contains('Safe report'));
    expect(fs.report, contains('sensitiveDetailsRedacted: true'));
    expect(fs.report, isNot(contains('PRIVATE')));
    expect(fs.report, isNot(contains('New record')));
    expect(fs.report, isNot(contains('SENSITIVE DETAILS INCLUDED')));
    await tester.pump(KurumiDurations.longToast);
  });

  testWidgets('filters fit with the keyboard open in landscape', (
    tester,
  ) async {
    await mount(tester, AppLogger());
    tester.view.physicalSize = const Size(640, 320);
    tester.view.viewInsets = const FakeViewPadding(bottom: 190);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

class _PendingLogFileSystem extends IoFileSystem {
  final downloadPath = Completer<String>();
  String? report;

  @override
  Future<String?> getDownloadPath() => downloadPath.future;

  @override
  Future<void> writeString(
    String path,
    String content, {
    bool flush = false,
  }) async {
    report = content;
  }
}
