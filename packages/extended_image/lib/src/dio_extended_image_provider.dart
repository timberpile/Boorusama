import 'shared_image_read.dart';
// Dart imports:
import 'dart:async';
import 'dart:ui' as ui show Codec;

// Flutter imports:
import 'package:cache_manager/cache_manager.dart';
import 'package:extended_image_library/extended_image_library.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

// Package imports:
import 'package:dio/dio.dart';
import 'package:retriable/retriable.dart';

import 'image_fetcher.dart';
import 'pending_image_cache_write.dart';

class DioExtendedNetworkImageProvider
    extends ImageProvider<ExtendedNetworkImageProvider>
    with ExtendedImageProvider<ExtendedNetworkImageProvider>
    implements ExtendedNetworkImageProvider {
  /// Creates an object that fetches the image at the given URL.
  DioExtendedNetworkImageProvider(
    this.url, {
    required this.dio,
    this.scale = 1.0,
    this.headers,
    this.cache = false,
    this.cacheKey,
    this.printError = true,
    this.cacheRawData = false,
    this.cancelToken,
    this.imageCacheName,
    this.cacheMaxAge,
    this.fetchStrategy,
    this.cacheManager,
    this.onBytes,
    this.onCachedBytes,
  });

  /// The [Dio] client that'll be used to make image fetch requests.
  final Dio dio;

  /// The name of [ImageCache], you can define custom [ImageCache] to store this provider.
  @override
  final String? imageCacheName;

  /// Whether cache raw data if you need to get raw data directly.
  /// For example, we need raw image data to edit,
  /// but [ui.Image.toByteData()] is very slow. So we cache the image
  /// data here.
  @override
  final bool cacheRawData;

  /// Whether cache image to local
  @override
  final bool cache;

  /// The URL from which the image will be fetched.
  @override
  final String url;

  /// The scale to place in the [ImageInfo] object of the image.
  @override
  final double scale;

  /// The HTTP headers that will be used with [HttpClient.get] to fetch image from network.
  @override
  final Map<String, String>? headers;

  /// The token to cancel network request
  @override
  final CancelToken? cancelToken;

  /// Custom cache key
  @override
  final String? cacheKey;

  /// print error
  @override
  final bool printError;

  /// The max duration to cahce image.
  /// After this time the cache is expired and the image is reloaded.
  @override
  final Duration? cacheMaxAge;

  final FetchStrategyBuilder? fetchStrategy;

  /// Custom cache manager for caching images
  final ImageCacheManager? cacheManager;
  final ImageBytesObserver? onBytes;
  final ImageBytesObserver? onCachedBytes;

  @override
  int get retries => fetchStrategy?.maxAttempts ?? 3;

  @override
  Duration get timeRetry =>
      fetchStrategy?.initialPauseBetweenRetries ??
      const Duration(milliseconds: 100);

  @override
  Duration? get timeLimit => fetchStrategy?.timeout;

  @override
  ImageStreamCompleter loadImage(
    ExtendedNetworkImageProvider key,
    ImageDecoderCallback decode,
  ) {
    // Ownership of this controller is handed off to [_loadAsync]; it is that
    // method's responsibility to close the controller's stream when the image
    // has been loaded or an error is thrown.
    final chunkEvents = StreamController<ImageChunkEvent>();

    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(
        key,
        chunkEvents,
        decode,
      ),
      scale: key.scale,
      chunkEvents: chunkEvents.stream,
      debugLabel: key.url,
      informationCollector: () {
        return <DiagnosticsNode>[
          DiagnosticsProperty<ImageProvider>('Image provider', this),
          DiagnosticsProperty<ExtendedNetworkImageProvider>('Image key', key),
        ];
      },
    );
  }

  @override
  Future<ExtendedNetworkImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) {
    return SynchronousFuture<ExtendedNetworkImageProvider>(this);
  }

  Future<ui.Codec> _loadAsync(
    ExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent> chunkEvents,
    ImageDecoderCallback decode,
  ) async {
    assert(
      key == this,
      'The key provided to obtainKey must be the same key that was used to obtain this ImageStreamCompleter',
    );

    final Uint8List? bytes;
    try {
      bytes = await _fetchImageBytes(chunkEvents);
    } finally {
      if (!chunkEvents.isClosed) await chunkEvents.close();
    }
    if (bytes == null) {
      throw StateError('Empty shared image response: $url');
    }

    return instantiateImageCodec(bytes, decode);
  }

  Future<Uint8List?> _fetchImageBytes(
    StreamController<ImageChunkEvent>? chunkEvents,
  ) async {
    if (!cache || cacheManager == null) {
      return _loadNetwork(chunkEvents);
    }

    final manager = cacheManager!;
    final effectiveCacheKey = manager.generateCacheKey(
      url,
      customKey: cacheKey,
    );

    SharedImageResult? cached;
    try {
      cached = await SharedImageRead.readCache(
        manager,
        effectiveCacheKey,
        maxAge: cacheMaxAge,
        includeTransfer: onCachedBytes != null,
      );
    } on Object {
      // Cache availability is optional; the transport still owns display bytes.
    }

    if (cached != null && cached.bytes.isNotEmpty) {
      if (onCachedBytes case final observe?) {
        observe(cached.bytes, cached.transfer);
      } else {
        onBytes?.call(cached.bytes, null);
      }
      return cached.bytes;
    }

    final result = await SharedImageRead.run(
      dio: dio,
      manager: manager,
      key: effectiveCacheKey,
      headers: headers,
      owner: cancelToken,
      load: (sharedToken) async {
        final write = await PendingImageCacheWrite.begin(
          manager,
          effectiveCacheKey,
        );
        try {
          CompletedMediaTransfer? transfer;
          final bytes = await ImageFetcher.fetchImageBytes(
            url: url,
            dio: dio,
            headers: headers,
            fetchStrategy: fetchStrategy,
            cancelToken: sharedToken,
            printError: printError,
            onBytes: (_, value) => transfer = value,
            onReceiveProgress: chunkEvents == null
                ? null
                : (received, total) {
                    if (!chunkEvents.isClosed && total >= 0) {
                      chunkEvents.add(
                        ImageChunkEvent(
                          cumulativeBytesLoaded: received,
                          expectedTotalBytes: total,
                        ),
                      );
                    }
                  },
          );
          if (bytes.isNotEmpty && !sharedToken.isCancelled) {
            await write.save(bytes, transfer: transfer);
          }
          return (bytes: bytes, transfer: transfer);
        } finally {
          await write.abort();
        }
      },
    );
    if (cancelToken?.isCancelled != true) {
      onBytes?.call(result.bytes, result.transfer);
    }
    return result.bytes;
  }

  Future<Uint8List> _loadNetwork(
    StreamController<ImageChunkEvent>? chunkEvents,
  ) async {
    try {
      return await ImageFetcher.fetchImageBytes(
        url: url,
        dio: dio,
        headers: headers,
        fetchStrategy: fetchStrategy,
        cancelToken: cancelToken,
        printError: printError,
        onBytes: onBytes,
        onReceiveProgress: chunkEvents != null
            ? (count, total) {
                if (!chunkEvents.isClosed && total >= 0) {
                  chunkEvents.add(
                    ImageChunkEvent(
                      cumulativeBytesLoaded: count,
                      expectedTotalBytes: total,
                    ),
                  );
                }
              }
            : null,
      );
    } finally {
      await chunkEvents?.close();
    }
  }

  @override
  Future<Uint8List?> getNetworkImageData({
    StreamController<ImageChunkEvent>? chunkEvents,
  }) async {
    try {
      return await _fetchImageBytes(chunkEvents);
    } catch (_) {
      return null;
    }
  }

  Object? get _cacheDomain => switch (cacheManager) {
    ManagedImageCacheManager(:final cacheDomain) => cacheDomain,
    final manager => manager,
  };

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is DioExtendedNetworkImageProvider &&
        url == other.url &&
        identical(_cacheDomain, other._cacheDomain) &&
        scale == other.scale &&
        cacheRawData == other.cacheRawData &&
        timeLimit == other.timeLimit &&
        fetchStrategy == other.fetchStrategy &&
        cancelToken == other.cancelToken &&
        cache == other.cache &&
        cacheKey == other.cacheKey &&
        imageCacheName == other.imageCacheName &&
        cacheMaxAge == other.cacheMaxAge;
  }

  @override
  int get hashCode => Object.hash(
    url,
    _cacheDomain,
    scale,
    cacheRawData,
    timeLimit,
    fetchStrategy,
    cancelToken,
    cache,
    cacheKey,
    imageCacheName,
    cacheMaxAge,
  );

  @override
  String toString() => 'DioExtendedNetworkImageProvider("$url", scale: $scale)';
}
