import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:selection_mode/selection_mode.dart';

import 'ordered_selection_controller.dart';

/// The pinned package compares canvas-local row bounds and viewport size with
/// pointer coordinates. Normalize once so headers/insets do not shift its edges.
/// SelectableBuilder locates its geometry ancestor by `is SelectionCanvas`.
/// Own ordered-controller pointer callbacks here: 0.0.6 looks up context after
/// disposal if a pointer outlives the grid (e.g. a second finger switches accounts).
class OrderedSelectionCanvas extends SelectionCanvas {
  const OrderedSelectionCanvas({
    required this.controller,
    required super.child,
    super.key,
  });
  final SelectionModeController controller;
  @override
  State<OrderedSelectionCanvas> createState() => _OrderedSelectionCanvasState();
}

class _OrderedSelectionCanvasState extends State<OrderedSelectionCanvas>
    implements GestureArenaMember {
  final _canvasKey = GlobalKey();
  final _watching = <int, GestureArenaEntry>{};
  int? _resolvingPointer;
  int? _rangePointer;
  var _routingMove = false;

  // SelectableBuilder starts a range from LongPressDraggable.onDragStarted,
  // which has no pointer argument. Observe (never claim) the active arena:
  // Flutter rejects the other members immediately before accepting the drag.
  @override
  void acceptGesture(int pointer) => _watching.remove(pointer);

  @override
  void rejectGesture(int pointer) {
    if (_watching.remove(pointer) == null) return;
    _resolvingPointer = pointer;
    // Other arena winners (scroll, tap) won't synchronously start a range.
    scheduleMicrotask(() => _resolvingPointer = null);
  }

  bool _claimRange() {
    if (!mounted ||
        widget.controller.isDragInProgress ||
        _resolvingPointer == null) {
      return false;
    }
    _rangePointer = _resolvingPointer;
    _resolvingPointer = null;
    return true;
  }

  // Listener runs before PointerRouter. Close the gate after the draggable's
  // route has delivered this move, not on the next frame or another pointer.
  void _afterMove(PointerEvent event) {
    _routingMove = false;
    GestureBinding.instance.pointerRouter.removeRoute(
      event.pointer,
      _afterMove,
    );
  }

  Offset _local(Offset position) {
    final box = _canvasKey.currentContext?.findRenderObject();
    return box is RenderBox ? box.globalToLocal(position) : position;
  }

  void _attach() {
    if (widget.controller case final OrderedSelectionController controller) {
      controller.dragPositionToLocal = _local;
      controller.claimRangePointer = _claimRange;
      controller.ownsDragUpdate = () => _routingMove;
    }
  }

  void _detach(SelectionModeController previous) {
    for (final pointer in _watching.keys.toList()) {
      _watching.remove(pointer)?.resolve(GestureDisposition.rejected);
    }
    _resolvingPointer = null;
    _rangePointer = null;
    if (previous is OrderedSelectionController &&
        previous.claimRangePointer == _claimRange) {
      previous.dragPositionToLocal = null;
      previous.claimRangePointer = null;
      previous.ownsDragUpdate = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(OrderedSelectionCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _detach(oldWidget.controller);
      _attach();
    }
  }

  @override
  void dispose() {
    _detach(widget.controller);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    if (controller is! OrderedSelectionController) {
      return SelectionCanvas(key: _canvasKey, child: widget.child);
    }
    bool dragging(PointerEvent event) =>
        mounted &&
        widget.controller == controller &&
        event.pointer == _rangePointer &&
        controller.isActive &&
        controller.isDragInProgress;
    void finish(PointerEvent event) {
      _watching.remove(event.pointer)?.resolve(GestureDisposition.rejected);
      if (dragging(event)) controller.endRangeSelection();
      if (_rangePointer == event.pointer) _rangePointer = null;
    }

    return Listener(
      key: _canvasKey,
      behavior: widget.hitTestBehavior,
      onPointerDown: (event) {
        if (controller.isActive && controller.options.dragSelection != null) {
          _watching[event.pointer] = GestureBinding.instance.gestureArena.add(
            event.pointer,
            this,
          );
        }
      },
      onPointerMove: (event) {
        if (!dragging(event)) return;
        _routingMove = true;
        GestureBinding.instance.pointerRouter.addRoute(
          event.pointer,
          _afterMove,
        );
        controller.handleDragUpdate(event.position);
      },
      onPointerUp: finish,
      onPointerCancel: finish,
      child: widget.child,
    );
  }
}
