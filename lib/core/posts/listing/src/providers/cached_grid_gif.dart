import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cache_manager/cache_manager.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../content/content_access.dart';

// Yield between bounded batches so long cached animations remain eligible
// without monopolizing the event queue while validation is pending.
const _gridGifValidationBatchFrames = 16;

// Never keep media alive for validation. A visible image or Flutter's image
// cache may still own the immutable bytes when the Timeline becomes current.
final _verified =
    Expando<Map<(String, ContentAccessKey?), WeakReference<Uint8List>>>();
const _maxRecentGifs = 32;

typedef CachedGridGifRequest = ({
  ImageCacheManager manager,
  String url,
  int? originalSize,
  ContentAccessKey? access,
});

final cachedGridGifProvider = FutureProvider.autoDispose
    .family<Uint8List?, CachedGridGifRequest>((ref, request) {
      var cancelled = false;
      ref.onDispose(() => cancelled = true);
      return readCachedGridGif(
        request.manager,
        request.url,
        originalSize: request.originalSize,
        access: request.access,
        isCancelled: () => cancelled,
      );
    });

/// Own the cached bytes before choosing playback. Eviction after this read must
/// never turn a local autoplay decision into an automatic network download.
Future<Uint8List?> readCachedGridGif(
  ImageCacheManager manager,
  String url, {
  int? originalSize,
  ContentAccessKey? access,
  bool Function()? isCancelled,
}) async {
  bool cancelled() => isCancelled?.call() ?? false;
  try {
    if (cancelled()) return null;
    final key = manager.generateCacheKey(url);
    final cached = await manager.getCachedFileBytes(key);
    if (cancelled()) return null;
    final recent = _verified[manager] ??= {};
    final scope = (key, access);
    if (cached == null) {
      recent.remove(scope);
      return null;
    }
    if (originalSize != null && cached.length != originalSize) return null;
    if (!isCompleteGridGif(cached)) return null;

    // A cached buffer can be shared and mutable. Only a private snapshot
    // can serve as evidence that these exact bytes passed every frame.
    final bytes = Uint8List.fromList(cached).asUnmodifiableView();
    final previous = recent[scope]?.target;
    if (previous != null &&
        previous.length == bytes.length &&
        await _sameBytes(previous, bytes, cancelled)) {
      return cancelled() ? null : previous;
    }
    if (cancelled()) return null;
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 1,
      targetHeight: 1,
    );
    try {
      if (codec.frameCount < 1) {
        return null;
      }
      // A valid first frame does not prove later LZW payloads can decode.
      for (var index = 0; index < codec.frameCount; index++) {
        if (index > 0 && index % _gridGifValidationBatchFrames == 0) {
          await Future<void>(() {});
        }
        if (cancelled()) return null;
        final frame = await codec.getNextFrame();
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
    if (cancelled()) return null;
    recent.remove(scope);
    if (recent.length >= _maxRecentGifs) recent.remove(recent.keys.first);
    recent[scope] = WeakReference(bytes);
    return bytes;
  } on Object {
    return null;
  }
}

// Both private copies are aligned. Compare complete words, then the tail.
// Yield between bounded chunks so route changes can cancel a large probe.
Future<bool> _sameBytes(
  Uint8List a,
  Uint8List b,
  bool Function() cancelled,
) async {
  const chunk = 256 * 1024;
  final end = a.length - a.length % 4;
  for (var start = 0; start < end; start += chunk) {
    if (start > 0) {
      await Future<void>(() {});
      if (cancelled()) return false;
    }
    final stop = (start + chunk).clamp(0, end);
    if (!listEquals(
      Uint32List.sublistView(a, start, stop),
      Uint32List.sublistView(b, start, stop),
    )) {
      return false;
    }
  }
  return listEquals(
    Uint8List.sublistView(a, end),
    Uint8List.sublistView(b, end),
  );
}

/// Validate GIF block structure and the final trailer; decoding is separate.
/// The cache's committed-file checks exclude staged/truncated cache generations.
bool isCompleteGridGif(Uint8List bytes) {
  if (bytes.length < 14) return false;
  final header = String.fromCharCodes(bytes.take(6));
  if (header != 'GIF87a' && header != 'GIF89a') return false;
  int word(int offset) => bytes[offset] | (bytes[offset + 1] << 8);
  if (word(6) == 0 || word(8) == 0) return false;
  var offset = 13;
  if (bytes[10] & 0x80 != 0) {
    offset += 3 * (1 << ((bytes[10] & 7) + 1));
  }
  var images = 0;
  bool subBlocks({bool requireData = false}) {
    var hasData = false;
    while (offset < bytes.length) {
      final size = bytes[offset++];
      if (size == 0) return !requireData || hasData;
      hasData = true;
      offset += size;
      if (offset > bytes.length) return false;
    }
    return false;
  }

  while (offset < bytes.length) {
    switch (bytes[offset++]) {
      case 0x3b:
        // Some complete GIF files are zero-padded after the trailer. The
        // encoded length still includes that padding for original-size checks.
        if (images == 0) return false;
        while (offset < bytes.length) {
          if (bytes[offset++] != 0) return false;
        }
        return true;
      case 0x21:
        if (offset >= bytes.length) return false;
        offset++; // Extension label; its payload is a sequence of sub-blocks.
        if (!subBlocks()) return false;
      case 0x2c:
        if (offset + 9 > bytes.length) return false;
        if (word(offset + 4) == 0 || word(offset + 6) == 0) return false;
        final packed = bytes[offset + 8];
        offset += 9;
        if (packed & 0x80 != 0) offset += 3 * (1 << ((packed & 7) + 1));
        if (offset >= bytes.length) return false;
        final codeSize = bytes[offset++];
        if (codeSize < 2 || codeSize > 8 || !subBlocks(requireData: true)) {
          return false;
        }
        images++;
      default:
        return false;
    }
  }
  return false;
}
