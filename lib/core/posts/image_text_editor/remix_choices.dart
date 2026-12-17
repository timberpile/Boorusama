import 'package:kurumi/material.dart';

/// Scroll only the choices, leaving adjacent toolbar controls unobscured.
class RemixChoices extends StatefulWidget {
  const RemixChoices({required this.child, this.swatches = false, super.key});

  final Widget child;
  final bool swatches;

  @override
  State<RemixChoices> createState() => _RemixChoicesState();
}

class _RemixChoicesState extends State<RemixChoices> {
  var _edges = (start: false, end: false);

  bool _update(ScrollMetrics metrics) {
    final edges = (
      start: metrics.extentBefore > 0,
      end: metrics.extentAfter > 0,
    );
    if (edges != _edges) setState(() => _edges = edges);
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (event) => _update(event.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (event) => _update(event.metrics),
          child: Stack(
            children: [
              if (!widget.swatches) scroll,
              if (_edges.start) _fade(start: true),
              if (_edges.end) _fade(start: false),
              // Keep the sampled colors exact, even when scrolling by a pixel.
              if (widget.swatches) scroll,
            ],
          ),
        ),
      );

  Widget get scroll => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: widget.child,
  );

  Widget _fade({required bool start}) {
    final colors = Theme.of(context).colorScheme;
    final surface = widget.swatches
        ? colors.onSurface
        : colors.surfaceContainerHigh;
    return PositionedDirectional(
      start: start ? 0 : null,
      end: start ? null : 0,
      top: 0,
      bottom: 0,
      width: widget.swatches ? 10 : 40,
      child: IgnorePointer(
        key: ValueKey(start ? 'remix-fade-start' : 'remix-fade-end'),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: start
                  ? AlignmentDirectional.centerStart
                  : AlignmentDirectional.centerEnd,
              end: start
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              colors: [
                surface.withValues(alpha: widget.swatches ? .10 : .88),
                surface.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
