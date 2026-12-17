part of 'caption_composition.dart';

enum CaptionBackground { plain, speech, thought, shout, caption }

// Shape geometry is in unscaled image pixels, centered on the glyphs. The
// text area stays inside the inner edges, including on wrapped captions.
class _CaptionShape {
  _CaptionShape(this.kind, Size text, this.em) {
    // The highest inward notch on the cloud's left is at (.64, .55)
    // of its radii. For tall text, move that notch outside the text width.
    final cloudHeight = math.max(
      text.height * 1.35 + em * 1.1,
      (text.height + em * .3) / .72,
    );
    final (width, height) = switch (kind) {
      CaptionBackground.speech => (
        text.width * 1.42 + em * .45,
        text.height * 1.42 + em * 1.15,
      ),
      CaptionBackground.thought => (
        cloudHeight * .55 >= text.height + em * .25
            ? text.width * 1.28 + em * .6
            : (text.width + em * .3) / .64,
        cloudHeight,
      ),
      CaptionBackground.shout => (
        (text.width + em * .35) / .59,
        (text.height + em * .3) / .51,
      ),
      CaptionBackground.caption => (
        text.width + em * .98,
        text.height + em * .94,
      ),
      CaptionBackground.plain => throw ArgumentError.value(kind),
    };
    final x = math.max(width / 2, em);
    final y = height / 2;
    final rect = Rect.fromLTRB(-x, -y, x, y);
    path = switch (kind) {
      CaptionBackground.speech =>
        Path()
          ..arcTo(rect, 2.55, math.pi * 2 - .26, true)
          ..quadraticBezierTo(-.84 * x, .98 * y, -1.02 * x, y)
          ..quadraticBezierTo(-.88 * x, .79 * y, -.83 * x, .56 * y)
          ..close(),
      CaptionBackground.thought =>
        Path()
          ..moveTo(-.9 * x, .12 * y)
          ..cubicTo(-1.11 * x, -.12 * y, -.96 * x, -.61 * y, -.64 * x, -.55 * y)
          ..cubicTo(-.65 * x, -.86 * y, -.39 * x, -.99 * y, -.2 * x, -.77 * y)
          ..cubicTo(-.08 * x, -1.1 * y, .23 * x, -1.1 * y, .35 * x, -.77 * y)
          ..cubicTo(.55 * x, -.94 * y, .82 * x, -.78 * y, .78 * x, -.43 * y)
          ..cubicTo(1.08 * x, -.37 * y, 1.08 * x, .26 * y, .8 * x, .36 * y)
          ..cubicTo(.87 * x, .72 * y, .6 * x, .92 * y, .4 * x, .72 * y)
          ..cubicTo(.32 * x, 1.07 * y, -.06 * x, 1.12 * y, -.2 * x, .79 * y)
          ..cubicTo(-.35 * x, 1.04 * y, -.64 * x, .93 * y, -.64 * x, .62 * y)
          ..cubicTo(-.93 * x, .75 * y, -1.07 * x, .41 * y, -.9 * x, .12 * y)
          ..close()
          ..addOval(
            Rect.fromCircle(
              center: Offset(-.83 * x - .27 * em, .7 * y + .23 * em),
              radius: .26 * em,
            ),
          )
          ..addOval(
            Rect.fromCircle(
              center: Offset(-.83 * x - .61 * em, .7 * y + .75 * em),
              radius: .18 * em,
            ),
          ),
      CaptionBackground.shout =>
        Path()..addPolygon([
          for (final (u, v) in const [
            (-1.0, -.14),
            (-.67, -.26),
            (-.87, -.66),
            (-.44, -.51),
            (-.47, -.91),
            (-.13, -.63),
            (.03, -1.0),
            (.19, -.66),
            (.5, -.97),
            (.46, -.56),
            (.8, -.72),
            (.65, -.36),
            (.96, -.27),
            (.72, .02),
            (.92, .25),
            (.61, .35),
            (.72, .71),
            (.31, .53),
            (.2, .94),
            (-.05, .59),
            (-.33, .91),
            (-.36, .55),
            (-.71, .75),
            (-.59, .41),
            (-.92, .41),
            (-.69, .09),
          ])
            Offset(u * x, v * y),
        ], true),
      CaptionBackground.caption =>
        Path()
          ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(.33 * em))),
      CaptionBackground.plain => throw ArgumentError.value(kind),
    };
    // arcTo control points extend past the ellipse. Use its visible edge
    // and tail so selection and keyboard reveal track the actual artwork.
    final extent =
        (kind == CaptionBackground.speech
                ? Rect.fromLTRB(-1.02 * x, -y, x, y)
                : path.getBounds())
            .inflate(.18 * em);
    bounds = Rect.fromCenter(
      center: Offset.zero,
      width: 2 * math.max(-extent.left, extent.right),
      height: 2 * math.max(-extent.top, extent.bottom),
    );
  }

  final CaptionBackground kind;
  final double em;
  late final Path path;
  late final Rect bounds;

  void paint(Canvas canvas, {bool mirror = false, bool vertical = false}) {
    canvas.save();
    canvas.scale(mirror ? -1 : 1, vertical ? -1 : 1);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = .29 * em
      ..color = Colors.white;
    canvas.drawPath(path, paint);
    paint
      ..style = PaintingStyle.fill
      ..color = kind == CaptionBackground.caption
          ? const Color(0xfffff586)
          : Colors.white;
    canvas.drawPath(path, paint);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = .09 * em
      ..color = Colors.black;
    canvas.drawPath(path, paint);
    canvas.restore();
  }
}

class CaptionBackgroundPreview extends CustomPainter {
  const CaptionBackgroundPreview(this.kind);
  final CaptionBackground kind;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = _CaptionShape(kind, const Size(28, 10), 10);
    final scale = math.min(
      size.width / shape.bounds.width,
      size.height / shape.bounds.height,
    );
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    shape.paint(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(CaptionBackgroundPreview oldDelegate) =>
      oldDelegate.kind != kind;
}
