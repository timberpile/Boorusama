import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_libavif/flutter_libavif.dart';
import 'package:image/image.dart' as img;
import 'package:kurumi/material.dart';

import '../../local_media/local_media_models.dart';

part 'caption_background.dart';

enum CaptionFont {
  sans('sans-serif'),
  serif('serif'),
  mono('monospace'),
  fredoka('Fredoka'),
  caveat('Caveat'),
  lilita('LilitaOne'),
  parisienne('Parisienne'),
  cormorant('CormorantGaramond');

  const CaptionFont(this.family);
  final String family;

  TextStyle get style => TextStyle(
    fontFamily: family,
    fontStyle: this == cormorant ? FontStyle.italic : FontStyle.normal,
    fontWeight: this == parisienne || this == lilita
        ? FontWeight.normal
        : FontWeight.w700,
  );
}

@immutable
class ImageCaption {
  const ImageCaption({
    this.id = 0,
    this.text = '',
    this.center = const Offset(.5, .68),
    this.size = initialSize,
    this.angle = 0,
    this.font = CaptionFont.sans,
    this.alignment = TextAlign.center,
    Color? color,
    this.background = CaptionBackground.plain,
    this.mirrorBackground = false,
    this.mirrorBackgroundVertical = false,
    this.direction = TextDirection.ltr,
  }) : _color = color;

  static const initialSize = .068;

  final int id;

  final String text;
  final Offset center;
  final double size;
  final double angle;
  final CaptionFont font;
  final TextAlign alignment;
  final Color? _color;
  final CaptionBackground background;
  final bool mirrorBackground;
  final bool mirrorBackgroundVertical;
  static Color _automaticInk(CaptionBackground background) =>
      background == CaptionBackground.plain ? Colors.white : Colors.black;

  Color get color => _color ?? _automaticInk(background);

  // The picker returns RGBA even when only opacity changed. Keep automatic
  // black/white contrast while carrying the chosen opacity between styles.
  Color? _inkFor(CaptionBackground? next) {
    final ink = _color;
    if (next == null ||
        ink == null ||
        ink.withAlpha(255) != _automaticInk(background)) {
      return ink;
    }
    return _automaticInk(next).withValues(alpha: ink.a);
  }

  final TextDirection direction;

  bool get isEmpty => text.trim().isEmpty;

  ImageCaption copyWith({
    String? text,
    Offset? center,
    double? size,
    double? angle,
    CaptionFont? font,
    TextAlign? alignment,
    Color? color,
    CaptionBackground? background,
    bool? mirrorBackground,
    bool? mirrorBackgroundVertical,
    TextDirection? direction,
  }) => ImageCaption(
    id: id,
    text: text ?? this.text,
    center: center ?? this.center,
    size: size ?? this.size,
    angle: _wrapAngle(angle ?? this.angle),
    font: font ?? this.font,
    alignment: alignment ?? this.alignment,
    color: color ?? _inkFor(background),
    background: background ?? this.background,
    mirrorBackground: mirrorBackground ?? this.mirrorBackground,
    mirrorBackgroundVertical:
        mirrorBackgroundVertical ?? this.mirrorBackgroundVertical,
    direction: direction ?? this.direction,
  );
}

Size captionImageSize(ui.Image image) =>
    Size(image.width.toDouble(), image.height.toDouble());

Offset captionRotate(Offset point, double angle) => Offset(
  point.dx * math.cos(angle) - point.dy * math.sin(angle),
  point.dx * math.sin(angle) + point.dy * math.cos(angle),
);

double _wrapAngle(double angle) => angle.abs() <= math.pi
    ? angle
    : (angle + math.pi) % (2 * math.pi) - math.pi;

