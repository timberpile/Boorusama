import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show ValueNotifier, VoidCallback, compute, visibleForTesting;
import 'package:image/image.dart' as img;

import '../../local_media/local_media_models.dart';
import '../shares/src/gif_structure.dart';
import 'caption_composition.dart';

GifStructure _inspect(Uint8List bytes) => readGifStructure(
  bytes,
  maxBytes: LocalMediaImportBudget.imageBytes,
  maxPixels: captionMaxPixels,
  allowTrailingData: true,
  decodeBudget: gifLocalDecodeBudget,
);

enum GifHandoffLimit {
  bytes,
  dimensions,
  frames,
  pixels;

  bool get allowsImport => this == frames || this == pixels;

  static GifHandoffLimit? check({
    required int byteSize,
    required int width,
    required int height,
    required int frameCount,
  }) {
    if (byteSize > LocalMediaImportBudget.imageBytes) return bytes;
    if (width > captionMaxDimension ||
        height > captionMaxDimension ||
        width * height > captionMaxPixels) {
      return dimensions;
    }
    if (frameCount > gifLocalDecodeBudget.frames) return frames;
    if (width * height * frameCount > gifLocalDecodeBudget.pixels) {
      return pixels;
    }
    return null;
  }
}

class RemixGif {
  const RemixGif._(this.bytes, this.info);

  final Uint8List bytes;
  final GifStructure info;

  int? get durationMs {
    if (info.delays.length == 1) return 0;
    if (info.delays.contains(0)) return null;
    return info.delays.reduce((a, b) => a + b) * 10;
  }

  static Future<RemixGif> open(Uint8List bytes) async {
    final info = await compute(_inspect, bytes);
    if (info.width > captionMaxDimension || info.height > captionMaxDimension) {
      throw const LocalMediaLimit();
    }
    return RemixGif._(bytes, info);
  }

  Future<ui.Codec> decoder() async {
    final codec = await ui.instantiateImageCodec(bytes);
    if (codec.frameCount != info.delays.length) {
      codec.dispose();
      throw const LocalMediaUnsupported();
    }
    return codec;
  }

  Future<Uint8List> render(
    List<ImageCaption> captions, {
    required RemixFrame frame,
    required List<InkStroke> strokes,
    required LocalMediaCancellation cancellation,
    void Function(int completed, int total)? onFrame,
  }) async {
    cancellation.check();
    final codec = await decoder();
    try {
      final result = BytesBuilder(copy: false);
      Future<(int, int, ByteData)> nextPixels() async {
        cancellation.check();
        // The native codec composites partial updates and previous disposal.
        final decoded = await codec.getNextFrame();
        try {
          cancellation.check();
          return await renderCaptionPixels(
            decoded.image,
            captions,
            frame: frame,
            strokes: strokes,
            transparent: true,
          );
        } finally {
          decoded.image.dispose();
        }
      }

      // Palette training is CPU intensive. Keep codec reads sequential and
      // overlap only independent encodes. Limit the extra RGBA frame to 4 MiB.
      final pair = frame.crop.width * frame.crop.height <= 1024 * 1024;
      final delays = info.delays;
      var index = 0;
      while (index < delays.length) {
        final first = await nextPixels();
        cancellation.check();
        // Wait for both workers even on error so none outlive this export.
        final batch = await Future.wait([
          compute(_encodeFrame, (first, delays[index], info.repeat)),
          if (pair && index + 1 < delays.length)
            nextPixels().then((pixels) {
              cancellation.check();
              return compute(_encodeFrame, (
                pixels,
                delays[index + 1],
                info.repeat,
              ));
            }),
        ]);
        for (final encoded in batch) {
          cancellation.check();
          // Each single-frame encoder writes a 13-byte logical screen without a
          // global palette, a 19-byte loop extension and one local-palette frame.
          // Retain one header, the original loop policy and one final trailer.
          const header = 13;
          const frameStart = header + 19;
          if (encoded[10] != 0 ||
              encoded[header] != 0x21 ||
              encoded[frameStart] != 0x21 ||
              encoded[frameStart + 1] != 0xf9 ||
              encoded.last != 0x3b) {
            throw const LocalMediaUnsupported();
          }
          if (index == 0) {
            result.add(
              Uint8List.sublistView(
                encoded,
                0,
                info.repeat == null ? header : frameStart,
              ),
            );
          }
          result.add(
            Uint8List.sublistView(encoded, frameStart, encoded.length - 1),
          );
          if (result.length >= LocalMediaImportBudget.imageBytes) {
            throw const LocalMediaLimit();
          }
          index++;
          onFrame?.call(index, delays.length);
        }
      }
      cancellation.check();
      result.addByte(0x3b);
      return result.takeBytes();
    } finally {
      codec.dispose();
    }
  }
}

