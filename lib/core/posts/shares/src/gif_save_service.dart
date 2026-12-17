import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../foundation/filesystem.dart';
import '../../../configs/manage/providers.dart';
import '../../../settings/providers.dart';

final gifSaveServiceProvider = Provider<GifSaveService>(
  (ref) => GifSaveService(
    resolveDirectory: () async {
      final profile = ref
          .read(currentReadOnlyBooruConfigDownloadProvider)
          .location;
      final global = ref.read(settingsProvider).downloadPath;
      final configured = profile != null && profile.isNotEmpty
          ? profile
          : global;
      if (configured != null && configured.isNotEmpty) return configured;
      final directory = await ref.read(appFileSystemProvider).getDownloadPath();
      if (directory == null) {
        throw const FileSystemException('Download folder unavailable');
      }
      return directory;
    },
  ),
  dependencies: [currentReadOnlyBooruConfigDownloadProvider, settingsProvider],
);

class GifSaveService {
  const GifSaveService({required this.resolveDirectory});
  final Future<String> Function() resolveDirectory;
  static const _channel = MethodChannel('boorusama/gif_save');
  static var _nextRequest = 0;
  static final _progress = <int, void Function(double?)>{};

  static Future<void> _onProgress(MethodCall call) async {
    if (call.method != 'saveProgress') return;
    if (call.arguments case {
      'requestId': final int request,
      'written': final int written,
      'total': final int total,
    }) {
      if (total == 0) {
        _progress[request]?.call(null);
      } else if (total > 0 && written >= 0 && written <= total) {
        _progress[request]?.call(written / total);
      }
    }
  }

  Future<bool> save(
    String path,
    String fileName, {
    bool Function()? canSave,
    void Function(double?)? onProgress,
  }) async {
    final directory = await resolveDirectory();
    if (canSave?.call() == false) return false;
    final request = onProgress == null ? null : _nextRequest++;
    if (request != null) {
      if (_progress.isEmpty) _channel.setMethodCallHandler(_onProgress);
      _progress[request] = onProgress!;
    }
    try {
      return await _channel.invokeMethod<bool>('saveToDirectory', {
            'source': path,
            'name': fileName,
            'directory': directory,
            'requestId': ?request,
          }) ??
          false;
    } finally {
      if (request != null) {
        _progress.remove(request);
        if (_progress.isEmpty) _channel.setMethodCallHandler(null);
      }
    }
  }
}
