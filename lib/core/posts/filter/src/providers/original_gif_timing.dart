import 'dart:io';

import 'package:cache_manager/cache_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../configs/config/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../configs/network/providers.dart';
import '../../../../content/content_access.dart';
import '../../../../content/content_access_provider.dart';
import '../../../../http/client/providers.dart';
import '../../../../images/providers.dart';
import '../../../../local_media/local_media_providers.dart';
import '../../../../local_media/local_media_reference.dart';
import '../../../post/types.dart';
import '../../../shares/src/gif_export_contract.dart';
import '../../../shares/src/gif_output_inspection.dart';

/// Reads only the library original or a committed image-cache generation.
Future<double?> readOriginalGifTiming(
  T Function<T>(ProviderListenable<T>) read,
  Post post, {
  BooruConfigAuth? activeConfig,
  ContentAccessKey? access,
}) async {
  try {
    if (post.booruData case LocalMediaPostData(:final reference)) {
      final library = await read(localMediaLibraryProvider.future);
      final file = await library?.resolve(reference);
      return file == null
          ? null
          : await compute(_readTimingFile, (path: file.path, size: null));
    }

    final original = post.originalImageUrl;
    final size = post.detailFacts.originalByteSize;
    if (original.isEmpty ||
        (size != null && size > GifExportPlan.maxOutputBytes)) {
      return null;
    }
    final binding = access == null
        ? null
        : read(contentAccessContextProvider(access));
    if (access != null && binding == null) return null;
    final auth = binding?.config?.auth ?? activeConfig;
    final origin = post.origin;
    final matchesActive =
        auth != null &&
        origin.booruType == auth.booruType &&
        (origin.sourceHost.isEmpty ||
            origin.sourceHost == normalizePostSourceHost(auth.url));
    final config = matchesActive
        ? auth
        : switch (const PostOriginResolver().resolve(
            origin,
            read(orderedProfileConfigsProvider),
          )) {
            ResolvedPostOrigin(:final config) => config.auth,
            _ => null,
          };
    final resolved = config == null
        ? original
        : read(networkSettingsProvider(config))
              .resolveMedia(
                original,
                headers: read(httpHeadersProvider(config)),
                sourceUrl: config.url,
              )
              .url;
    final cache = read(defaultImageCacheManagerProvider);
    final key = cache.generateCacheKey(resolved);
    if (cache is ManagedImageCacheManager) {
      final lease = await cache.acquireFile(key);
      if (lease == null) return null;
      try {
        return await compute(_readTimingFile, (path: lease.path, size: size));
      } finally {
        await lease.release();
      }
    }
    final bytes = await cache.getCachedFileBytes(key);
    return bytes == null || (size != null && bytes.length != size)
        ? null
        : await compute(gifTimingFromBytes, bytes);
  } on Exception {
    return null;
  }
}

double? _readTimingFile(({String path, int? size}) input) {
  final file = File(input.path);
  final length = file.lengthSync();
  return length > GifExportPlan.maxOutputBytes ||
          (input.size != null && length != input.size)
      ? null
      : gifTimingFromBytes(file.readAsBytesSync());
}

/// A valid single-frame GIF is still media. A multiframe GIF with any
/// unspecified frame delay has no reliable loop duration.
double? gifTimingFromBytes(Uint8List bytes) {
  final info = inspectGifOutput(
    bytes,
    requireFixedTiming: true,
    // Validation decodes one frame at a time, unlike Remix's compositing
    // pass. Bound metadata and total work separately from editing limits.
    decodeBudget: const (frames: 10000, pixels: 1000000000),
  );
  final delays = info.frameDelayCentiseconds;
  if (!info.fullDecodeSucceeded || delays == null) return null;
  if (delays.length == 1) return 0;
  if (delays.any((delay) => delay <= 0)) return null;
  return delays.reduce((a, b) => a + b) / 100;
}
