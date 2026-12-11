import 'package:kurumi/material.dart';

/// Shared timeline control layout. Pages own their controls and fetching state.
class TimelineToolbar extends StatelessWidget {
  const TimelineToolbar({
    required this.children,
    this.leading,
    this.trailing,
    this.verticalPadding = 2,
    super.key,
  });

  final List<Widget> children;
  final Widget? leading;
  final Widget? trailing;
  final double verticalPadding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: verticalPadding),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(child: _content()),
          if (trailing case final action?) ...[
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: action,
            ),
          ],
        ],
      ),
    ),
  );

  Widget _content() {
    final scroll = SingleChildScrollView(
      key: const ValueKey('timeline-toolbar-content'),
      scrollDirection: Axis.horizontal,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
    final first = leading;
    if (first == null) return scroll;
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: children.isEmpty
                  ? constraints.maxWidth
                  : constraints.maxWidth * .6,
            ),
            child: first,
          ),
          Expanded(child: scroll),
        ],
      ),
    );
  }
}
