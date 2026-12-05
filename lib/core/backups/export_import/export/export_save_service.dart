import 'dart:typed_data';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'export_filename.dart';

final androidExportSaveServiceProvider = Provider<AndroidExportSaveService>(
  (ref) => const AndroidExportSaveService(),
);

final class SavedStreamExport {
  const SavedStreamExport({
    required this.fileName,
    required this.byteLength,
    this.folderName,
  });

  final String fileName;
  final int byteLength;
  final String? folderName;
}

class AndroidExportSaveService {
  const AndroidExportSaveService();

  static const _channel = MethodChannel('boorusama/export_save');

  Future<bool> save(String source, {String? fileName}) async {
    if (fileName != null && normalizedExportFileName(fileName) != fileName) {
      throw ArgumentError.value(
        fileName,
        'fileName',
        'Invalid export file name',
      );
    }
    final directory = await _pickDirectory();
    if (directory == null) return false;
    final saved = await _channel.invokeMethod<String>('saveToDirectory', {
      'source': source,
      'directory': directory,
      'fileName': ?fileName,
    });
    if (saved == null) {
      throw PlatformException(code: 'export_save_failed');
    }
    return true;
  }

  Future<SavedStreamExport?> saveStream({
    required String fileName,
    required void Function() checkCancelled,
    required void Function() onFinalizing,
    required Future<void> Function(Future<void> Function(Uint8List)) produce,
  }) async {
    if (normalizedExportFileName(fileName) != fileName) {
      throw ArgumentError.value(
        fileName,
        'fileName',
        'Invalid export file name',
      );
    }
    final directory = await _pickDirectory();
    if (directory == null) return null;
    checkCancelled();
    await _channel.invokeMethod<void>('beginStreamingExport', {
      'directory': directory,
      'fileName': fileName,
    });
    try {
      const chunkSize = 256 * 1024;
      var bytesWritten = 0;
      Future<void> writeChunk(Uint8List bytes) async {
        checkCancelled();
        await _channel.invokeMethod<void>('writeStreamingExport', bytes);
        bytesWritten += bytes.length;
      }

      final buffer = BytesBuilder(copy: false);
      Future<void> flush() async {
        if (buffer.isNotEmpty) await writeChunk(buffer.takeBytes());
      }

      await produce((bytes) async {
        // Keep a bounded buffer and await provider writes for backpressure.
        if (bytes.length > chunkSize) {
          await flush();
          for (var start = 0; start < bytes.length; start += chunkSize) {
            final end = (start + chunkSize).clamp(0, bytes.length);
            await writeChunk(Uint8List.sublistView(bytes, start, end));
          }
        } else {
          buffer.add(bytes);
          if (buffer.length >= chunkSize) await flush();
        }
      });
      checkCancelled();
      await flush();
      checkCancelled();
      onFinalizing();
      final result = await _channel.invokeMapMethod<String, String>(
        'finishStreamingExport',
      );
      final name = result?['fileName'];
      if (name == null || name.trim().isEmpty) {
        throw PlatformException(code: 'export_save_failed');
      }
      return SavedStreamExport(
        fileName: name,
        byteLength: bytesWritten,
        folderName: result?['folderName'],
      );
    } catch (error, stack) {
      try {
        await _channel.invokeMethod<void>('abortStreamingExport');
      } on PlatformException {
        throw PlatformException(code: 'export_cleanup_failed');
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<String?> _pickDirectory() => FilePicker.getDirectoryPath(
    androidOptions: const FilePickerAndroidOptions(
      safOptions: AndroidSAFOptions(
        accessMode: AndroidSAFAccessMode.readWrite,
        persistGrant: false,
      ),
    ),
  );
}