Uint8List _encodeFrame(((int, int, ByteData), int, int?) request) {
  final ((width, height, data), delay, repeat) = request;
  final rgba = Uint8List.sublistView(data);
  final palette = img.PaletteUint8(256, 4);
  final indexed = img.Image(width: width, height: height, palette: palette);
  final indices = indexed.data!.toUint8List();
  // Index zero stays transparent. Full-canvas frames restore the background
  // before the next frame, including when an opaque pixel becomes transparent.
  final exact = <int, int>{};
  for (var i = 0; i < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    final rgb = (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2];
    var index = exact[rgb];
    if (index == null) {
      if (exact.length == 255) {
        _quantize(rgba, indexed, palette, indices);
        break;
      }
      index = exact.length + 1;
      exact[rgb] = index;
      palette.setRgba(index, rgba[i], rgba[i + 1], rgba[i + 2], 255);
    }
    indices[i ~/ 4] = index;
  }
  final encoder = img.GifEncoder(repeat: repeat ?? 0);
  encoder.addFrame(indexed, duration: delay);
  return encoder.finish()!;
}

void _quantize(
  Uint8List rgba,
  img.Image indexed,
  img.PaletteUint8 palette,
  Uint8List indices,
) {
  final source = img.Image.fromBytes(
    width: indexed.width,
    height: indexed.height,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
  );
  final quantizer = img.NeuralQuantizer(source, numberOfColors: 255);
  final colors = quantizer.palette;
  for (var i = 0; i < 255; i++) {
    palette.setRgba(
      i + 1,
      colors.getRed(i),
      colors.getGreen(i),
      colors.getBlue(i),
      255,
    );
  }
  // A GIF frame usually repeats a small set of RGB values. Cache the exact
  // nearest entries for this palette, including antialiased caption colors.
  // A collision falls back to the same quantizer, so output never changes.
  final cache = Uint32List(8192);
  for (var i = 0; i < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) {
      indices[i ~/ 4] = 0;
      continue;
    }
    final rgb = (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2];
    final slot = (rgb ^ (rgb >> 11) ^ (rgb >> 19)) & (cache.length - 1);
    final entry = cache[slot];
    if (entry != 0 && entry >> 8 == rgb) {
      indices[i ~/ 4] = entry & 255;
      continue;
    }
    final index =
        1 + quantizer.getColorIndexRgb(rgba[i], rgba[i + 1], rgba[i + 2]);
    cache[slot] = (rgb << 8) | index;
    indices[i ~/ 4] = index;
  }
}

/// Only the currently displayed frame is held by the editor. The export decoder
/// is independent so Save always starts at frame zero.
class RemixPlayback extends ValueNotifier<ui.Image> {
  RemixPlayback._(this.gif, this._codec, ui.Image first) : super(first);

  static Future<RemixPlayback> open(RemixGif gif) async {
    final codec = await gif.decoder();
    try {
      final first = await codec.getNextFrame();
      return RemixPlayback._(gif, codec, first.image);
    } catch (_) {
      codec.dispose();
      rethrow;
    }
  }

  final RemixGif gif;
  final ui.Codec _codec;
  Timer? _timer;
  var _frame = 0;
  var _disposed = false;
  var _reading = false;
  var _paused = true;
  late VoidCallback _onError;

  @visibleForTesting
  void reportFailure() {
    if (!_disposed) _onError();
  }

  void play(VoidCallback onError) {
    _paused = false;
    _onError = onError;
    _schedule();
  }

  void pause() {
    _paused = true;
    _timer?.cancel();
  }

  void _schedule() {
    final info = gif.info;
    final count = info.delays.length;
    final repeat = info.repeat;
    if (_paused ||
        _disposed ||
        _reading ||
        count == 1 ||
        (repeat != 0 && _frame + 1 >= count * ((repeat ?? 0) + 1))) {
      return;
    }
    final delay = info.delays[_frame % count];
    // Match browser playback for zero/one-tick GIFs. Export keeps raw delays.
    _timer = Timer(
      Duration(milliseconds: delay < 2 ? 100 : delay * 10),
      _advance,
    );
  }

  Future<void> _advance() async {
    _reading = true;
    try {
      final next = await _codec.getNextFrame();
      if (_disposed) {
        next.image.dispose();
        return;
      }
      final previous = value;
      value = next.image;
      previous.dispose();
      _frame++;
    } catch (_) {
      reportFailure();
      return;
    } finally {
      _reading = false;
    }
    _schedule();
  }

  @override
  void dispose() {
    _disposed = true;
    pause();
    _codec.dispose();
    value.dispose();
    super.dispose();
  }
}
