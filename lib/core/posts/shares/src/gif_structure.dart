import 'dart:typed_data';

typedef GifStructure = ({
  int width,
  int height,
  List<int> delays,
  // Absent means play once. Zero means loop indefinitely.
  int? repeat,
});

const gifLocalDecodeBudget = (frames: 500, pixels: 256000000);

/// Read block boundaries and raw centisecond delays without retaining pixels.
GifStructure readGifStructure(
  Uint8List bytes, {
  required int maxBytes,
  required int maxPixels,
  bool requireFixedTiming = false,
  bool allowTrailingData = false,
  ({int frames, int pixels})? decodeBudget,
}) {
  if (bytes.length < 14 || bytes.length > maxBytes) {
    throw const FormatException('Invalid GIF');
  }
  final reader = _GifReader(bytes);
  final signature = String.fromCharCodes(reader.take(6));
  if (signature != 'GIF89a' && signature != 'GIF87a') {
    throw const FormatException('Invalid GIF');
  }
  final width = reader.word();
  final height = reader.word();
  if (width <= 0 || height <= 0 || width > maxPixels ~/ height) {
    throw const FormatException('Invalid GIF');
  }
  final flags = reader.byte();
  reader.take(2);
  if (flags & 0x80 != 0) reader.take(3 * (1 << ((flags & 7) + 1)));
  int? repeat;
  var fits = true;
  var delay = 0;
  final delays = <int>[];
  var ended = false;
  while (reader.position < bytes.length) {
    final marker = reader.byte();
    if (marker == 0x3b) {
      ended = allowTrailingData || reader.position == bytes.length;
      break;
    }
    if (marker == 0x21) {
      final label = reader.byte();
      if (label == 0xf9) {
        if (reader.byte() != 4) throw const FormatException('Invalid GIF');
        final control = reader.byte();
        if (requireFixedTiming && (control & 2 != 0 || delay != 0)) {
          throw const FormatException('Invalid GIF');
        }
        delay = reader.word();
        reader.byte();
        if (reader.byte() != 0) throw const FormatException('Invalid GIF');
      } else if (label == 0xff) {
        final application = String.fromCharCodes(reader.take(reader.byte()));
        final recognized =
            application == 'NETSCAPE2.0' || application == 'ANIMEXTS1.0';
        final data = reader.blocks(capture: recognized);
        if (recognized) {
          if (data.length != 3 || data[0] != 1) {
            throw const FormatException('Invalid GIF');
          }
          repeat = data[1] | (data[2] << 8);
        }
      } else {
        if (requireFixedTiming && label == 0x01) {
          throw const FormatException('Invalid GIF');
        }
        reader.blocks();
      }
    } else if (marker == 0x2c) {
      final x = reader.word();
      final y = reader.word();
      final frameWidth = reader.word();
      final frameHeight = reader.word();
      fits &=
          frameWidth > 0 &&
          frameHeight > 0 &&
          x + frameWidth <= width &&
          y + frameHeight <= height;
      if (!fits) throw const FormatException('Invalid GIF');
      final flags = reader.byte();
      if (flags & 0x80 != 0) reader.take(3 * (1 << ((flags & 7) + 1)));
      final codeSize = reader.byte();
      if (codeSize < 2 || codeSize > 8) {
        throw const FormatException('Invalid GIF');
      }
      reader.blocks();
      delays.add(delay);
      if (decodeBudget != null &&
          (delays.length > decodeBudget.frames ||
              width * height * delays.length > decodeBudget.pixels)) {
        throw const FormatException('Invalid GIF');
      }
      delay = 0;
    } else {
      throw const FormatException('Invalid GIF');
    }
  }
  if (!ended || delays.isEmpty) throw const FormatException('Invalid GIF');

  return (width: width, height: height, delays: delays, repeat: repeat);
}

class _GifReader {
  _GifReader(this.bytes);
  final Uint8List bytes;
  var position = 0;
  int byte() {
    if (position >= bytes.length) throw const FormatException('Truncated GIF');
    return bytes[position++];
  }

  int word() => byte() | (byte() << 8);
  Uint8List take(int count) {
    if (count < 0 || position + count > bytes.length) {
      throw const FormatException('Truncated GIF block');
    }
    final result = Uint8List.sublistView(bytes, position, position + count);
    position += count;
    return result;
  }

  List<int> blocks({bool capture = false}) {
    final result = <int>[];
    for (var size = byte(); size != 0; size = byte()) {
      final block = take(size);
      if (capture) {
        if (result.length + size > 3) {
          throw const FormatException('Invalid GIF loop block');
        }
        result.addAll(block);
      }
    }
    return result;
  }
}
