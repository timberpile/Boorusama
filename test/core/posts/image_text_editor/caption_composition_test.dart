import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:boorusama/core/local_media/local_media_models.dart';
import 'package:boorusama/core/posts/image_text_editor/caption_composition.dart';
import 'package:boorusama/core/posts/image_text_editor/remix_gif.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kurumi/material.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Remix starts tiny captions at 8 pixels before fitting and resizing',
    () {
      const tiny = Size(32, 24);
      const caption = ImageCaption(text: 'Hi');
      double width(ImageCaption value, Size source, {Size? crop}) {
        final layout = CaptionLayout(value, source, canvasSize: crop);
        addTearDown(layout.dispose);
        return layout.bounds.width;
      }

      // Two square test glyphs and .45 em padding on either side.
      expect(width(caption, tiny), closeTo(2.9 * 8, .01));
      expect(width(caption, const Size(640, 500)), closeTo(2.9 * 34, .01));
      expect(width(caption, tiny, crop: const Size(12, 24)), closeTo(12, .01));
      final smaller = caption.copyWith(size: caption.size / 2);
      final edited = smaller.copyWith(text: 'H').copyWith(text: 'Hi');
      expect(width(edited, tiny), closeTo(2.9 * 4, .01));
    },
  );

  test(
    'Remix Hi survives tiny still and animated exports at preview size',
    () async {
      final input = img.Image(width: 32, height: 24);
      final encoder = img.GifEncoder()
        ..addFrame(input, duration: 10)
        ..addFrame(input.clone()..clear(img.ColorRgb8(0, 0, 90)), duration: 10);
      final gif = await RemixGif.open(encoder.finish()!);
      const frame = RemixFrame(Rect.fromLTWH(0, 0, 32, 24));
      const captions = [ImageCaption(text: 'Hi', center: Offset(.5, .5))];
      Future<img.Image> exportGif(List<ImageCaption> values) async =>
          img.decodeGif(
            await gif.render(
              values,
              frame: frame,
              strokes: const [],
              cancellation: LocalMediaCancellation(),
            ),
          )!;

      final control = await exportGif(const []);
      final result = await exportGif(captions);
      expect(control.numFrames, 2);
      expect(result.numFrames, 2);
      final image = await decodeCaptionImage(img.encodePng(input));
      addTearDown(image.dispose);
      final (width, height, data) = await renderCaptionPixels(image, captions);
      final preview = img.Image.fromBytes(
        width: width,
        height: height,
        bytes: data.buffer,
        bytesOffset: data.offsetInBytes,
        numChannels: 4,
      );
      final jpeg = img.decodeJpg(await renderCaptionJpeg(image, captions))!;
      for (final (output, base) in [
        for (var i = 0; i < 2; i++) (result.frames[i], control.frames[i]),
        (preview, input),
        (jpeg, input),
      ]) {
        expect((output.width, output.height), (32, 24));
        final ink = [
          for (final p in output)
            if (p.r - base.getPixel(p.x, p.y).r > 127) (p.x, p.y),
        ];
        expect(ink, hasLength(16 * 8));
        expect(ink.first, (8, 8));
        expect(ink.last, (23, 15));
      }
    },
  );

  test(
    'Remix fits long hard lines inside the crop before user resizing',
    () {
      const source = Size(800, 400);
      const crop = Size(480, 240);
      for (final kind in CaptionBackground.values) {
        for (final text in ['W' * 120, 'a long sentence with spaces ' * 4]) {
          final value = ImageCaption(text: text, background: kind);
          final single = CaptionLayout(value, source, canvasSize: crop);
          final multiline = CaptionLayout(
            value.copyWith(text: '\n$text\n'),
            source,
            canvasSize: crop,
          );
          final resized = CaptionLayout(
            value.copyWith(size: .136),
            source,
            canvasSize: crop,
          );
          addTearDown(single.dispose);
          addTearDown(multiline.dispose);
          addTearDown(resized.dispose);
          expect(single.bounds.width, closeTo(crop.width, .01));
          expect(single.bounds.height, lessThan(24));
          expect(multiline.bounds.height, greaterThan(single.bounds.height));
          expect(resized.bounds.width, closeTo(2 * crop.width, .01));
        }
      }
    },
  );

  test(
    'Remix hard breaks and alignment agree in preview, JPEG and GIF',
    () async {
      final input = img.Image(width: 640, height: 360);
      final image = await decodeCaptionImage(img.encodePng(input));
      addTearDown(image.dispose);
      final gif = await RemixGif.open(img.encodeGif(input));
      const frame = RemixFrame(Rect.fromLTWH(0, 0, 640, 360));
      for (final alignment in [
        TextAlign.left,
        TextAlign.center,
        TextAlign.right,
      ]) {
        final captions = [
          ImageCaption(
            text: 'XXXXXXXX\n\nXX',
            center: const Offset(.5, .5),
            alignment: alignment,
            background: CaptionBackground.speech,
            mirrorBackground: true,
            mirrorBackgroundVertical: true,
            color: const Color(0xffff0000),
          ),
        ];
        final (_, _, data) = await renderCaptionPixels(
          image,
          captions,
          frame: frame,
        );
        final preview = img.Image.fromBytes(
          width: 640,
          height: 360,
          bytes: data.buffer,
          bytesOffset: data.offsetInBytes,
          numChannels: 4,
        );
        final jpeg = img.decodeJpg(
          await renderCaptionJpeg(image, captions, frame: frame),
        )!;
        final decoded = img.decodeGif(
          await gif.render(
            captions,
            frame: frame,
            strokes: const [],
            cancellation: LocalMediaCancellation(),
          ),
        )!;
        for (final output in [preview, jpeg, decoded]) {
          // The widget test font draws square glyphs of one em each.
          List<int> red(int y) => [
            for (var x = 0; x < output.width; x++)
              if (output.getPixel(x, y).r > 180 && output.getPixel(x, y).g < 80)
                x,
          ];
          final upper = red(156);
          final lower = red(204);
          expect(red(180), isEmpty);
          expect(upper.length, closeTo(196, 5));
          expect(lower.length, closeTo(49, 5));
          final start = switch (alignment) {
            TextAlign.left => upper.first,
            TextAlign.right => upper.last - lower.length + 1,
            _ => (upper.first + upper.last - lower.length + 1) / 2,
          };
          expect(lower.first, closeTo(start, 2));
        }
      }
    },
  );

  test(
    'Remix opacity alone retains automatic contrast through style changes',
    () async {
      final input = img.Image(width: 360, height: 240);
      img.fill(input, color: img.ColorRgb8(100, 100, 100));
      final image = await decodeCaptionImage(img.encodePng(input));
      addTearDown(image.dispose);
      final plain = const ImageCaption(
        text: 'Ab',
        center: Offset(.5, .5),
      ).copyWith(color: const Color(0x80ffffff));
      for (final kind in CaptionBackground.values.skip(1)) {
        final styled = plain.copyWith(background: kind);
        expect(styled.color.toARGB32(), 0x80000000);
        expect(
          styled.copyWith(background: CaptionBackground.plain).color.toARGB32(),
          0x80ffffff,
        );
        final (_, _, data) = await renderCaptionPixels(image, [styled]);
        final center = data.getUint8((120 * 360 + 174) * 4);
        expect(center, closeTo(50, 4));
      }
    },
  );

  test('Remix dense multiline rows stay inside the outline in both directions', () async {
    final input = img.Image(width: 1100, height: 800);
    final image = await decodeCaptionImage(img.encodePng(input));
    addTearDown(image.dispose);
    for (final kind in CaptionBackground.values.skip(1)) {
      for (final mirror in [false, true]) {
        // Exercise dense first and last rows, then leave the corners clear
        // without changing the box so glyphs cannot mask a protruding notch.
        for (final dense in [true, false]) {
          final text = List.generate(
            7,
            (row) => dense || row == 3 ? 'XXXXXXXXX' : 'X',
          ).join('\n');
          final value = ImageCaption(
            text: text,
            center: const Offset(.5, .5),
            background: kind,
            mirrorBackground: mirror,
            color: const Color(0xffff0000),
          );
          final (_, _, data) = await renderCaptionPixels(image, [value]);
          // The test font uses square em glyphs. Both red glyphs and light
          // fill have a full red channel, while background and outline do not.
          final em = input.height * .068;
          var dark = 0;
          for (
            var y = (400 - 3.5 * em).ceil();
            y < (400 + 3.5 * em).floor();
            y++
          ) {
            for (
              var x = (550 - 4.5 * em).ceil();
              x < (550 + 4.5 * em).floor();
              x++
            ) {
              if (data.getUint8((y * 1100 + x) * 4) < 245) dark++;
            }
          }
          expect(dark, 0, reason: '$kind mirror=$mirror dense=$dense');
        }
      }
    }
  });

  for (final kind in CaptionBackground.values.skip(1)) {
    test(
      'Remix ${kind.name} scales around editable multiline text and mirrors only its shape',
      () async {
        final input = img.Image(width: 480, height: 300);
        img.fill(input, color: img.ColorRgb8(26, 41, 70));
        final image = await decodeCaptionImage(img.encodePng(input));
        addTearDown(image.dispose);
        const frame = RemixFrame(Rect.fromLTWH(0, 0, 480, 300));
        final caption = ImageCaption(
          text: 'Ab',
          center: const Offset(.5, .5),
          background: kind,
        );
        final multiline = caption.copyWith(
          text: 'Abcde\nY',
          color: const Color(0xffff0000),
        );
        final single = CaptionLayout(caption, frame.crop.size);
        final multiple = CaptionLayout(multiline, frame.crop.size);
        final rotated = CaptionLayout(
          multiline.copyWith(angle: .52, size: .136),
          frame.crop.size,
        );
        addTearDown(single.dispose);
        addTearDown(multiple.dispose);
        addTearDown(rotated.dispose);
        expect(multiple.bounds.width, greaterThan(single.bounds.width));
        expect(multiple.bounds.height, greaterThan(single.bounds.height));
        expect(rotated.bounds.width, closeTo(multiple.bounds.width * 2, .01));
        expect(
          rotated.hitTest(
            rotated.center +
                captionRotate(rotated.bounds.topLeft * .95, rotated.angle),
            0,
          ),
          isTrue,
        );
        Future<Uint8List> preview(ImageCaption value) async {
          final (_, _, data) = await renderCaptionPixels(
            image,
            [value],
            frame: frame,
          );
          return Uint8List.sublistView(data);
        }

        final normal = await preview(multiline);
        for (final (horizontal, vertical) in [
          (true, false),
          (false, true),
          (true, true),
        ]) {
          final flipped = multiline.copyWith(
            mirrorBackground: horizontal,
            mirrorBackgroundVertical: vertical,
          );
          final mirrored = await preview(flipped);
          final faded = await preview(
            flipped.copyWith(color: const Color(0x80ff0000)),
          );
          var changed = 0;
          var glyphs = 0;
          for (var i = 0; i < normal.length; i += 4) {
            if (normal[i] != mirrored[i]) changed++;
            if (normal[i] > 245 && normal[i + 1] < 10) {
              glyphs++;
              expect(mirrored[i + 1], lessThan(10));
              expect(faded[i], closeTo(141, 6));
            }
          }
          expect(glyphs, greaterThan(100));
          expect(
            changed,
            kind == CaptionBackground.caption ? equals(0) : greaterThan(40),
          );
          final jpeg = img.decodeJpg(
            await renderCaptionJpeg(
              image,
              [flipped],
              frame: frame,
            ),
          )!;
          final gif = await RemixGif.open(img.encodeGif(input));
          final decoded = img.decodeGif(
            await gif.render(
              [flipped],
              frame: frame,
              strokes: const [],
              cancellation: LocalMediaCancellation(),
            ),
          )!;
          for (final output in [jpeg, decoded]) {
            var mismatches = 0;
            var fill = 0;
            for (final pixel in output) {
              final i = (pixel.y * output.width + pixel.x) * 4;
              if ((pixel.r - mirrored[i]).abs() > 35 ||
                  (pixel.g - mirrored[i + 1]).abs() > 35 ||
                  (pixel.b - mirrored[i + 2]).abs() > 35) {
                mismatches++;
              }
              if (pixel.r > 240 &&
                  pixel.g > 225 &&
                  (kind == CaptionBackground.caption
                      ? pixel.b < 175
                      : pixel.b > 225)) {
                fill++;
              }
            }
            expect(fill, greaterThan(500));
            expect(mismatches, lessThan(480 * 300 * .02));
          }
        }
      },
    );
  }

  for (final animated in [false, true]) {
    test(
      'Remix opacity blends text and ink in ${animated ? 'GIF' : 'JPEG'} output',
      () async {
        final input = img.Image(width: 320, height: 200);
        final image = await decodeCaptionImage(img.encodePng(input));
        addTearDown(image.dispose);
        const frame = RemixFrame(Rect.fromLTWH(0, 0, 320, 200));
        const captions = [
          ImageCaption(
            text: 'X',
            center: Offset(.5, .5),
            size: .28,
            color: Color(0x80ffffff),
          ),
        ];
        const strokes = [
          (
            pen: (color: Color(0x80ffffff), width: 28.0),
            points: [Offset(32, 32)],
          ),
        ];
        final bytes = animated
            ? await (await RemixGif.open(img.encodeGif(input))).render(
                captions,
                frame: frame,
                strokes: strokes,
                cancellation: LocalMediaCancellation(),
              )
            : await renderCaptionJpeg(
                image,
                captions,
                frame: frame,
                strokes: strokes,
              );
        final result = img.decodeImage(bytes)!;
        expect(result.getPixel(32, 32).r, closeTo(128, 5));
        final text = result
            .where((p) => p.x > 90 && p.x < 230)
            .map((p) => p.r)
            .reduce(math.max);
        expect(text, closeTo(128, 12));
      },
    );
  }

  test('Remix zero opacity leaves neither ink nor text shadows', () async {
    final input = img.Image(width: 320, height: 200);
    img.fill(input, color: img.ColorRgb8(255, 255, 255));
    final image = await decodeCaptionImage(img.encodePng(input));
    addTearDown(image.dispose);
    final bytes = await renderCaptionJpeg(
      image,
      const [ImageCaption(text: 'Hidden', color: Colors.transparent)],
      frame: const RemixFrame(Rect.fromLTWH(0, 0, 320, 200)),
      strokes: const [
        (
          pen: (color: Colors.transparent, width: 28.0),
          points: [Offset(32, 32)],
        ),
      ],
    );
    expect(img.decodeJpg(bytes)!.every((p) => p.r > 250), isTrue);
  });

  test(
    'Remix tools crop original pixels, reflect ink and preserve readable text',
    () async {
      final input = img.Image(width: 320, height: 200);
      img.fill(input, color: img.ColorRgb8(26, 41, 70));
      img.fillRect(
        input,
        x1: 40,
        y1: 20,
        x2: 79,
        y2: 179,
        color: img.ColorRgb8(230, 40, 25),
      );
      final image = await decodeCaptionImage(img.encodePng(input));
      addTearDown(image.dispose);
      const frame = RemixFrame(Rect.fromLTRB(40, 20, 280, 180), mirror: true);
      const caption = ImageCaption(
        text: 'Ab',
        angle: .6,
        center: Offset(.375, .5),
        color: Colors.yellow,
        size: .18,
      );
      const ink = (
        pen: (color: Colors.green, width: 12.0),
        points: [Offset(90, 40), Offset(180, 40)],
      );
      final jpeg = img.decodeJpg(
        await renderCaptionJpeg(image, [caption], frame: frame, strokes: [ink]),
      )!;
      expect((jpeg.width, jpeg.height), (240, 160));
      expect(jpeg.getPixel(230, 50).r, greaterThan(210));
      expect(jpeg.getPixel(10, 50).r, lessThan(40));
      expect(jpeg.getPixel(170, 20).g, greaterThan(140));
      expect(jpeg.getPixel(70, 20).g, lessThan(55));
      final readable = img.decodeJpg(
        await renderCaptionJpeg(image, [
          caption.copyWith(center: const Offset(.625, .5)),
        ], frame: RemixFrame(frame.crop)),
      )!;
      var yellow = 0;
      for (final p in jpeg) {
        if (p.y < 32 || p.x < 100 || p.x >= 200) continue;
        if (p.r > 210 && p.g > 210) yellow++;
        expect(p.g, closeTo(readable.getPixel(p.x, p.y).g, 5));
      }
      expect(yellow, greaterThan(100));
      const camera = CaptionCamera(zoom: 2, focus: Offset(.4, .6));
      final projected = frame.project(const Size(320, 460), camera);
      const original = Offset(110, 75);
      expect(
        (frame.source(frame.screen(original, projected), projected) - original)
            .distance,
        lessThan(1e-8),
      );
    },
  );

  test(
    'rotated captions stay visible beyond the image and clip in the JPEG',
    () async {
      final input = img.Image(width: 600, height: 240);
      img.fill(input, color: img.ColorRgb8(112, 112, 112));
      final source = await decodeCaptionImage(img.encodePng(input));
      addTearDown(source.dispose);
      const viewport = Size(600, 400);
      const fitTop = 80;
      for (final font in CaptionFont.values) {
        final caption = ImageCaption(
          text: 'Tilted caption',
          angle: math.pi / 3,
          center: const Offset(.65, -.025),
          font: font,
          size: .12,
        );
        final geometry = CaptionLayout(caption, captionImageSize(source));
        expect(geometry.center, const Offset(390, -6));
        expect(geometry.hitTest(geometry.center, 0), isTrue);
        geometry.dispose();
        final recorder = ui.PictureRecorder();
        CaptionPainter(source, [caption]).paint(Canvas(recorder), viewport);
        final picture = recorder.endRecording();
        final preview = await picture.toImage(600, 400);
        try {
          final rgba = (await preview.toByteData())!;
          expect(
            Iterable<int>.generate(600 * fitTop)
                .any((pixel) => rgba.getUint8(pixel * 4 + 3) != 0),
            isTrue,
          );
          final jpeg = await renderCaptionJpeg(source, [caption]);
          expect(LocalMediaFormat.detect(jpeg), LocalMediaFormat.jpeg);
          final exported = img.decodeJpg(jpeg)!;
          expect((exported.width, exported.height), (600, 240));
          var markedPixels = 0;
          var errorAcrossMarks = 0;
          for (final pixel in exported) {
            final offset = ((pixel.y + fitTop) * 600 + pixel.x) * 4;
            final expected = rgba.getUint8(offset);
            if ((expected - 112).abs() <= 40) continue;
            errorAcrossMarks += (pixel.r.toInt() - expected).abs();
            markedPixels++;
          }
          expect(markedPixels, greaterThan(100));
          expect(errorAcrossMarks / markedPixels, lessThan(8));
          expect(exported.any((p) => p.r > 240), isTrue);
          expect(exported.any((p) => p.r < 85), isTrue);
          expect(exported.getPixel(300, 235).r, closeTo(112, 2));
        } finally {
          preview.dispose();
          picture.dispose();
        }
      }
    },
  );

  test(
    'transparent source pixels use a white matte in preview and JPEG',
    () async {
      final input = img.Image(width: 80, height: 40, numChannels: 4);
      img.fill(input, color: img.ColorRgba8(30, 60, 90, 128));
      final source = await decodeCaptionImage(img.encodePng(input));
      addTearDown(source.dispose);
      const captions = [ImageCaption(text: 'Outside', center: Offset(.5, -2))];
      final recorder = ui.PictureRecorder();
      CaptionPainter(
        source,
        captions,
      ).paint(Canvas(recorder), captionImageSize(source));
      final picture = recorder.endRecording();
      final preview = await picture.toImage(80, 40);
      try {
        final rgba = (await preview.toByteData())!;
        expect(rgba.getUint8(3), 255);
        expect(rgba.getUint8(0), closeTo(142, 1));
        expect(rgba.getUint8(1), closeTo(157, 1));
        expect(rgba.getUint8(2), closeTo(172, 1));
        final exported = img.decodeJpg(
          await renderCaptionJpeg(source, captions),
        )!;
        expect(
          exported.every(
            (pixel) =>
                (pixel.r - rgba.getUint8(0)).abs() <= 3 &&
                (pixel.g - rgba.getUint8(1)).abs() <= 3 &&
                (pixel.b - rgba.getUint8(2)).abs() <= 3,
          ),
          isTrue,
        );
      } finally {
        preview.dispose();
        picture.dispose();
      }
    },
  );

  test(
    'EXIF orientation is applied to the preview and flattened in output',
    () async {
      final jpeg = img.Image(width: 80, height: 40);
      img.fill(jpeg, color: img.ColorRgb8(25, 30, 200));
      img.fillRect(
        jpeg,
        x1: 0,
        y1: 0,
        x2: 39,
        y2: 39,
        color: img.ColorRgb8(220, 20, 20),
      );
      jpeg.exif.imageIfd.orientation = 6;
      final oriented = await decodeCaptionImage(img.encodeJpg(jpeg));
      addTearDown(oriented.dispose);
      expect(captionImageSize(oriented), const Size(40, 80));
      final exported = img.decodeJpg(
        await renderCaptionJpeg(
          oriented,
          const [ImageCaption(text: 'A', angle: math.pi / 4)],
        ),
      )!;
      expect((exported.width, exported.height), (40, 80));
      expect(exported.getPixel(10, 10).r, greaterThan(190));
      expect(exported.getPixel(10, 72).b, greaterThan(170));
    },
  );

  test(
    'the existing still AVIF fixture can be captioned and exported',
    () async {
      final bytes = await File(
        'packages/extended_image/test/fixtures/red.avif',
      ).readAsBytes();
      final source = await decodeCaptionImage(bytes);
      addTearDown(source.dispose);
      final exported = img.decodeJpg(
        await renderCaptionJpeg(source, const [ImageCaption(text: 'AVIF')]),
      )!;
      expect((exported.width, exported.height), (source.width, source.height));
      expect(exported.getPixel(0, 0).r, greaterThan(240));
    },
  );

  test(
    'a GIF and malformed bytes cannot start a still caption draft',
    () async {
      final gif = img.encodeGif(img.Image(width: 12, height: 12));
      await expectLater(
        decodeCaptionImage(gif),
        throwsA(isA<LocalMediaUnsupported>()),
      );
      await expectLater(
        decodeCaptionImage(
          img.encodePng(img.Image(width: 4, height: 4)).sublist(0, 15),
        ),
        throwsA(isA<Exception>()),
      );
    },
  );
}
