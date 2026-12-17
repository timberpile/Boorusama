import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import 'caption_composition.dart';

class CaptionStage extends StatefulWidget {
  const CaptionStage({
    required this.image,
    required this.transparent,
    required this.tool,
    required this.frame,
    required this.strokes,
    required this.pen,
    required this.onStroke,
    required this.onCrop,
    required this.visibleBottom,
    required this.captions,
    required this.camera,
    required this.onPan,
    required this.selectedId,
    required this.onEdit,
    required this.onChange,
    required this.onImageTap,
    required this.onCaptionDrag,
    required this.onCaptionDrop,
    required this.onRemove,
    super.key,
  });

  final ui.Image image;
  final bool transparent;
  final RemixTool? tool;
  final RemixFrame frame;
  final List<InkStroke> strokes;
  final Pen pen;
  final ValueChanged<InkStroke> onStroke;
  final ValueChanged<Rect> onCrop;
  final double Function() visibleBottom;
  final List<ImageCaption> captions;
  final ValueListenable<CaptionCamera> camera;
  final ValueChanged<CaptionCamera> onPan;
  final int? selectedId;
  final ValueChanged<ImageCaption>? onEdit;
  final ValueChanged<ImageCaption>? onChange;
  final VoidCallback? onImageTap;
  final ValueChanged<Offset?> onCaptionDrag;
  final void Function(int id, Offset position) onCaptionDrop;
  final ValueChanged<int>? onRemove;

  @override
  CaptionStageState createState() => CaptionStageState();
}

class CaptionStageState extends State<CaptionStage> {
  CaptionCamera get _camera => widget.camera.value;
  final _pointers = <int, Offset>{};
  ImageCaption? _target;
  late Offset _start;
  var _dragging = false;

  Size get _imageSize => captionImageSize(widget.image);

  bool get _cropping => widget.tool == RemixTool.crop;
  RemixFrame get _view => _cropping
      ? RemixFrame(Offset.zero & _imageSize, mirror: widget.frame.mirror)
      : widget.frame;
  Rect _project(Size viewport) => _view.project(viewport, _camera);
  InkStroke? _ink;
  late Rect _initialCrop;
  var _multi = false;

  void _resize(Offset point, Rect projection) {
    final view = _view;
    final start = view.source(_start, projection);
    final delta = view.source(point, projection) - start;
    final rect = _initialCrop;
    final threshold = 22 * view.crop.width / projection.width;
    if (!rect.inflate(threshold).contains(start)) return;

    double edge(double a, double b, double value) {
      final nearA = (value - a).abs();
      final nearB = (value - b).abs();
      if (nearA > threshold && nearB > threshold) return 0;
      return nearA < nearB ? -1 : 1;
    }

    final x = edge(rect.left, rect.right, start.dx);
    final y = edge(rect.top, rect.bottom, start.dy);
    final dx = delta.dx.roundToDouble();
    final dy = delta.dy.roundToDouble();
    if (x == 0 && y == 0) {
      if (!rect.contains(start)) return;
      widget.onCrop(
        rect.shift(
          Offset(
            dx.clamp(-rect.left, _imageSize.width - rect.right),
            dy.clamp(-rect.top, _imageSize.height - rect.bottom),
          ),
        ),
      );
      return;
    }
    widget.onCrop(
      Rect.fromLTRB(
        x < 0 ? (rect.left + dx).clamp(0, rect.right - 1) : rect.left,
        y < 0 ? (rect.top + dy).clamp(0, rect.bottom - 1) : rect.top,
        x > 0
            ? (rect.right + dx).clamp(rect.left + 1, _imageSize.width)
            : rect.right,
        y > 0
            ? (rect.bottom + dy).clamp(rect.top + 1, _imageSize.height)
            : rect.bottom,
      ),
    );
  }

  void cancelGestures() {
    _pointers.clear();
    _target = null;
    _ink = null;
  }

  @override
  void dispose() {
    cancelGestures();
    super.dispose();
  }

