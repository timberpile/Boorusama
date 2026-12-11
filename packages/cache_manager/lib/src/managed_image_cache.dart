import 'dart:typed_data';

import 'cache_manager.dart';
import 'completed_media_transfer.dart';

/// Application image storage. Video continues to use ImageCacheManager directly.
abstract class ManagedImageCacheManager implements ImageCacheManager {
  Object get cacheDomain;
  Future<void> touch(String key);
  Future<ImageCacheFileLease?> acquireFile(String key, {Duration? maxAge});
  Future<ImageCacheWriteSession> beginFileWrite(String key);
  Future<void> setMaxBytes(int bytes);
  Future<ImageCacheStats> getStats();
}

/// Optional transfer evidence for existing cache entries. Lookups use the
/// cache index and file stat rather than loading the payload.
abstract interface class ImageTransferCache {
  Stream<String> get completedTransferKeys;
  Future<CompletedMediaTransfer?> getCompletedTransfer(String key);
}

typedef CachedImageRead = ({Uint8List bytes, CompletedMediaTransfer? transfer});

/// Optional read of bytes and transfer evidence from one committed generation.
abstract interface class ImageCacheTransferReader implements ImageCacheManager {
  Future<CachedImageRead?> readCachedImage(String key, {Duration? maxAge});
}

abstract class ImageCacheFileLease {
  String get path;
  bool get isRetained;
  Future<void> release();
}

abstract interface class ImageTransferWrite {
  void recordCompletedTransfer(CompletedMediaTransfer transfer);
}

abstract class ImageCacheWriteSession {
  String get stagedPath;

  /// Saves owned transport bytes through this session's admission epoch.
  /// Byte callers need no platform file API or persistent file lease.
  Future<void> saveBytes(Uint8List bytes);
  Future<ImageCacheFileLease> commit();
  Future<void> abort();
}

class ImageCacheStats {
  const ImageCacheStats({
    required this.retainedBytes,
    required this.retainedFileCount,
  });
  final int retainedBytes;
  final int retainedFileCount;
}
