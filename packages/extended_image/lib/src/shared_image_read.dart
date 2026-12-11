import 'dart:async';
import 'dart:typed_data';
import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';

typedef SharedImageResult = ({
  Uint8List bytes,
  CompletedMediaTransfer? transfer,
});

/// Transport identity and scoped cache identity keep different actors apart.
/// Only pending reads are retained. Each observer owns its cancellation.
final class SharedImageRead {
  static final _clients =
      Expando<Map<(ImageCacheManager, String, String), _Read>>();
  static Future<SharedImageResult?> readCache(
    ImageCacheManager manager,
    String key, {
    required Duration? maxAge,
    required bool includeTransfer,
  }) async {
    if (includeTransfer && manager is ImageCacheTransferReader) {
      return manager.readCachedImage(key, maxAge: maxAge);
    }
    final bytes = await manager.getCachedFileBytes(key, maxAge: maxAge);
    return bytes == null ? null : (bytes: bytes, transfer: null);
  }

  static Future<SharedImageResult> run({
    required Dio dio,
    required ImageCacheManager manager,
    required String key,
    required Map<String, String>? headers,
    required CancelToken? owner,
    required Future<SharedImageResult> Function(CancelToken) load,
  }) async {
    final fields = headers?.entries.toList() ?? [];
    fields.sort((a, b) => a.key.compareTo(b.key));
    final signature = fields
        .map((e) => '${e.key.length}:${e.key}${e.value.length}:${e.value}')
        .join();
    final reads = _clients[dio] ??= {};
    final identity = (manager, key, signature);
    final existing = reads[identity];
    final read = existing ?? _Read();
    reads[identity] = read;
    final observer = Object();
    read.owners.add(observer);
    void detach() {
      read.owners.remove(observer);
      if (read.owners.isEmpty && !read.done) {
        if (identical(reads[identity], read)) reads.remove(identity);
        read.cancel.cancel('No image observers');
      }
    }

    if (owner != null) {
      unawaited(owner.whenCancel.then((_) => detach()));
      if (owner.isCancelled) detach();
    }
    final result = Future.any<SharedImageResult>([
      read.result.future,
      if (owner != null)
        owner.whenCancel.then<SharedImageResult>((error) => throw error),
    ]);
    if (existing == null) {
      unawaited(
        Future<SharedImageResult>.sync(() => load(read.cancel)).then<void>(
          (value) {
            read.done = true;
            if (identical(reads[identity], read)) reads.remove(identity);
            read.result.complete(value);
          },
          onError: (Object error, StackTrace stack) {
            read.done = true;
            if (identical(reads[identity], read)) reads.remove(identity);
            read.result.completeError(error, stack);
          },
        ),
      );
    }
    try {
      return await result;
    } finally {
      detach();
    }
  }
}

class _Read {
  final result = Completer<SharedImageResult>();
  final cancel = CancelToken();
  final owners = <Object>{};
  var done = false;
}