/// Caption layout uses decoded image pixels in both preview and export.
class CaptionLayout {
  CaptionLayout(ImageCaption caption, Size imageSize, {Size? canvasSize})
    : angle = caption.angle,
      center = Offset(
        caption.center.dx * imageSize.width,
        caption.center.dy * imageSize.height,
      ) {
    // Apply the 8-pixel minimum before crop fitting and manual scaling.
    final fontSize = math.max<double>(
      8,
      imageSize.shortestSide * ImageCaption.initialSize,
    );
    final padding = math.max<double>(1, fontSize * .45);
    final background = caption.background;
    final plain = background == CaptionBackground.plain;
    _mirror = caption.mirrorBackground;
    _mirrorVertical = caption.mirrorBackgroundVertical;
    _opacity = caption.color.a;
    _text = TextPainter(
      text: TextSpan(
        text: caption.text,
        style: caption.font.style.copyWith(
          fontSize: fontSize,
          color: plain ? caption.color : caption.color.withValues(alpha: 1),
          shadows: [
            if (plain)
              Shadow(
                color: Colors.black.withValues(
                  alpha: caption.color.a * 245 / 255,
                ),
                offset: Offset(0, fontSize * .075),
                blurRadius: fontSize * .12,
              ),
          ],
        ),
      ),
      textAlign: caption.alignment,
      textDirection: caption.direction,
    )..layout();
    _shape = plain ? null : _CaptionShape(background, _text.size, fontSize);
    // Lay out only hard breaks. Fit the complete block before applying the
    // user's scale so pinch gestures can still enlarge it beyond the canvas.
    final natural =
        _shape?.bounds.size ?? _text.size + Offset(padding * 2, padding * 2);
    final available = canvasSize ?? imageSize;
    final fit = math.min(
      available.width / natural.width,
      available.height / natural.height,
    );
    _scale = math.min(1, fit) * caption.size / ImageCaption.initialSize;
    bounds = Rect.fromCenter(
      center: Offset.zero,
      width: natural.width * _scale,
      height: natural.height * _scale,
    );
  }

  final double angle;
  late final TextPainter _text;
  late final _CaptionShape? _shape;
  late final bool _mirror;
  late final bool _mirrorVertical;
  late final double _opacity;
  late final double _scale;
  final Offset center;
  late final Rect bounds;

  bool hitTest(Offset point, double padding) =>
      bounds.inflate(padding).contains(captionRotate(point - center, -angle));

  void paint(Canvas canvas, {Color? selection, double selectionStroke = 1}) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    if (selection != null) {
      canvas.drawRect(
        bounds,
        Paint()
          ..color = selection
          ..strokeWidth = selectionStroke
          ..style = PaintingStyle.stroke,
      );
    }
    canvas.scale(_scale);
    final shape = _shape;
    if (shape != null && _opacity < 1) {
      canvas.saveLayer(
        shape.bounds,
        Paint()..color = Colors.white.withValues(alpha: _opacity),
      );
    }
    shape?.paint(canvas, mirror: _mirror, vertical: _mirrorVertical);
    _text.paint(canvas, Offset(-_text.width / 2, -_text.height / 2));
    if (shape != null && _opacity < 1) canvas.restore();
    canvas.restore();
  }

  void dispose() => _text.dispose();
}

/// The camera is only used to project image pixels into the editor viewport.
@immutable
class CaptionCamera {
  const CaptionCamera({
    this.zoom = 1,
    this.focus = const Offset(.5, .5),
    this.lift = 0,
  });

  final double lift;

  final double zoom;
  final Offset focus;

  Rect imageRect(Size viewport, Size image) {
    final fit = applyBoxFit(BoxFit.contain, image, viewport).destination;
    final size = fit * zoom;
    double origin(double window, double length, double focal) => length < window
        ? (window - length) / 2
        : (window / 2 - focal * length).clamp(window - length, 0);
    return Offset(
          origin(viewport.width, size.width, focus.dx),
          origin(viewport.height, size.height, focus.dy) - lift,
        ) &
        size;
  }
}

enum RemixTool { text, draw, crop }

typedef Pen = ({Color color, double width});
typedef InkStroke = ({Pen pen, List<Offset> points});

@immutable
class RemixFrame {
  const RemixFrame(this.crop, {this.mirror = false});
  final Rect crop;
  final bool mirror;

  Offset reflect(Offset point) =>
      mirror ? Offset(crop.left + crop.right - point.dx, point.dy) : point;