  @override
  void didUpdateWidget(CaptionStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tool != widget.tool || widget.onChange == null) {
      cancelGestures();
    }
  }

  void _down(PointerDownEvent event, Size viewport) {
    if (widget.onChange == null ||
        (_cropping && _pointers.isNotEmpty) ||
        _pointers.length == 2 ||
        event.buttons != kPrimaryButton ||
        viewport.isEmpty) {
      return;
    }
    if (_pointers.isEmpty) {
      _start = event.localPosition;
      _dragging = false;
      _multi = false;
      _initialCrop = widget.frame.crop;
      _target = _cropping ? null : _hit(event.localPosition, viewport);
      if (widget.tool == RemixTool.draw &&
          _project(viewport).contains(_start)) {
        _ink = (
          pen: widget.pen,
          points: [_view.source(_start, _project(viewport))],
        );
      }
    } else {
      _multi = true;
      if (_target != null) widget.onCaptionDrag(null);
      if (widget.tool == RemixTool.draw) {
        _target = null;
        setState(() => _ink = null);
      }
      _dragging = true;
    }
    _pointers[event.pointer] = event.localPosition;
  }

  ImageCaption? _hit(Offset position, Size viewport) {
    if (widget.onEdit == null) return null;
    final rect = _project(viewport);
    final scale = rect.width / _view.crop.width;
    final point = _view.source(position, rect);
    ImageCaption? nearby;
    for (final caption in widget.captions.reversed) {
      if (caption.isEmpty) continue;
      final layout = CaptionLayout(
        caption,
        _imageSize,
        canvasSize: _view.crop.size,
      );
      final local = _view.mirror
          ? Offset(2 * layout.center.dx - point.dx, point.dy)
          : point;
      final hit = layout.hitTest(local, 0);
      // A direct hit wins over another caption's padded touch target.
      if (nearby == null && !hit && layout.hitTest(local, 8 / scale)) {
        nearby = caption;
      }
      layout.dispose();
      if (hit) return caption;
    }
    return nearby;
  }

  void _move(PointerMoveEvent event, Size viewport) {
    final previous = _pointers[event.pointer];
    if (previous == null || viewport.isEmpty) return;
    final position = event.localPosition;
    final slop = _cropping || (_ink != null && _target == null)
        ? 2
        : kTouchSlop;
    if (!_dragging && (position - _start).distance < slop) return;
    _dragging = true;
    _pointers[event.pointer] = position;
    if (_cropping) {
      _resize(position, _project(viewport));
      return;
    }
    if (!_multi && widget.tool == RemixTool.draw) {
      if (_ink case final ink?) {
        setState(
          () => ink.points.add(_view.source(position, _project(viewport))),
        );
      }
      return;
    }
    final other = _pointers.entries
        .where((e) => e.key != event.pointer)
        .firstOrNull
        ?.value;
    var oldFocal = previous;
    var focal = position;
    var ratio = 1.0;
    var turn = 0.0;
    if (other != null) {
      final before = previous - other;
      final after = position - other;
      oldFocal = (previous + other) / 2;
      focal = (position + other) / 2;
      if (before.distance >= 8 && after.distance >= 8) {
        ratio = after.distance / before.distance;
        turn = after.direction - before.direction;
      }
    }

    final rect = _project(viewport);
    final scale = rect.width / _view.crop.width;
    final imageFocal = (oldFocal - rect.topLeft) / scale;
    if (_target case final caption?) {
      final size = caption.size * ratio;
      if (!size.isFinite || size <= 0) return;
      final center = Offset(
        caption.center.dx * _imageSize.width,
        caption.center.dy * _imageSize.height,
      );
      final scene =
          (focal - rect.topLeft) / scale +
          captionRotate(
            (_view.reflect(center) - _view.crop.topLeft - imageFocal) * ratio,
            turn,
          );
      final positionInImage = _normalize(
        _view.reflect(scene + _view.crop.topLeft),
      );
      if (!positionInImage.isFinite) return;
      final changed = caption.copyWith(
        center: positionInImage,
        size: size,
        angle: caption.angle + turn,
      );
      _target = changed;
      widget.onChange?.call(changed);
      if (!_multi) widget.onCaptionDrag(event.position);
    } else {
      final zoom = (_camera.zoom * ratio).clamp(1.0, 8.0);
      final nextScale = scale * zoom / _camera.zoom;
      final viewportCenter = viewport.center(Offset.zero);
      final center = imageFocal - (focal - viewportCenter) / nextScale;
      final next = CaptionCamera(
        zoom: zoom,
        focus: Offset(
          (center.dx / _view.crop.width).clamp(0, 1),
          (center.dy / _view.crop.height).clamp(0, 1),
        ),
      );
      // A deliberate pan can bring the bottom edge above overlapping controls.
      // Keep that offset on dismissal until the user pans back.
      final normal = _view.project(viewport, next);
      final desiredTop = focal.dy - imageFocal.dy * nextScale;
      final overlap = viewport.height - widget.visibleBottom();
      final maxLift = overlap > 0
          ? normal.bottom - viewport.height + overlap
          : _camera.lift;
      widget.onPan(
        CaptionCamera(
          zoom: zoom,
          focus: next.focus,
          lift: (normal.top - desiredTop).clamp(
            0,
            maxLift.clamp(0, normal.bottom),
          ),
        ),
      );
    }
  }

  Offset _normalize(Offset point) => Offset(
    point.dx / _imageSize.width,
    point.dy / _imageSize.height,
  );

  void _end(PointerEvent event) {
    if (_pointers.remove(event.pointer) == null || _pointers.isNotEmpty) return;
    final target = _target;
    _target = null;
    final ink = _ink;
    if (ink != null) setState(() => _ink = null);
    if (target != null && _dragging) {
      if (event is PointerUpEvent &&
          !_multi &&
          !_cropping &&
          widget.tool != RemixTool.draw) {
        widget.onCaptionDrop(target.id, event.position);
      }
      widget.onCaptionDrag(null);
    }
    if (_cropping || event is! PointerUpEvent || _multi) return;
    if (ink != null && (_dragging || target == null)) {
      widget.onStroke(ink);
      return;
    }
    if (_dragging) return;
    if (target != null) {
      widget.onEdit?.call(target);
    } else {
      widget.onImageTap?.call();
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final t = context.t.image_text_editor;
      final onEdit = widget.onEdit;
      final onRemove = widget.onRemove;
      final viewport = constraints.biggest;
      String label(ImageCaption caption, int index) =>
          widget.captions.length == 1
          ? caption.text
          : '${caption.text} (${index + 1})';
      return Semantics(
        image: true,
        label: t.preview,
        customSemanticsActions: onEdit == null
            ? null
            : {
                // Flutter keys custom actions by label. Equal captions must
                // remain independently reachable even at the same position.
                for (final (index, caption) in widget.captions.indexed)
                  if (!caption.isEmpty)
                    CustomSemanticsAction(
                      label: t.edit_caption(text: label(caption, index)),
                    ): () {
                      if (mounted && _pointers.isEmpty) {
                        widget.onEdit?.call(caption);
                      }
                    },
                if (onRemove != null)
                  for (final (index, caption) in widget.captions.indexed)
                    if (!caption.isEmpty)
                      CustomSemanticsAction(
                        label: t.remove_caption(text: label(caption, index)),
                      ): () {
                        if (mounted && _pointers.isEmpty) {
                          widget.onRemove?.call(caption.id);
                        }
                      },
              },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) => _down(event, viewport),
          onPointerMove: (event) => _move(event, viewport),
          onPointerUp: _end,
          onPointerCancel: _end,
          child: ValueListenableBuilder(
            valueListenable: widget.camera,
            builder: (context, camera, _) => CustomPaint(
              painter: CaptionPainter(
                widget.image,
                widget.captions,
                camera: camera,
                transparent: widget.transparent,
                frame: _view,
                cropOverlay: _cropping ? widget.frame.crop : null,
                strokes: [...widget.strokes, ?_ink],
                selectedId: widget.selectedId,
                selection: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ),
      );
    },
  );
}
