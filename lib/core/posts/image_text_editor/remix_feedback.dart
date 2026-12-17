import 'dart:async';

import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

class RemixGestureHint extends StatelessWidget {
  const RemixGestureHint({super.key});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: IgnorePointer(
      child: Semantics(
        liveRegion: true,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              context.t.image_text_editor.gesture_hint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The operation owns its busy guard. Only its visual feedback is delayed.
class RemixFeedback extends StatefulWidget {
  const RemixFeedback({required this.busy, required this.builder, super.key});

  final bool busy;
  final Widget Function(BuildContext, bool visible) builder;

  @override
  State<RemixFeedback> createState() => _RemixFeedbackState();
}

class _RemixFeedbackState extends State<RemixFeedback> {
  Timer? _timer;
  var _visible = false;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(RemixFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.busy != oldWidget.busy) _update();
  }

  void _update() {
    _timer?.cancel();
    _visible = false;
    if (widget.busy) {
      _timer = Timer(const Duration(milliseconds: 500), () {
        setState(() => _visible = true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _visible);
}