  Rect project(Size viewport, CaptionCamera camera) =>
      camera.imageRect(viewport, crop.size);

  Offset source(Offset point, Rect projected) => reflect(
    crop.topLeft + (point - projected.topLeft) / (projected.width / crop.width),
  );

  Offset screen(Offset point, Rect projected) =>
      projected.topLeft +
      (reflect(point) - crop.topLeft) * (projected.width / crop.width);
}

class CaptionPainter extends CustomPainter {
  const CaptionPainter(
    this.image,
    this.captions, {
    this.camera = const CaptionCamera(),
    this.clipToImage = false,
    this.transparent = false,
    this.frame,
    this.strokes = const [],
    this.cropOverlay,
    this.selectedId,
    this.selection,
  });

  final ui.Image image;
  final List<ImageCaption> captions;
  final CaptionCamera camera;
  final bool clipToImage;
  final bool transparent;
  final RemixFrame? frame;
  final List<InkStroke> strokes;
  final Rect? cropOverlay;
  final int? selectedId;
  final Color? selection;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final imageSize = captionImageSize(image);
    final rect = Offset.zero & imageSize;
    final view = frame ?? RemixFrame(rect);
    final viewport = view.project(size, camera);
    final scale = viewport.width / view.crop.width;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(viewport.left, viewport.top);
    canvas.scale(scale);
    canvas.translate(-view.crop.left, -view.crop.top);
    canvas.save();
    canvas.clipRect(view.crop);
    if (view.mirror) {
      canvas.translate(view.crop.left + view.crop.right, 0);
      canvas.scale(-1, 1);
    }
    if (!transparent) canvas.drawRect(rect, Paint()..color = Colors.white);
    canvas.drawImageRect(
      image,
      rect,
      rect,
      Paint()..filterQuality = FilterQuality.medium,
    );
    for (final stroke in strokes) {
      final brush = Paint()
        ..color = stroke.pen.color
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = stroke.pen.width;
      if (stroke.points.length == 1) {
        canvas.drawCircle(stroke.points.first, stroke.pen.width / 2, brush);
      } else {
        canvas.drawPath(
          Path()..addPolygon(stroke.points, false),
          brush..style = PaintingStyle.stroke,
        );
      }
    }
    canvas.restore();
    if (clipToImage) canvas.clipRect(view.crop);
    for (final caption in captions) {
      if (caption.isEmpty) continue;
      final layout = CaptionLayout(
        caption,
        imageSize,
        canvasSize: (cropOverlay ?? view.crop).size,
      );
      canvas.save();
      if (view.mirror) {
        canvas.translate(view.reflect(layout.center).dx - layout.center.dx, 0);
      }
      try {
        layout.paint(
          canvas,
          selection: selectedId == caption.id ? selection : null,
          selectionStroke: 1.5 / scale,
        );
      } finally {
        canvas.restore();
        layout.dispose();
      }
    }
    canvas.restore();
    if (cropOverlay case final crop?) {
      final box = Rect.fromPoints(
        view.screen(crop.topLeft, viewport),
        view.screen(crop.bottomRight, viewport),
      );
      canvas.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRect(box),
        Paint()..color = Colors.black54,
      );
      canvas.drawRect(
        box,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      for (final point in [
        box.topLeft,
        box.topRight,
        box.bottomLeft,
        box.bottomRight,
        box.centerLeft,
        box.centerRight,
        box.topCenter,
        box.bottomCenter,
      ]) {
        canvas.drawCircle(point, 5, Paint()..color = Colors.white);
      }
    }
  }

  @override
  bool shouldRepaint(CaptionPainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.strokes != strokes ||
      oldDelegate.cropOverlay != cropOverlay ||
      oldDelegate.image != image ||
      oldDelegate.captions != captions ||
      oldDelegate.camera != camera ||
      oldDelegate.clipToImage != clipToImage ||
      oldDelegate.transparent != transparent ||
      oldDelegate.selectedId != selectedId ||
      oldDelegate.selection != selection;
}

const captionMaxDimension = 8192;
const captionMaxPixels = 24 * 1024 * 1024;

