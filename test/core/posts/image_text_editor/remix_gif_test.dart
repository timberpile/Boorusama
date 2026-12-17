import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:boorusama/core/local_media/local_media_models.dart';
import 'package:boorusama/core/posts/filter/src/providers/original_gif_timing.dart';
import 'package:boorusama/core/posts/image_text_editor/caption_composition.dart';
import 'package:boorusama/core/posts/image_text_editor/remix_gif.dart';
import 'package:boorusama/core/posts/shares/src/gif_output_inspection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kurumi/material.dart';

// A transparent screen with red at the left. Blue temporarily covers red,
// then green is cleared before a fourth frame paints on the right.
Uint8List _partial({int? repeat, bool single = false}) {
  final bytes = BytesBuilder();
  void add(
    int x,
    int width,
    int rgb,
    int disposal,
    int delay, {
    bool first = false,
  }) {
    final palette = img.PaletteUint8(256, 4)
      ..setRgba(1, rgb >> 16, (rgb >> 8) & 255, rgb & 255, 255);
    final image = img.Image(width: width, height: 80, palette: palette);
    for (final p in image) {
      if (!first || p.x < 32) p.index = 1;
    }
    final encoded = (img.GifEncoder(
      repeat: repeat ?? 0,
      dispose: disposal,
    )..addFrame(image, duration: delay)).finish()!;
    if (first) bytes.add(encoded.sublist(0, repeat == null ? 13 : 32));
    encoded[41] = x;
    bytes.add(encoded.sublist(32, encoded.length - 1));
  }

  add(0, 144, 0xff0000, 1, 7, first: true);
  if (!single) {
    add(0, 32, 0x0000ff, 3, 21);
    add(40, 20, 0x00ff00, 2, 4);
    add(100, 20, 0x0000ff, 1, 12);
  }
  bytes.addByte(0x3b);
  return bytes.takeBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('converted GIF import is independent of the Remix working budget', () {
    const bytes = LocalMediaImportBudget.imageBytes;
    GifHandoffLimit? limit({
      int size = bytes,
      int frames = 500,
      int width = 800,
      int height = 640,
    }) => GifHandoffLimit.check(
      byteSize: size,
      width: width,
      height: height,
      frameCount: frames,
    );
    expect(limit(), isNull);
    expect(limit(frames: 501, width: 144), GifHandoffLimit.frames);
    expect(limit(frames: 501, width: 144)!.allowsImport, isTrue);
    expect(limit(width: 801), GifHandoffLimit.pixels);
    expect(limit(width: 801)!.allowsImport, isTrue);
    expect(limit(size: bytes + 1), GifHandoffLimit.bytes);
    expect(limit(size: bytes + 1, frames: 501)!.allowsImport, isFalse);
    expect(limit(width: 8192, frames: 2), isNull);
    expect(limit(width: 8193, frames: 2)!.allowsImport, isFalse);
    expect(limit(height: 8193, frames: 2)!.allowsImport, isFalse);
  });
  test(
    'Remix GIF enforces frame and aggregate limits independently of timing',
    () async {
      Uint8List blocks(int frames, int width, int height) {
        final source = _partial(single: true);
        final header = source.sublist(0, 13);
        ByteData.sublistView(header)
          ..setUint16(6, width, Endian.little)
          ..setUint16(8, height, Endian.little);
        final block = source.sublist(13, source.length - 1);
        final data = BytesBuilder()..add(header);
        for (var index = 0; index < frames; index++) {
          block[4] = index.isEven ? 3 : 7;
          data.add(block);
        }
        return (data..addByte(0x3b)).takeBytes();
      }

      final atLimit = await RemixGif.open(blocks(500, 800, 640));
      expect(atLimit.info.delays, hasLength(500));
      expect(atLimit.info.delays.take(2), [3, 7]);
      for (final (count, width, height) in [
        (501, 144, 80),
        (624, 144, 80),
        (500, 801, 640),
        (150, 1920, 1080),
      ]) {
        final bytes = blocks(count, width, height);
        final ordinary = inspectGifOutput(bytes);
        expect(ordinary.fullDecodeSucceeded, isTrue);
        expect(ordinary.frameCount, count);
        expect(
          gifTimingFromBytes(bytes),
          (count ~/ 2 * 10 + count % 2 * 3) / 100,
        );
        await expectLater(RemixGif.open(bytes), throwsFormatException);
      }
    },
  );

  for (final repeat in [null, 0, 2]) {
    test(
      'Remix GIF retains partial disposal, transparency and loop $repeat',
      () async {
        final source = await RemixGif.open(_partial(repeat: repeat));
        final frames = <(int, int)>[];
        final result = await source.render(
          const [
            ImageCaption(
              text: 'A',
              center: Offset(.5, .5),
              angle: .3,
              size: .3,
              color: Colors.yellow,
            ),
          ],
          frame: const RemixFrame(Rect.fromLTRB(8, 0, 136, 80), mirror: true),
          strokes: const [
            (
              pen: (color: Colors.white, width: 6.0),
              points: [Offset(24, 70), Offset(80, 70)],
            ),
          ],
          cancellation: LocalMediaCancellation(),
          onFrame: (completed, total) => frames.add((completed, total)),
        );
        expect(frames, [(1, 4), (2, 4), (3, 4), (4, 4)]);
        final codec = await ui.instantiateImageCodec(result);
        addTearDown(codec.dispose);
        expect(codec.frameCount, 4);
        expect(
          codec.repetitionCount,
          repeat == null
              ? 0
              : repeat == 0
              ? -1
              : repeat,
        );
        for (final (i, delay) in [70, 210, 40, 120].indexed) {
          final frame = await codec.getNextFrame();
          expect(frame.duration.inMilliseconds, delay);
          expect((frame.image.width, frame.image.height), (128, 80));
          final pixels = (await frame.image.toByteData())!;
          frame.image.dispose();
          int at(int x, int y) => pixels.getUint32((y * 128 + x) * 4);
          expect(at(116, 10), i == 1 ? 0x0000ffff : 0xff0000ff);
          expect(at(86, 10), i == 2 ? 0x00ff00ff : 0);
          expect(at(26, 10), i == 3 ? 0x0000ffff : 0);
          expect(at(105, 70), 0xffffffff);
          expect(at(10, 70), 0);
          expect(
            [
              for (var y = 20; y < 60; y++)
                for (var x = 48; x < 80; x++) at(x, y),
            ].any((v) => (v >> 24) > 200 && ((v >> 16) & 255) > 180),
            isTrue,
          );
        }
      },
    );
  }

  test('Remix GIF single frame, truncated input and cancellation', () async {
    final data = _partial(single: true);
    final gif = await RemixGif.open(data);
    const frame = RemixFrame(Rect.fromLTWH(0, 0, 144, 80), mirror: true);
    final bytes = await gif.render(
      [],
      frame: frame,
      strokes: [],
      cancellation: LocalMediaCancellation(),
    );
    final decoder = await ui.instantiateImageCodec(bytes);
    addTearDown(decoder.dispose);
    expect(decoder.frameCount, 1);
    expect((await RemixGif.open(bytes)).info.repeat, isNull);
    await expectLater(
      RemixGif.open(data.sublist(0, data.length - 2)),
      throwsFormatException,
    );
    var checks = 0;
    await expectLater(
      gif.render(
        [],
        frame: frame,
        strokes: [],
        cancellation: LocalMediaCancellation(canContinue: () => ++checks < 4),
      ),
      throwsA(isA<LocalMediaCancelled>()),
    );
    final multiple = await RemixGif.open(_partial());
    for (final stopAfter in [1, 2, 3, 4]) {
      final cancellation = LocalMediaCancellation();
      final frames = <(int, int)>[];
      await expectLater(
        multiple.render(
          [],
          frame: frame,
          strokes: [],
          cancellation: cancellation,
          onFrame: (completed, total) {
            frames.add((completed, total));
            if (completed == stopAfter) cancellation.cancel();
          },
        ),
        throwsA(isA<LocalMediaCancelled>()),
      );
      expect(frames, [for (var i = 1; i <= stopAfter; i++) (i, 4)]);
    }
  });

  test('Remix GIF padded 1280x720 animation preserves unequal delays and palette edits', () async {
    final encoder = img.GifEncoder();
    for (final delay in [2, 9, 17]) {
      final palette = img.PaletteUint8(256, 3);
      for (var i = 0; i < 256; i++) {
        palette.setRgb(i, i, delay * 10, 255 - i);
      }
      final image = img.Image(width: 1280, height: 720, palette: palette);
      for (final p in image) {
        p.index = p.x % 256;
      }
      encoder.addFrame(image, duration: delay);
    }
    final data = encoder.finish()!;
    final padded = Uint8List(6 * 1024 * 1024)..setAll(0, data);
    final gif = await RemixGif.open(padded);
    final progress = <(int, int)>[];
    final bytes = await gif.render(
      const [ImageCaption(text: 'Large')],
      frame: const RemixFrame(Rect.fromLTWH(0, 0, 1280, 720)),
      strokes: [],
      cancellation: LocalMediaCancellation(),
      onFrame: (completed, total) => progress.add((completed, total)),
    );
    expect(progress, [(1, 3), (2, 3), (3, 3)]);
    final codec = await ui.instantiateImageCodec(bytes);
    addTearDown(codec.dispose);
    expect(codec.frameCount, 3);
    for (final delay in [2, 9, 17]) {
      final frame = await codec.getNextFrame();
      expect(frame.duration.inMilliseconds, delay * 10);
      expect(frame.image.width, 1280);
      final pixels = (await frame.image.toByteData())!;
      frame.image.dispose();
      expect(pixels.getUint8(4 * 40 + 1), closeTo(delay * 10, 15));
    }
  });
}
