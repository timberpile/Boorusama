import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/src/gen/strings.g.dart' show TranslationProvider;
import 'package:oktoast/oktoast.dart';

import 'package:boorusama/core/backups/export_import/export_import_page.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:boorusama/core/debug/src/logging/app_logger.dart';
import 'package:boorusama/foundation/picker.dart';
import 'package:boorusama/foundation/platform.dart';
import 'package:boorusama/core/backups/export_import/import/import_flow_page.dart';
import 'package:boorusama/core/settings/src/pages/backup_and_restore_page.dart';

void main() {
  for (final selection in [
    '/exports/shared.bsexport',
    '/exports/shared.zip',
    '/exports/wrong.json',
  ]) {
    testWidgets(
      'Android export import picker does not hide custom containers ($selection)',
      (tester) async {
        final picker = _RecordingPicker(selection);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              loggerProvider.overrideWithValue(AppLogger()),
              appFilePickerProvider.overrideWithValue(picker),
              appPlatformProvider.overrideWithValue(AppPlatform.android),
            ],
            child: OKToast(
              child: TranslationProvider(
                child: const MaterialApp(home: ExportImportPage()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Import File'));
        await tester.pumpAndSettle();
        expect(picker.custom, isFalse);
        expect(picker.extensions, isNull);
        if (selection.endsWith('.json')) {
          expect(find.byType(ImportFlowPage), findsNothing);
          expect(
            find.text(
              'This export could not be opened. Choose another export file.',
            ),
            findsOneWidget,
          );
        } else {
          expect(
            tester
                .widget<ImportFlowPage>(find.byType(ImportFlowPage))
                .packagePath,
            selection,
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
      },
    );
  }

  testWidgets('export and import actions are inside the system safe area', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: const MaterialApp(home: ExportImportPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.ancestor(of: find.byType(ListView), matching: find.byType(SafeArea)),
      findsOneWidget,
    );
  });

  testWidgets('nearby send asks before broadcasting private data', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: const MaterialApp(home: ExportImportPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    expect(find.text('Include private data?'), findsOneWidget);
    expect(find.text('Start Sending'), findsOneWidget);
  });

  testWidgets('settings opens directly on export and import actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: const MaterialApp(
            home: BackupAndRestorePage(includeAutomaticExports: false),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Create Export'), findsOneWidget);
  });
}

final class _RecordingPicker implements AppFilePicker {
  _RecordingPicker(this.path);
  final String path;
  bool? custom;
  List<String>? extensions;
  @override
  Future<String?> pickFile({
    List<String>? allowedExtensions,
    bool customFileType = false,
  }) async {
    custom = customFileType;
    extensions = allowedExtensions;
    return path;
  }

  @override
  Future<String?> pickDirectory({String? initialDirectory}) async => null;
}
