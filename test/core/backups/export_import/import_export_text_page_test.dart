import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:boorusama/core/backups/export_import/clipboard/export_clipboard_service.dart';
import 'package:boorusama/core/backups/export_import/clipboard/import_export_text_page.dart';
import 'package:boorusama/core/backups/export_import/export/export_flow_notifier.dart';
import 'package:boorusama/core/backups/export_import/export/export_flow_page.dart';
import 'package:boorusama/core/backups/export_import/export_import_page.dart';
import 'package:boorusama/core/backups/export_import/import/import_flow_notifier.dart';
import 'package:boorusama/core/backups/export_import/import/import_flow_page.dart';
import 'package:boorusama/core/backups/export_import/models/export_selection.dart';
import 'package:boorusama/core/backups/export_import/models/import_action.dart';
import 'package:boorusama/core/backups/export_import/package/export_package_writer.dart';
import 'package:boorusama/core/backups/export_import/sources/legacy_json_source_adapter.dart';
import 'package:boorusama/core/backups/sources/providers.dart';
import 'package:boorusama/core/backups/types/backup_registry.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/debug/src/logging/app_logger.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/info/package_info.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

void main() {
  late _FileSystem fs;
  late _Clipboard clipboard;
  final input = find.byType(TextField);
  final read = find.text('Read Clipboard');
  final submit = find.widgetWithText(FilledButton, 'Import');

  setUp(() {
    final root = Directory.systemTemp.createTempSync('import_export_text_');
    fs = _FileSystem(root);
    clipboard = _Clipboard();
    addTearDown(() => root.deleteSync(recursive: true));
  });

  Future<void> openEditor(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appFileSystemProvider.overrideWithValue(fs),
          exportClipboardServiceProvider.overrideWithValue(
            ExportClipboardService(fs: fs, clipboard: clipboard),
          ),
          ...overrides,
        ],
        child: const BooruLocalization(
          child: MaterialApp(home: ExportImportPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(clipboard.reads, 0);
    await tester.tap(find.text('Import from Text'));
    await tester.pumpAndSettle();
    expect(clipboard.reads, 0);
    expect(find.byType(ImportFlowPage), findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(fs.root.listSync(), isEmpty);
  }

  testWidgets('reads only on request and submits edits from the field', (
    tester,
  ) async {
    final notifier = _RecordingImport();
    clipboard.result = () async => '${kExportClipboardPrefix}b2xk';
    await openEditor(
      tester,
      overrides: [importFlowProvider.overrideWith(() => notifier)],
    );
    final field = tester.widget<TextField>(input);
    expect(field.autofillHints, isNull);
    expect(field.enableIMEPersonalizedLearning, isFalse);

    await tester.tap(read);
    await tester.pumpAndSettle();
    expect(clipboard.reads, 1);
    expect(tester.widget<TextField>(input).controller!.text, endsWith('b2xk'));
    expect(notifier.loaded, isNull);
    expect(fs.root.listSync(), isEmpty);

    await tester.enterText(input, ' \n${kExportClipboardPrefix}ZWRpdGVk\n');
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.byType(ImportFlowPage), findsOneWidget);
    expect(notifier.loaded, 'edited');
    expect(clipboard.reads, 1);
    expect(clipboard.writes, 0);
    expect(fs.root.listSync(), isEmpty);
  });

  testWidgets('shows editable input errors and keeps text on read failure', (
    tester,
  ) async {
    await openEditor(tester);
    await tester.tap(read);
    await tester.pumpAndSettle();
    expect(find.text('The clipboard has no text to import.'), findsOneWidget);

    for (final (text, error) in const [
      (' ', 'Enter or paste your export text.'),
      (
        'private-text!',
        'This text isn’t a valid export. Check that you copied the whole export.',
      ),
      (
        'BOORUSAMA-EXPORT:2\ndGVzdA==',
        'This version of export text isn’t supported.',
      ),
    ]) {
      await tester.enterText(input, text);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text(error), findsOneWidget);
      expect(find.byType(ImportFlowPage), findsNothing);
      expect(tester.widget<TextField>(input).controller!.text, text);
      expect(fs.root.listSync(), isEmpty);
    }

    clipboard.result = () async => throw StateError('private exception detail');
    await tester.tap(read);
    await tester.pumpAndSettle();
    expect(find.textContaining('Couldn’t read the clipboard'), findsOneWidget);
    expect(find.textContaining('private exception detail'), findsNothing);
    expect(
      tester.widget<TextField>(input).controller!.text,
      'BOORUSAMA-EXPORT:2\ndGVzdA==',
    );
  });

  testWidgets('back discards an outstanding clipboard read', (tester) async {
    final result = Completer<String?>();
    clipboard.result = () => result.future;
    await openEditor(tester);
    await tester.tap(read);
    await tester.pump();
    expect(clipboard.reads, 1);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    result.complete('cHJpdmF0ZQ==');
    await tester.pump();
    expect(find.byType(ImportFlowPage), findsNothing);
    await tester.tap(find.text('Import from Text'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(clipboard.reads, 1);
    expect(fs.root.listSync(), isEmpty);
  });

  testWidgets('back during temporary-file creation removes the input', (
    tester,
  ) async {
    final release = fs.releaseWrite = Completer<void>();
    await openEditor(tester);
    await tester.enterText(input, 'dGVzdA==');
    await tester.tap(submit);
    await tester.pump();
    expect(fs.root.listSync(), hasLength(1));
    await tester.pageBack();
    await tester.pumpAndSettle();
    release.complete();
    await tester.pump();
    expect(fs.inputDeleted.isCompleted, isTrue);
    expect(fs.root.listSync(), isEmpty);
    expect(find.byType(ImportFlowPage), findsNothing);
  });

  for (final valid in [false, true]) {
    testWidgets(
      valid
          ? 'a credential export reaches real review and back leaves profiles untouched'
          : 'an invalid package uses the safe review error and removes staging',
      (tester) async {
        const diskChannel = MethodChannel('disk_space_2');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(diskChannel, (_) async => 100000.0);
        addTearDown(
          () => messenger.setMockMethodCallHandler(diskChannel, null),
        );
        final logger = AppLogger();
        addTearDown(logger.dispose);
        final profiles = <BooruConfig>[];
        final profileRepo = _Profiles(profiles);
        await openEditor(
          tester,
          overrides: [
            loggerProvider.overrideWithValue(logger),
            appVersionProvider.overrideWith((ref) => null),
            settingsNotifierProvider.overrideWith(
              () => SettingsNotifier(Settings.defaultSettings),
            ),
            booruConfigProvider.overrideWith(
              () => BooruConfigNotifier(initialConfigs: profiles),
            ),
            booruConfigRepoProvider.overrideWithValue(profileRepo),
            backupRegistryProvider.overrideWith(
              (ref) =>
                  BackupRegistry()
                    ..register(ref.read(booruConfigsBackupSourceProvider)),
            ),
            exportImportSourcesProvider.overrideWith(
              (ref) => [
                LegacyJsonSourceAdapter(
                  source: ref.read(booruConfigsBackupSourceProvider),
                  descriptor: const ExportSelectionDescriptor.collection(
                    id: 'profiles',
                  ),
                ),
              ],
            ),
            exportSelectionLabelsProvider.overrideWithValue(
              const ExportSelectionLabels(children: {}),
            ),
          ],
        );
        final text = valid
            ? (await tester.runAsync(() => _credentialExport(fs)))!
            : base64Encode(utf8.encode(_testSecret));
        await tester.enterText(input, '\n$text ');
        await tester.runAsync(() async {
          await tester.tap(submit);
          await tester.pump();
          await tester.pump();
          await fs.inputDeleted.future.timeout(const Duration(seconds: 30));
        });
        await tester.pumpAndSettle();
        expect(find.byType(ImportFlowPage), findsOneWidget);
        expect(find.textContaining(_testSecret), findsNothing);
        expect(logger.dump(), isNot(contains(_testSecret)));
        expect(logger.dump(), isNot(contains(text)));
        if (valid) {
          expect(
            find.text('This export contains profile credentials'),
            findsOneWidget,
          );
          final review = ProviderScope.containerOf(
            tester.element(find.byType(ImportFlowPage)),
          ).read(importFlowProvider);
          expect(review.preflight!.errors.map((error) => error.code), [
            'warnings_not_acknowledged',
          ]);
          expect(review.preflight!.validatedPlan, isNull);
          await tester.pageBack();
        } else {
          expect(find.text('This export could not be opened'), findsOneWidget);
          await tester.tap(find.text('Choose Another Export'));
        }
        await tester.pumpAndSettle();
        expect(find.byType(ExportImportPage), findsOneWidget);
        expect(find.byType(ImportExportTextPage), findsNothing);
        expect(clipboard.reads, 0);
        expect(clipboard.writes, 0);
        expect(profileRepo.profiles, isEmpty);
        await tester.runAsync(
          () => fs.stagingDeleted.future.timeout(const Duration(seconds: 30)),
        );
        expect(fs.root.listSync(), isEmpty);
      },
    );
  }
}

const _testSecret = 'synthetic-key-for-text-import-tests';

Future<String> _credentialExport(_FileSystem fs) async {
  final path = await ExportPackageWriter(fs: fs).write(
    ExportPackageBuild(
      createdAt: DateTime.utc(2026, 12),
      appVersion: '1.0.0',
      containsCredentials: true,
      sources: [
        ExportPackageSourceBuild(
          id: 'profiles',
          schemaVersion: 1,
          selection: const ExportNodeSelection.all('profiles'),
          recommendedAction: ImportAction.replace,
          parts: [
            ExportPackagePartBuild(
              path: 'sources/profiles/data.json',
              write: (path) => File(path).writeAsString(
                jsonEncode({
                  'version': 1,
                  'source': 'profiles',
                  'date': '2026-12-01T00:00:00.000Z',
                  'exportVersion': '1.0.0',
                  'data': [
                    {
                      ...BooruConfig.empty.toJson(),
                      'id': '00000000-0000-4000-8000-000000000001',
                      'booruId': BooruType.danbooru.id,
                      'name': 'Imported profile',
                      'url': 'https://example.test',
                      'login': 'synthetic-test-account',
                      'apiKey': _testSecret,
                    },
                  ],
                }),
              ),
            ),
          ],
        ),
      ],
    ),
    '${fs.root.path}/private-export',
  );
  final file = File(path);
  final text = base64Encode(await file.readAsBytes());
  await file.delete();
  return text;
}

class _Clipboard implements ExportClipboardPort {
  Future<String?> Function()? result;
  var reads = 0;
  var writes = 0;

  @override
  Future<String?> read() async {
    reads++;
    return result?.call();
  }

  @override
  Future<void> write(String value, {required bool sensitive}) async => writes++;
}

class _FileSystem extends IoFileSystem {
  _FileSystem(this.root);

  final Directory root;
  final inputDeleted = Completer<void>();
  final stagingDeleted = Completer<void>();
  Completer<void>? releaseWrite;

  @override
  Future<String> createTempDirectory(String prefix) async =>
      root.createTempSync(prefix).path;

  @override
  Future<String?> getTemporaryPath() async => root.path;

  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    File(path).writeAsBytesSync(bytes);
    await releaseWrite?.future;
  }

  @override
  Future<bool> directoryExists(String path) async =>
      Directory(path).existsSync();

  @override
  Future<void> deleteDirectory(String path, {bool recursive = false}) async {
    Directory(path).deleteSync(recursive: recursive);
    if (path.contains('/boorusama_clipboard_')) inputDeleted.complete();
    if (path.contains('/boorusama_import_')) stagingDeleted.complete();
  }
}

class _RecordingImport extends ImportFlowNotifier {
  String? loaded;

  @override
  Future<void> load(String path) async {
    loaded = File(path).readAsStringSync();
    state = const ImportFlowState(status: ImportFlowStatus.error);
  }
}

class _Profiles implements BooruConfigRepository {
  const _Profiles(this.profiles);

  final List<BooruConfig> profiles;

  @override
  Future<List<BooruConfig>> getAll() async => profiles;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
