import 'package:flutter/services.dart';

import 'storage.dart';

/// Uses persisted SAF document-tree grants; content URIs never become paths.
final class AndroidMiteMiteStorage implements MiteMitePayloadStorage {
  AndroidMiteMiteStorage(
    this.location, {
    this.channel = const MethodChannel('boorusama/mitemite'),
    this.backgroundReads = false,
  }) {
    final uri = Uri.tryParse(location);
    if (uri == null ||
        uri.scheme != 'content' ||
        uri.host.isEmpty ||
        uri.pathSegments.length != 2 ||
        uri.pathSegments.first != 'tree') {
      throw const FormatException(
        'A persisted document-tree grant is required',
      );
    }
  }
  static Future<String> privateDataDirectory({
    MethodChannel channel = const MethodChannel('boorusama/mitemite'),
  }) async {
    final value = await channel.invokeMethod<Object?>('privateDataDirectory');
    if (value is! String ||
        !value.startsWith('/') ||
        value.contains('\u0000')) {
      throw const FormatException('Private sync storage is unavailable');
    }
    return value;
  }

  final String location;
  final MethodChannel channel;
  final bool backgroundReads;

  AndroidMiteMiteStorage forBackgroundReads() =>
      AndroidMiteMiteStorage(location, channel: channel, backgroundReads: true);

  Future<T?> _call<T>(
    String method,
    String path, [
    Map<String, Object?> args = const {},
  ]) async {
    if (!isSafeSyncPath(path, root: true)) {
      throw const FormatException('Unsafe sync path');
    }
    try {
      return await channel.invokeMethod<T>(method, {
        'location': location,
        'path': path,
        if (backgroundReads &&
            (method == 'list' || method == 'read' || method == 'copyPayload'))
          'backgroundRead': true,
        ...args,
      });
    } on PlatformException catch (error) {
      if (error.code == 'sync_invalid_payload') {
        throw const FormatException('Sync payload verification failed');
      }
      rethrow;
    }
  }

  @override
  Future<List<String>> list(String path) async {
    final names = await _call<List<dynamic>>('list', path);
    if (names == null ||
        names.toSet().length != names.length ||
        names.length > miteMiteMaxEntries ||
        names.any(
          (name) =>
              name is! String || name.contains('/') || !isSafeSyncPath(name),
        )) {
      throw const FormatException('Invalid SAF directory listing');
    }
    return names.cast<String>();
  }

  @override
  Future<Uint8List?> read(
    String path, {
    int maxBytes = miteMiteMaxBytes,
  }) async {
    if (maxBytes < 0 || maxBytes > miteMiteMaxBytes) {
      throw ArgumentError.value(maxBytes);
    }
    final bytes = await _call<Uint8List>('read', path, {'maxBytes': maxBytes});
    if (bytes != null && bytes.length > maxBytes) {
      throw const FormatException('SAF read exceeds limit');
    }
    return bytes;
  }

  @override
  Future<void> writeImmutable(String path, Uint8List bytes) async {
    if (bytes.length > miteMiteMaxBytes) {
      throw const FormatException('SAF write exceeds limit');
    }
    if (await _call<bool>('writeImmutable', path, {'bytes': bytes}) != true) {
      throw StateError('SAF publication failed');
    }
  }

  @override
  Future<bool> copyPayload(
    String path, {
    String? destination,
    required int length,
    required String sha256,
  }) async {
    validateMiteMitePayload(path, length, sha256);
    return await _call<bool>('copyPayload', path, {
          'destination': destination,
          'length': length,
          'sha256': sha256,
        }) ??
        (throw StateError('SAF payload verification failed'));
  }

  @override
  Future<void> writePayload(
    String path, {
    required String sourcePath,
    required int length,
    required String sha256,
  }) async {
    validateMiteMitePayload(path, length, sha256);
    if (await _call<bool>('writePayload', path, {
          'sourcePath': sourcePath,
          'length': length,
          'sha256': sha256,
        }) !=
        true) {
      throw StateError('SAF publication failed');
    }
  }

  @override
  Future<void> deleteOwnedDirectory(
    String path, {
    required String owner,
  }) async {
    if (!isOwnedSyncDirectoryPath(path, owner)) {
      throw const FormatException('Unsafe sync cleanup path');
    }
    if (await _call<bool>('deleteOwnedDirectory', path, {'owner': owner}) !=
        true) {
      throw StateError('SAF cleanup failed');
    }
  }

  @override
  Future<void> deleteOwnedRevision(String path, {required String owner}) async {
    if (!isOwnedSyncRevisionPath(path, owner)) {
      throw const FormatException('Unsafe retention path');
    }
    if (await _call<bool>('deleteOwnedRevision', path, {'owner': owner}) !=
        true) {
      throw StateError('SAF retention failed');
    }
  }
}
