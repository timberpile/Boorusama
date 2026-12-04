import 'dart:io';
import 'dart:typed_data';

import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

final _uri = Uri.parse('https://cdn.example/image.png?token=private');

Response<void> _response({
  int status = 200,
  Map<String, List<String>> headers = const {
    'content-type': ['image/png'],
    'content-length': ['3'],
  },
  bool effectiveUriKnown = true,
}) => Response<void>(
  requestOptions: RequestOptions(path: '$_uri'),
  statusCode: status,
  headers: Headers.fromMap(headers),
  extra: {
    if (effectiveUriKnown) effectiveMediaUriKey: _uri,
  },
);

void main() {
  test('accepts a measured full response and rejects ambiguous framing', () {
    expect(CompletedMediaTransfer.fromResponse(_response(), 3)?.byteLength, 3);
    expect(CompletedMediaTransfer.fromResponse(_response(), 2), isNull);
    expect(
      CompletedMediaTransfer.fromResponse(_response(status: 206), 3),
      isNull,
    );
    expect(
      CompletedMediaTransfer.fromResponse(
        _response(effectiveUriKnown: false),
        3,
      ),
      isNull,
    );
    for (final header in [
      const MapEntry('content-encoding', ['gzip']),
      const MapEntry('content-range', ['bytes 0-2/42']),
      const MapEntry('content-type', ['text/html']),
    ]) {
      expect(
        CompletedMediaTransfer.fromResponse(
          _response(
            headers: {
              'content-type': ['image/png'],
              header.key: header.value,
            },
          ),
          3,
        ),
        isNull,
      );
    }
  });

  test(
    'committed cache evidence survives reopen and tracks its file',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'completed-image-',
      );
      DefaultImageCacheManager open() =>
          DefaultImageCacheManager(cacheRootPathProvider: () => directory.path);
      var cache = open();
      addTearDown(() async {
        await cache.dispose();
        await directory.delete(recursive: true);
      });
      final transfer = CompletedMediaTransfer.fromResponse(_response(), 3)!;
      final key = cache.generateCacheKey('$_uri');
      final updated = cache.completedTransferKeys.first;
      final session = await cache.beginFileWrite(key);
      (session as ImageTransferWrite).recordCompletedTransfer(transfer);
      await session.saveBytes(Uint8List(3));
      expect(await updated, key);

      await cache.saveFile('legacy', Uint8List(3));
      expect(await cache.getCompletedTransfer('legacy'), isNull);
      await cache.dispose();
      cache = open();
      final restored = await cache.getCompletedTransfer(key);
      expect(restored?.byteLength, 3);
      expect(restored?.requestDigest, mediaUriDigest(_uri));
      expect(restored?.toJson().values, isNot(contains('$_uri')));

      final path = (await cache.getCachedFilePath(key))!;
      await File(path).writeAsBytes([1]);
      expect(await cache.getCompletedTransfer(key), isNull);
    },
  );
}
