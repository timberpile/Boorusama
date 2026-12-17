import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as image;

import 'gif_export_contract.dart';
import 'gif_structure.dart';

/// Parse the entire container strictly; the image decoder alone accepts some
/// truncated files. Decode frames one at a time to keep memory bounded.
GifOutputValidation inspectGifOutput(
  Uint8List bytes, {
  bool requireFixedTiming = false,
  ({int frames, int pixels})? decodeBudget,
  (int, int)? expectedCanvas,
}) {
  const invalid = GifOutputValidation(
    fullDecodeSucceeded: false,
    canvasWidth: null,
    canvasHeight: null,
    allFramesMatchCanvas: false,
    frameCount: null,
    frameDelayCentiseconds: null,
    infiniteLoop: null,
  );
  try {
    final (:width, :height, :delays, :repeat) = readGifStructure(
      bytes,
      maxBytes: GifExportPlan.maxOutputBytes,
      maxPixels: GifExportPlan.maxFramePixels,
      requireFixedTiming: requireFixedTiming,
      decodeBudget: decodeBudget,
    );
    if (expectedCanvas != null && (width, height) != expectedCanvas) {
      return invalid;
    }
    final decoder = image.GifDecoder();
    final info = decoder.startDecode(bytes);
    if (info == null || info.numFrames != delays.length) return invalid;
    for (var frame = 0; frame < info.numFrames; frame++) {
      if (decoder.decodeFrame(frame) == null) return invalid;
    }
    return GifOutputValidation(
      fullDecodeSucceeded: true,
      sha256: sha256.convert(bytes).toString(),
      canvasWidth: width,
      canvasHeight: height,
      allFramesMatchCanvas: true,
      frameCount: delays.length,
      frameDelayCentiseconds: delays,
      infiniteLoop: repeat == null ? null : repeat == 0,
    );
  } on Exception {
    return invalid;
    // Malformed third-party image bytes may raise a bounds error in the decoder.
    // ignore: avoid_catching_errors
  } on RangeError {
    return invalid;
  }
}
