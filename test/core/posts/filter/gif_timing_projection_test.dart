import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/local_media/local_media_library.dart';
import 'package:boorusama/core/local_media/local_media_models.dart';
import 'package:boorusama/core/local_media/local_media_providers.dart';
import 'package:boorusama/core/posts/filter/src/providers/original_gif_timing.dart';
import 'package:boorusama/core/posts/filter/src/types/gif_timing_projection.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;

import '../../../support/fakes/test_post.dart';

void main() {
  test('uses the sum of explicit delays for one loop', () {
    final frame = image.Image(width: 16, height: 16);
    final encoder = image.GifEncoder()
      ..addFrame(frame, duration: 8)
      ..addFrame(frame, duration: 21);
    final bytes = encoder.finish()!;
    expect(gifTimingFromBytes(bytes), closeTo(.29, .0001));
    expect(
      gifTimingFromBytes(Uint8List.sublistView(bytes, 0, bytes.length - 1)),
      isNull,
    );

    final ambiguous = image.GifEncoder()
      ..addFrame(frame, duration: 0)
      ..addFrame(frame, duration: 21);
    expect(gifTimingFromBytes(ambiguous.finish()!), isNull);
  });

  test(
    'reads a library original and only reads committed GIFs from the cache',
    () async {
      final root = await Directory.systemTemp.createTemp('gif-timing');
      addTearDown(() => root.delete(recursive: true));
      final libraryRoot = await Directory('${root.path}/library').create();
      final library = await LocalMediaLibrary.open(libraryRoot);
      addTearDown(library.close);
      final cache = DefaultImageCacheManager(
        cacheRootPathProvider: () => '${root.path}/cache',
      );
      addTearDown(cache.dispose);
      final container = ProviderContainer(
        overrides: [
          localMediaLibraryProvider.overrideWith((_) => Future.value(library)),
          defaultImageCacheManagerProvider.overrideWithValue(cache),
          orderedProfileConfigsProvider.overrideWithValue(const []),
        ],
      );
      addTearDown(container.dispose);

      final frame = image.Image(width: 16, height: 16);
      final bytes =
          (image.GifEncoder()
                ..addFrame(frame, duration: 9)
                ..addFrame(frame, duration: 40))
              .finish()!;
      final result = await library.import(
        Stream.value(bytes),
        inspect: (_, _) async => (width: 16, height: 16, durationMs: null),
        cancellation: LocalMediaCancellation(),
        budget: LocalMediaImportBudget(),
        clock: () => DateTime.utc(2026),
      );
      expect(result, LocalMediaImportResult.imported);
      expect(
        await readOriginalGifTiming(
          container.read,
          library.list().single.toPost(),
        ),
        closeTo(.49, .0001),
      );

      const original = 'https://test.invalid/original.gif';
      final remote = TestPost(id: 1, originalImageUrl: original);
      expect(await readOriginalGifTiming(container.read, remote), isNull);
      expect((await cache.getStats()).retainedFileCount, 0);
      await cache.saveFile(cache.generateCacheKey(original), bytes);
      expect(
        await readOriginalGifTiming(container.read, remote),
        closeTo(.49, .0001),
      );
    },
  );

  for (final (frames, width, height) in [(501, 16, 16), (150, 1920, 1080)]) {
    test(
      'filters a cached $frames-frame ${width}x$height GIF by duration',
      () async {
        final root = await Directory.systemTemp.createTemp('gif-duration');
        addTearDown(() => root.delete(recursive: true));
        final cache = DefaultImageCacheManager(
          cacheRootPathProvider: () => root.path,
        );
        addTearDown(cache.dispose);
        final container = ProviderContainer(
          overrides: [
            defaultImageCacheManagerProvider.overrideWithValue(cache),
            orderedProfileConfigsProvider.overrideWithValue(const []),
          ],
        );
        addTearDown(container.dispose);

        // Small frame updates on a potentially much larger logical screen.
        final encoder = image.GifEncoder();
        final frame = image.Image(width: 16, height: 16);
        for (var i = 0; i < frames; i++) {
          frame.setPixelRgb(0, 0, i % 256, 0, 0);
          encoder.addFrame(frame, duration: 10);
        }
        final bytes = encoder.finish()!;
        ByteData.sublistView(bytes)
          ..setUint16(6, width, Endian.little)
          ..setUint16(8, height, Endian.little);
        const original = 'https://test.invalid/original.gif';
        await cache.saveFile(cache.generateCacheKey(original), bytes);
        final post = TestPost(id: 1, originalImageUrl: original)
            .withDetailFacts(
              PostDetailFacts(
                originalFormat: 'gif',
                originalByteSize: bytes.length,
              ),
            );
        final seconds = await readOriginalGifTiming(container.read, post);
        final expected = frames / 10;
        final matching = PostMediaFilter(
          minimumSeconds: expected,
          maximumSeconds: expected,
        );
        final shorter = PostMediaFilter(maximumSeconds: expected - .1);
        expect(matching.needsGifTiming(post), isTrue);
        expect(matching.matches(post, gifSeconds: seconds), isTrue);
        expect(shorter.matches(post, gifSeconds: seconds), isFalse);
      },
    );
  }

  test('a cleared projection ignores an in-flight lookup', () async {
    final post = TestPost(id: 1).withDetailFacts(
      const PostDetailFacts(originalFormat: 'gif'),
    );
    const filter = PostMediaFilter(minimumSeconds: 2);
    final obsolete = Completer<double?>();
    var updates = 0;
    final projection = GifTimingProjection(
      (_) => obsolete.future,
      () => updates++,
    );
    projection.update(filter, [post]);
    expect(
      filter.matches(post, gifSeconds: projection.secondsFor(post)),
      isFalse,
    );
    projection.clear();
    obsolete.complete(1);
    await Future<void>.value();
    expect(updates, 0);
    expect(projection.secondsFor(post), isNull);
    expect(filter.matches(post, gifSeconds: 1), isFalse);
    expect(filter.matches(post, gifSeconds: 3), isTrue);
  });

  test('a GIF becomes a match once its original timing is resolved', () async {
    final post = TestPost(id: 1).withDetailFacts(
      const PostDetailFacts(originalFormat: 'gif'),
    );
    final timing = Completer<double?>();
    final projected = Completer<void>();
    final reads = <Post>[];
    final projection = GifTimingProjection((candidate) {
      reads.add(candidate);
      return timing.future;
    }, projected.complete);
    final incompatibleFilters = [
      const PostMediaFilter(minimumSeconds: 2, mediaType: MediaType.video),
      const PostMediaFilter(
        minimumSeconds: 2,
        formats: {OriginalMediaFormat.png},
      ),
    ];
    for (final filter in incompatibleFilters) {
      projection.update(filter, [post]);
      expect(reads, isEmpty);
    }
    const filter = PostMediaFilter(minimumSeconds: 2, mediaType: MediaType.gif);
    projection.update(filter, [post]);
    expect(reads, [post]);
    expect(
      filter.matches(post, gifSeconds: projection.secondsFor(post)),
      isFalse,
    );

    timing.complete(3);
    await projected.future;
    expect(
      filter.matches(post, gifSeconds: projection.secondsFor(post)),
      isTrue,
    );
    for (final seconds in [0.0, -1.0, double.nan, double.infinity]) {
      expect(filter.matches(post, gifSeconds: seconds), isFalse);
    }
  });
}
