import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:boorusama/core/backups/export_import/clipboard/export_clipboard_service.dart';
import 'package:boorusama/foundation/clipboard.dart';
import 'package:boorusama/foundation/filesystem.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _RecordingFileSystem fs;
  late _MemoryClipboard clipboard;
  late ExportClipboardService service;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('export_clipboard_');
    fs = _RecordingFileSystem(directory);
    clipboard = _MemoryClipboard();
    service = ExportClipboardService(fs: fs, clipboard: clipboard);
  });
  tearDown(() => directory.delete(recursive: true));

  test('clipboard Base64 round trips the exact bsexport bytes', () async {
    final source = '${directory.path}/source.bsexport';
    await fs.writeBytes(source, Uint8List.fromList([0, 1, 2, 250, 255]));

    expect(
      await service.copy(
        source,
        containsCredentials: false,
        confirmSensitiveCopy: () async => fail('Unexpected confirmation'),
      ),
      ExportClipboardCopyResult.copied,
    );
    final restored = await service.importTextToTemporaryFile(
      (await service.readText())!,
    );

    expect(await fs.readBytes(restored.path), await fs.readBytes(source));
    expect(clipboard.value, startsWith(kExportClipboardPrefix));
    expect(clipboard.sensitive, isFalse);
    await restored.dispose();
    expect(await fs.directoryExists(restored.directoryPath), isFalse);
  });

  for (final (label, prefix) in [
    ('raw', ''),
    ('prefixed', kExportClipboardPrefix),
    ('prefixed with CRLF', 'BOORUSAMA-EXPORT:1\r\n'),
  ]) {
    test(
      'decodes manual $label text',
      () async {
        final bytes = [0, 1, 2, 250, 255];
        final input = await service.importTextToTemporaryFile(
          ' \t\n$prefix${base64Encode(bytes)}\r\n ',
        );
        expect(await fs.readBytes(input.path), bytes);
        expect(clipboard.readCount, 0);
        await input.dispose();
      },
    );
  }

  test('bounds encoded text and accepts surrounding whitespace', () async {
    final raw = 'A' * kExportClipboardMaxEncodedBytes;
    final input = await service.importTextToTemporaryFile(' \n$raw\r\n ');
    expect(await fs.fileSize(input.path), 3 * raw.length ~/ 4);
    await input.dispose();
    final budget = raw.length - kExportClipboardPrefix.length;
    final whitespace = budget % 4;
    final prefixed = '$kExportClipboardPrefix${'A' * (budget - whitespace)}';
    final wrapped = await service.importTextToTemporaryFile(
      ' \t$prefixed\r\n ',
    );
    await wrapped.dispose();
    for (final oversized in ['$raw!', '${prefixed}AAAA']) {
      await expectLater(
        service.importTextToTemporaryFile(oversized),
        throwsA(ExportTextError.tooLarge),
      );
    }
    expect(directory.listSync(), isEmpty);
  });

  test('typed validation failures contain no submitted text', () async {
    for (final (text, error) in const [
      (' \t\n', ExportTextError.empty),
      ('$kExportClipboardPrefix\t ', ExportTextError.empty),
      ('BOORUSAMA-EXPORT:2\ncHJpdmF0ZQ==', ExportTextError.unsupportedVersion),
      ('BOORUSAMA-EXPORT:1', ExportTextError.unsupportedVersion),
      ('not valid private text!', ExportTextError.invalidBase64),
      ('dGVzdA%3D%3D', ExportTextError.invalidBase64),
    ]) {
      await expectLater(
        service.importTextToTemporaryFile(text),
        throwsA(error),
      );
    }
    expect(directory.listSync(), isEmpty);
  });

  test(
    'removes partial files when writing the temporary package fails',
    () async {
      fs.failWrite = true;
      await expectLater(
        service.importTextToTemporaryFile('dGVzdA=='),
        throwsA(isA<FileSystemException>()),
      );
      expect(directory.listSync(), isEmpty);
    },
  );

  test('explicit read preserves custom MIME and plain-text fallback', () async {
    const channel = MethodChannel('com.timberpile.boorusama/export_clipboard');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    var plainReads = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      expect(call.method, 'Clipboard.getData');
      plainReads++;
      return {'text': 'cGxhaW4='};
    });
    String? typedText = '${kExportClipboardPrefix}dHlwZWQ=';
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'readExport');
      expect(call.arguments, {
        'mimeType': AppClipboard.exportMimeType,
        'uti': AppClipboard.exportUti,
      });
      return typedText;
    });
    final platformService = ExportClipboardService(
      fs: fs,
      clipboard: const AppExportClipboardPort(),
    );
    expect(await platformService.readText(), typedText);
    expect(plainReads, 0);
    typedText = null;
    expect(await platformService.readText(), 'cGxhaW4=');
    expect(plainReads, 1);
  });

  test(
    'sensitive copy confirms every time before reading or writing',
    () async {
      final source = '${directory.path}/source.bsexport';
      await fs.writeBytes(source, Uint8List.fromList([0, 1, 2]));
      clipboard.value = 'previous clip';

      expect(
        await service.copy(
          source,
          containsCredentials: true,
          confirmSensitiveCopy: () async {
            expect(fs.payloadReads, 0);
            expect(clipboard.value, 'previous clip');
            return true;
          },
        ),
        ExportClipboardCopyResult.copied,
      );
      expect(fs.payloadReads, 1);
      expect(clipboard.sensitive, isTrue);
      expect(clipboard.value, '${kExportClipboardPrefix}AAEC');

      clipboard.value = 'new clip';
      expect(
        await service.copy(
          source,
          containsCredentials: true,
          confirmSensitiveCopy: () async => false,
        ),
        ExportClipboardCopyResult.cancelled,
      );
      expect(fs.payloadReads, 1);
      expect(clipboard.value, 'new clip');
    },
  );

  for (final sensitive in [false, true]) {
    test(
      'preserves the encoded size boundary with sensitive=$sensitive',
      () async {
        final source = '${directory.path}/boundary.bsexport';
        const maxBytes =
            ((kExportClipboardMaxEncodedBytes -
                    kExportClipboardPrefix.length) ~/
                4) *
            3;
        await fs.writeBytes(source, Uint8List(maxBytes));
        expect(await service.canCopy(source), isTrue);
        expect(
          await service.copy(
            source,
            containsCredentials: sensitive,
            confirmSensitiveCopy: () async => true,
          ),
          ExportClipboardCopyResult.copied,
        );
        final previous = clipboard.value;
        expect(
          previous!.length,
          maxBytes ~/ 3 * 4 + kExportClipboardPrefix.length,
        );

        await fs.writeBytes(source, Uint8List(maxBytes + 1));
        expect(await service.canCopy(source), isFalse);
        expect(
          await service.copy(
            source,
            containsCredentials: sensitive,
            confirmSensitiveCopy: () async => fail('Unexpected confirmation'),
          ),
          ExportClipboardCopyResult.tooLarge,
        );
        expect(clipboard.value, previous);
        expect(fs.payloadReads, 1);
      },
    );
  }

  test('copy rechecks size if the file grows during confirmation', () async {
    final source = '${directory.path}/source.bsexport';
    await fs.writeBytes(source, Uint8List(3));
    expect(
      await service.copy(
        source,
        containsCredentials: true,
        confirmSensitiveCopy: () async {
          await fs.writeBytes(source, Uint8List(800000));
          return true;
        },
      ),
      ExportClipboardCopyResult.tooLarge,
    );
    expect(clipboard.value, isNull);
  });

  test('a missing export produces a safe failure result', () async {
    expect(
      await service.copy(
        '${directory.path}/missing.bsexport',
        containsCredentials: true,
        confirmSensitiveCopy: () async => fail('Unexpected confirmation'),
      ),
      ExportClipboardCopyResult.failed,
    );
    expect(clipboard.value, isNull);
  });
}

final class _RecordingFileSystem extends IoFileSystem {
  _RecordingFileSystem(this.root);

  final Directory root;
  var payloadReads = 0;
  var failWrite = false;

  @override
  Future<String> createTempDirectory(String prefix) async =>
      (await root.createTemp(prefix)).path;

  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    await super.writeBytes(path, bytes);
    if (failWrite) throw const FileSystemException('Write interrupted');
  }

  @override
  Future<Uint8List> readBytes(String path) {
    payloadReads++;
    return super.readBytes(path);
  }
}

final class _MemoryClipboard implements ExportClipboardPort {
  String? value;
  var readCount = 0;
  bool? sensitive;

  @override
  Future<String?> read() async {
    readCount++;
    return value;
  }

  @override
  Future<void> write(String value, {required bool sensitive}) async {
    this.value = value;
    this.sensitive = sensitive;
  }
}
