import 'shared_image_read.dart';
import 'dart:async';

import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_libavif/flutter_libavif.dart';
import 'package:retriable/retriable.dart';

import 'image_fetcher.dart';
import 'pending_image_cache_write.dart';

@immutable
class CustomCachedNetworkAvifImageProvider
    extends AvifImageProvider<CustomCachedNetworkAvifImageProvider> {
  CustomCachedNetworkAvifImageProvider(
    this.url, {
    super.scale = 1.0,
    Map<String, String>? headers,
    required this.dio,
    this.cancelToken,
    this.fetchStrategy,
    this.cacheKey,
    this.cacheMaxAge,
    this.cacheManager,
    this.onBytes,
    this.onCachedBytes,
    this.cache = true,
    super.cacheWidth,
    super.cacheHeight,
    super.options,
  }) : headers = Map.unmodifiable(headers ?? const <String, String>{});

  final String url;
  final Map<String, String> headers;
  final ImageCacheManager? cacheManager;
  final ImageBytesObserver? onBytes;
  final ImageBytesObserver? onCachedBytes;
  final bool cache;
  final Dio dio;
  final CancelToken? cancelToken;
  final FetchStrategyBuilder? fetchStrategy;
  final String? cacheKey;
  final Duration? cacheMaxAge;

  @override
  Future<CustomCachedNetworkAvifImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) => SynchronousFuture<CustomCachedNetworkAvifImageProvider>(this);

  @override
  AvifImageSource loadAvifSource(CustomCachedNetworkAvifImageProvider key) {
    assert(key == this);

    final chunkEvents = StreamController<ImageChunkEvent>();
    final requestCancelToken = cancelToken ?? CancelToken();

    return AvifImageSource(
      bytes: _loadBytes(chunkEvents, requestCancelToken),
      chunkEvents: chunkEvents.stream,
      cancel: () {
        if (!requestCancelToken.isCancelled) {
          requestCancelToken.cancel('AVIF image source disposed.');
        }
        if (!chunkEvents.isClosed) {
          unawaited(chunkEvents.close());
        }
      },
    );
  }

  Future<Uint8List> _loadBytes(
    StreamController<ImageChunkEvent> chunkEvents,
    CancelToken requestCancelToken,
  ) async {
    final manager = cache ? cacheManager : null;
    final cacheKey = manager?.generateCacheKey(
      url,
      customKey: this.cacheKey,
    );

    try {
      SharedImageResult? cached;
      if (manager != null) {
        try {
          cached = await SharedImageRead.readCache(
            manager,
            cacheKey!,
            maxAge: cacheMaxAge,
            includeTransfer: onCachedBytes != null,
          );
        } on Object {
          // Cache read/admission failures cannot prevent network pixels.
        }
      }
      if (cached != null) {
        if (onCachedBytes case final observe?) {
          observe(cached.bytes, cached.transfer);
        } else {
          onBytes?.call(cached.bytes, null);
        }
        return cached.bytes;
      }

      Future<SharedImageResult> readNetwork(CancelToken transportToken) async {
        PendingImageCacheWrite? write;
        try {
          if (manager != null) {
            write = await PendingImageCacheWrite.begin(manager, cacheKey!);
          }

          CompletedMediaTransfer? transfer;
          final bytes = await ImageFetcher.fetchImageBytes(
            url: url,
            dio: dio,
            cancelToken: transportToken,
            fetchStrategy: fetchStrategy,
            headers: headers,
            printError: false,
            onBytes: (_, value) => transfer = value,
            onReceiveProgress: (count, total) {
              if (!chunkEvents.isClosed && total >= 0) {
                chunkEvents.add(
                  ImageChunkEvent(
                    cumulativeBytesLoaded: count,
                    expectedTotalBytes: total,
                  ),
                );
              }
            },
          );

          if (!transportToken.isCancelled) {
            await write?.save(bytes, transfer: transfer);
          }
          return (bytes: bytes, transfer: transfer);
        } finally {
          await write?.abort();
        }
      }

      final result = manager == null
          ? await readNetwork(requestCancelToken)
          : await SharedImageRead.run(
              dio: dio,
              manager: manager,
              key: cacheKey!,
              headers: headers,
              owner: requestCancelToken,
              load: readNetwork,
            );
      if (!requestCancelToken.isCancelled) {
        onBytes?.call(result.bytes, result.transfer);
      }
      return result.bytes;
    } finally {
      if (!chunkEvents.isClosed) {
        unawaited(chunkEvents.close());
      }
    }
  }

  @override
  String describeAvifSource(CustomCachedNetworkAvifImageProvider key) =>
      key.url;

  Object? get _cacheDomain => switch (cacheManager) {
    ManagedImageCacheManager(:final cacheDomain) => cacheDomain,
    final manager => manager,
  };

  @override
  bool operator ==(Object other) =>
      other is CustomCachedNetworkAvifImageProvider &&
      other.url == url &&
      identical(_cacheDomain, other._cacheDomain) &&
      other.cache == cache &&
      other.scale == scale &&
      mapEquals(other.headers, headers) &&
      other.cacheWidth == cacheWidth &&
      other.cacheHeight == cacheHeight &&
      other.options == options &&
      other.cacheKey == cacheKey &&
      other.cancelToken == cancelToken;

  @override
  int get hashCode => Object.hash(
    url,
    _cacheDomain,
    cache,
    scale,
    Object.hashAllUnordered(
      headers.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    cacheWidth,
    cacheHeight,
    options,
    cacheKey,
    cancelToken,
  );

  @override
  String toString() =>
      'CustomCachedNetworkAvifImageProvider($url, scale: $scale)';
}
