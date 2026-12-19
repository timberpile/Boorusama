import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/content/content_access.dart';
import 'package:boorusama/core/posts/listing/src/providers/cached_grid_gif.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/images/types.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fakes/test_post.dart';
import 'large_grid_gif_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late DefaultImageCacheManager cache;
  const url = 'https://cached-gif.test/original.gif';
  final bytes = largeGridGif();

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('large-grid-gif-');
    cache = DefaultImageCacheManager(
      cacheRootPathProvider: () => directory.path,
    );
  });
  tearDown(() async {
    await cache.dispose();
    await directory.delete(recursive: true);
  });

  for (final size in [
    -1,
    0,
    maxAutoplayGridGifBytes - 1,
    maxAutoplayGridGifBytes,
    maxAutoplayGridGifBytes + 1,
  ]) {
    for (final autoplay in AnimatedPostsDefaultState.values) {
      test(
        'size $size preserves the $autoplay policy without a valid cache',
        () {
          final post = TestPost(id: 1, format: 'gif', fileSize: size);
          final settings = GridThumbnailSettings(
            imageQuality: ImageQuality.high,
            animatedPostsDefaultState: autoplay,
            gridSize: GridSize.normal,
          );
          expect(
            shouldSelectAnimatedGridGif(post, settings),
            autoplay == AnimatedPostsDefaultState.autoplay &&
                size > 0 &&
                size <= maxAutoplayGridGifBytes,
          );
          final cacheProbe = GridThumbnailSettings(
            imageQuality: settings.imageQuality,
            animatedPostsDefaultState: autoplay,
            gridSize: settings.gridSize,
            resolveGifCacheCandidate: true,
          );
          expect(
            shouldSelectAnimatedGridGif(post, cacheProbe),
            autoplay == AnimatedPostsDefaultState.autoplay,
          );
        },
      );
    }
  }

  test(
    'a missing cache entry remains missing without creating media',
    () async {
      expect(
        await readCachedGridGif(cache, url, originalSize: bytes.length),
        isNull,
      );
      expect((await cache.getStats()).retainedFileCount, 0);
    },
  );

  test('committed valid GIF bytes remain usable after eviction', () async {
    final key = cache.generateCacheKey(url);
    await cache.saveFile(key, bytes);
    final owned = await readCachedGridGif(
      cache,
      url,
      originalSize: bytes.length,
    );
    expect(owned, isNotNull);
    expect(owned!.length, greaterThan(maxAutoplayGridGifBytes));
    await cache.clearCache(key);
    expect(await cache.getCachedFilePath(key), isNull);
    expect(isCompleteGridGif(owned), isTrue);
  });

  test('eviction during eligibility cannot replace owned bytes with a network fetch', () async {
    final key = cache.generateCacheKey(url);
    await cache.saveFile(key, bytes);
    final reading = readCachedGridGif(cache, url, originalSize: bytes.length);
    await cache.clearCache(key);
    final owned = await reading;
    expect(owned, isNotNull);
    expect(isCompleteGridGif(owned!), isTrue);
  });

  test(
    'rechecks the cache but reuses only identical validated bytes',
    () async {
      final key = cache.generateCacheKey(url);
      final animation = largeGridGif(frameCount: 80, minimumBytes: 0);
      await cache.saveFile(key, animation);
      final first = await readCachedGridGif(cache, url);
      expect(first, isNotNull);
      expect(await readCachedGridGif(cache, url), same(first));
      expect(() => first![0] = 0, throwsUnsupportedError);
      expect(await readCachedGridGif(cache, url, originalSize: 1), isNull);
      await cache.clearCache(key);
      expect(await readCachedGridGif(cache, url), isNull);
      await cache.saveFile(key, animation);
      final restored = await readCachedGridGif(cache, url);
      expect(restored, isNotNull);
      expect(restored, isNot(same(first)));
      final corrupt = largeGridGif(
        frameCount: 80,
        minimumBytes: 0,
        corruptLastFrame: true,
      );
      expect(corrupt.length, animation.length);
      expect(isCompleteGridGif(corrupt), isTrue);
      await cache.clearCache(key);
      await cache.saveFile(key, corrupt);
      expect(await readCachedGridGif(cache, url), isNull);
    },
  );

  test('mutable upstream bytes cannot change a proven GIF', () async {
    final input = largeGridGif(frameCount: 3, minimumBytes: 0);
    final manager = _PendingCacheRead()..bytes.complete(input);
    final first = await readCachedGridGif(manager, url);
    expect(first, isNotNull);
    input[0] = 0;
    expect(first![0], 0x47);
    expect(await readCachedGridGif(manager, url), isNull);
  });

  test('proofs stay within the same manager and access epoch', () async {
    final input = largeGridGif(frameCount: 3, minimumBytes: 0);
    final firstCache = _PendingCacheRead()..bytes.complete(input);
    final secondCache = _PendingCacheRead()..bytes.complete(input);
    ContentAccessKey access(int epoch) => ContentAccessKey(
      engine: BooruType.danbooru,
      siteNamespace: 'cached-gif.test',
      authEpoch: epoch,
      policyEpoch: 0,
    );
    final first = await readCachedGridGif(firstCache, url, access: access(1));
    expect(first, isNotNull);
    expect(
      await readCachedGridGif(firstCache, url, access: access(1)),
      same(first),
    );
    for (final (manager, epoch) in [(firstCache, 2), (secondCache, 1)]) {
      final next = await readCachedGridGif(manager, url, access: access(epoch));
      expect(next, isNotNull);
      expect(next, isNot(same(first)));
    }
  });

  test('uncommitted partial writes are never eligible', () async {
    final key = cache.generateCacheKey(url);
    final write = await cache.beginFileWrite(key);
    try {
      await File(write.stagedPath).writeAsBytes(bytes.sublist(0, 100));
      expect(await readCachedGridGif(cache, url), isNull);
    } finally {
      await write.abort();
    }
  });

  test(
    'empty, truncated, malformed and wrong-size cache entries remain static',
    () async {
      final key = cache.generateCacheKey(url);
      for (final invalid in [
        Uint8List(0),
        Uint8List(40),
        bytes.sublist(0, bytes.length - 1),
        Uint8List.fromList(
          [...bytes]
            ..[6] = 0
            ..[7] = 0,
        ),
      ]) {
        await cache.saveFile(key, invalid);
        expect(await readCachedGridGif(cache, url), isNull);
      }
      await cache.saveFile(key, bytes);
      expect(
        await readCachedGridGif(cache, url, originalSize: bytes.length + 1),
        isNull,
      );
    },
  );

  test(
    'a separately cached sample does not borrow the original byte count',
    () async {
      final sample = base64Decode(
        'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7',
      );
      await cache.saveFile(cache.generateCacheKey(url), sample);
      expect(await readCachedGridGif(cache, url), isNotNull);
      expect(
        await readCachedGridGif(cache, url, originalSize: bytes.length),
        isNull,
      );
    },
  );

  test(
    'a corrupt later animation frame cannot enable cached autoplay',
    () async {
      final invalid = largeGridGif(frameCount: 2, corruptLastFrame: true);
      expect(invalid.length, greaterThan(maxAutoplayGridGifBytes));
      expect(isCompleteGridGif(invalid), isTrue);
      final codec = await ui.instantiateImageCodec(
        invalid,
        targetWidth: 1,
        targetHeight: 1,
      );
      try {
        expect(codec.frameCount, 2);
        (await codec.getNextFrame()).image.dispose();
        await expectLater(codec.getNextFrame(), throwsA(isA<Exception>()));
      } finally {
        codec.dispose();
      }
      await cache.saveFile(cache.generateCacheKey(url), invalid);
      expect(
        await readCachedGridGif(cache, url, originalSize: invalid.length) ==
            null,
        isTrue,
      );
    },
  );

  test(
    'zero padding after a complete trailer preserves exact byte validation',
    () async {
      final animation = largeGridGif(frameCount: 2);
      final padded = Uint8List(animation.length + 326497)..setAll(0, animation);
      final key = cache.generateCacheKey(url);
      await cache.saveFile(key, padded);
      final verified = await readCachedGridGif(
        cache,
        url,
        originalSize: padded.length,
      );
      expect(verified?.length, padded.length);
      expect(
        await readCachedGridGif(cache, url, originalSize: animation.length),
        isNull,
      );

      final withoutTrailer = Uint8List(padded.length)
        ..setRange(0, animation.length - 1, animation);
      await cache.clearCache(key);
      await cache.saveFile(key, withoutTrailer);
      expect(await readCachedGridGif(cache, url), isNull);

      padded[padded.length - 1] = 1;
      await cache.clearCache(key);
      await cache.saveFile(key, padded);
      expect(
        await readCachedGridGif(cache, url, originalSize: padded.length),
        isNull,
      );
    },
  );

  test(
    'all frames of a valid cached animation enable playback',
    () async {
      final animation = largeGridGif(frameCount: 2);
      await cache.saveFile(cache.generateCacheKey(url), animation);
      expect(
        await readCachedGridGif(cache, url, originalSize: animation.length),
        isNotNull,
      );
    },
  );

  test(
    'long complete cached animations remain eligible after batched validation',
    () async {
      final animation = largeGridGif(frameCount: 1025);
      final key = cache.generateCacheKey(url);
      await cache.saveFile(key, animation);
      expect(
        await readCachedGridGif(cache, url, originalSize: animation.length),
        isNotNull,
      );
      expect(await cache.getCachedFilePath(key), isNotNull);
    },
  );

  test(
    'canceling admission while cache bytes are pending discards the result',
    () async {
      final pending = _PendingCacheRead();
      var cancelled = false;
      final result = readCachedGridGif(
        pending,
        url,
        isCancelled: () => cancelled,
      );
      await pending.started.future;
      cancelled = true;
      pending.bytes.complete(bytes);
      expect(await result, isNull);
    },
  );

  test('deleted committed files are treated as cache misses', () async {
    final key = cache.generateCacheKey(url);
    await cache.saveFile(key, bytes);
    final path = await cache.getCachedFilePath(key);
    await File(path!).delete();
    expect(await readCachedGridGif(cache, url), isNull);
  });
}

class _PendingCacheRead implements ImageCacheManager {
  final started = Completer<void>();
  final bytes = Completer<Uint8List?>();
  @override
  Future<Uint8List?> getCachedFileBytes(String key, {Duration? maxAge}) {
    if (!started.isCompleted) started.complete();
    return bytes.future;
  }

  @override
  String generateCacheKey(String url, {String? customKey}) => url;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
