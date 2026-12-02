import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../export/export_flow_page.dart';
import '../import/import_flow_page.dart';
import 'export_clipboard_service.dart';

class ImportExportTextPage extends ConsumerStatefulWidget {
  const ImportExportTextPage({super.key});

  @override
  ConsumerState<ImportExportTextPage> createState() =>
      _ImportExportTextPageState();
}

class _ImportExportTextPageState extends ConsumerState<ImportExportTextPage> {
  final _controller = TextEditingController();
  var _busy = false;
  String? _error;

  bool get _isCurrent => mounted && (ModalRoute.isCurrentOf(context) ?? false);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.t.settings.backup_and_restore.export_import;
    return Scaffold(
      appBar: KurumiAppBar(title: Text(strings.import_from_text)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _controller,
              readOnly: _busy,
              minLines: 5,
              maxLines: 8,
              keyboardType: TextInputType.multiline,
              autocorrect: false,
              enableSuggestions: false,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              enableIMEPersonalizedLearning: false,
              // Export text can contain credentials. Exclude it from autofill.
              autofillHints: null,
              decoration: InputDecoration(
                labelText: strings.export_text,
                alignLabelWithHint: true,
                errorText: _error,
                errorMaxLines: 3,
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : _readClipboard,
                  child: Text(strings.read_clipboard),
                ),
                FilledButton(
                  onPressed: _busy ? null : _import,
                  child: Text(strings.apply_import),
                ),
              ],
            ),
            if (_busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _readClipboard() async {
    if (_busy) return;
    final strings = context.t.settings.backup_and_restore.export_import;
    _start();
    try {
      final text = await ref.read(exportClipboardServiceProvider).readText();
      if (!_isCurrent) return;
      if (text == null || text.isEmpty) {
        _error = strings.clipboard_empty;
      } else {
        _controller.text = text;
      }
    } catch (_) {
      if (_isCurrent) _error = strings.clipboard_read_failed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    if (_busy) return;
    final strings = context.t.settings.backup_and_restore.export_import;
    final navigator = Navigator.of(context);
    FocusScope.of(context).unfocus();
    _start();
    ClipboardExportFile? input;
    try {
      final package = input = await ref
          .read(exportClipboardServiceProvider)
          .importTextToTemporaryFile(_controller.text);
      if (!_isCurrent) return;

      var reviewBuilt = false;
      final route = MaterialPageRoute<void>(
        builder: (_) {
          reviewBuilt = true;
          return ImportFlowPage(
            packagePath: package.path,
            disposeInput: package.dispose,
          );
        },
      );
      navigator.pushReplacement(route);
      input = null;
      _controller.clear();
      // The review page normally owns cleanup once its widget is mounted.
      unawaited(
        route.completed.then((_) async {
          if (!reviewBuilt) await package.dispose();
        }),
      );
    } on ExportTextError catch (error) {
      if (!_isCurrent) return;
      _error = switch (error) {
        ExportTextError.empty => strings.export_text_empty,
        ExportTextError.tooLarge => strings.export_text_too_large,
        ExportTextError.unsupportedVersion => strings.export_text_unsupported,
        ExportTextError.invalidBase64 => strings.export_text_invalid,
      };
    } catch (_) {
      if (_isCurrent) _error = strings.invalid_export_title;
    } finally {
      await input?.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  void _start() => setState(() {
    _busy = true;
    _error = null;
  });
}