Future<ui.Image> decodeCaptionImage(Uint8List bytes) async {
  final format = LocalMediaFormat.detect(bytes);
  // The library has no AVIF input format. Its ISO container signature also
  // matches AVIF, so let the Viewer's AVIF codec validate that container here.
  if (format == LocalMediaFormat.mp4) return _decodeStillAvif(bytes);
  if (format == LocalMediaFormat.gif || (format?.isVideo ?? false)) {
    throw const LocalMediaUnsupported();
  }
  // Some platforms decode APNG as a single PNG frame. Reject its animation
  // chunk before handing it to the platform codec.
  if (format == LocalMediaFormat.png) {
    final data = ByteData.sublistView(bytes);
    for (var offset = 8; offset + 12 <= bytes.length;) {
      final type = data.getUint32(offset + 4);
      if (type == 0x6163544c) throw const LocalMediaUnsupported(); // acTL
      if (type == 0x49444154) break; // IDAT
      offset += 12 + data.getUint32(offset);
    }
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      // Bound the simultaneous full-size decode and export allocations.
      if (descriptor.width > captionMaxDimension ||
          descriptor.height > captionMaxDimension ||
          descriptor.width * descriptor.height > captionMaxPixels) {
        throw const LocalMediaLimit();
      }
      return await _decodeSingleFrame(descriptor);
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<ui.Image> _decodeStillAvif(Uint8List bytes) async {
  final decoder = await AvifSequenceDecoder.open(
    bytes,
    options: const AvifDecodeOptions(
      maxDimension: captionMaxDimension,
      maxPixels: captionMaxPixels,
      maxInputBytes: LocalMediaImportBudget.imageBytes,
    ),
  );
  try {
    if (decoder.info.frameCount != 1) throw const LocalMediaUnsupported();
    final frame = (await decoder.nextFrame())?.image;
    if (frame == null) throw const LocalMediaUnsupported();
    final pixels = await ui.ImmutableBuffer.fromUint8List(frame.pixels);
    final descriptor = ui.ImageDescriptor.raw(
      pixels,
      width: frame.width,
      height: frame.height,
      rowBytes: frame.rowBytes,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    try {
      return await _decodeSingleFrame(descriptor);
    } finally {
      descriptor.dispose();
      pixels.dispose();
    }
  } finally {
    decoder.dispose();
  }
}

Future<ui.Image> _decodeSingleFrame(ui.ImageDescriptor descriptor) async {
  final codec = await descriptor.instantiateCodec();
  try {
    if (codec.frameCount != 1) throw const LocalMediaUnsupported();
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

Future<Uint8List> renderCaptionJpeg(
  ui.Image image,
  List<ImageCaption> captions, {
  RemixFrame? frame,
  List<InkStroke> strokes = const [],
}) async {
  final pixels = await renderCaptionPixels(
    image,
    captions,
    frame: frame,
    strokes: strokes,
  );
  return compute(_encodeJpeg, pixels);
}

Future<(int, int, ByteData)> renderCaptionPixels(
  ui.Image image,
  List<ImageCaption> captions, {
  RemixFrame? frame,
  List<InkStroke> strokes = const [],
  bool transparent = false,
}) async {
  final size = frame?.crop.size ?? captionImageSize(image);
  final recorder = ui.PictureRecorder();
  CaptionPainter(
    image,
    captions,
    frame: frame,
    strokes: strokes,
    clipToImage: true,
    transparent: transparent,
  ).paint(Canvas(recorder), size);
  final picture = recorder.endRecording();
  try {
    final output = await picture.toImage(
      size.width.toInt(),
      size.height.toInt(),
    );
    try {
      final rgba = await output.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (rgba == null) throw StateError('Image encoding failed');
      return (output.width, output.height, rgba);
    } finally {
      output.dispose();
    }
  } finally {
    picture.dispose();
  }
}

Uint8List _encodeJpeg((int, int, ByteData) pixels) {
  final (width, height, rgba) = pixels;
  final image = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
  );
  return img.encodeJpg(image, quality: 95);
}
