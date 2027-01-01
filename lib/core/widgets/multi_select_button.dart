import 'dart:math' as math;

// Package imports:
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

class MultiSelectButton extends StatelessWidget {
  const MultiSelectButton({
    required this.icon,
    required this.name,
    required this.onPressed,
    this.menuOnly = false,
    this.primary = false,
    this.textOnly = false,
    this.wrapLabel = false,
    this.decorate,
    super.key,
  });

  factory MultiSelectButton.shrink() => const _ShrinkButton();

  final Widget icon;
  final String name;
  final void Function()? onPressed;
  final bool menuOnly;
  final bool primary;
  final bool textOnly;
  final bool wrapLabel;

  /// Keeps action metadata intact when adding an anchored interaction surface.
  final Widget Function(BuildContext, Widget)? decorate;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Kurumi.themeOf(context).colorScheme;
    final iconTheme = IconTheme.of(context);

    final button = Tooltip(
      message: name,
      excludeFromSemantics: true,
      child: Semantics(
        label: name,
        button: true,
        enabled: onPressed != null,
        onTap: onPressed,
        excludeSemantics: true,
        child: InkWell(
          hoverColor: Kurumi.themeOf(context).hoverColor.withValues(alpha: 0.1),
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          onTap: onPressed,
          child: textOnly
              ? _WrappedButtonLabel(
                  name: name,
                  enabled: onPressed != null,
                  textOnly: true,
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(height: 4),
                    Theme(
                      data: ThemeData(
                        iconTheme: iconTheme.copyWith(
                          color: onPressed != null
                              ? colorScheme.onSurface
                              : colorScheme.hintColor,
                        ),
                      ),
                      child: icon,
                    ),
                    if (wrapLabel)
                      _WrappedButtonLabel(
                        name: name,
                        enabled: onPressed != null,
                      )
                    else ...[
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.only(
                          left: 4,
                          right: 4,
                          bottom: 4,
                        ),
                        child: Text(
                          name,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            letterSpacing: 0.5,
                            color: onPressed != null
                                ? null
                                : colorScheme.hintColor,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
    return decorate?.call(context, button) ?? button;
  }
}

/// Keeps the hit target fixed while fitting the caption into the available space.
class _WrappedButtonLabel extends StatelessWidget {
  const _WrappedButtonLabel({
    required this.name,
    required this.enabled,
    this.textOnly = false,
  });

  final bool textOnly;

  final String name;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 10,
      letterSpacing: 0.5,
      color: enabled ? null : Kurumi.themeOf(context).colorScheme.hintColor,
    );
    // A multi-kind action can use the icon space for its target breakdown.
    final lines = textOnly ? 4 : 2;
    final painter = TextPainter(
      text: TextSpan(
        text: name,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: lines,
    );
    painter.layout();
    final lineHeight = painter.preferredLineHeight;
    // A soft break (for example after a slash) can make the longest
    // unbreakable word narrower than the width needed for the available lines.
    var wordWidth = painter.minIntrinsicWidth.ceilToDouble();
    var upper = painter.maxIntrinsicWidth.ceilToDouble();
    painter.layout(maxWidth: wordWidth);
    if (painter.didExceedMaxLines) {
      while (wordWidth < upper) {
        final width = ((wordWidth + upper) / 2).floorToDouble();
        painter.layout(maxWidth: width);
        if (painter.didExceedMaxLines) {
          wordWidth = width + 1;
        } else {
          upper = width;
        }
      }
    }
    painter.dispose();

    return SizedBox(
      height: lineHeight + (textOnly ? 36 : 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: LayoutBuilder(
          builder: (context, constraints) => FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: constraints.hasBoundedWidth
                  ? math.max(constraints.maxWidth, wordWidth)
                  : null,
              child: Text(
                name,
                maxLines: lines,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(height: 1),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShrinkButton extends MultiSelectButton {
  const _ShrinkButton()
    : super(
        icon: const SizedBox.shrink(),
        name: '',
        onPressed: null,
      );

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class MultiSelectPopupButton extends StatelessWidget {
  const MultiSelectPopupButton({
    required this.icon,
    required this.name,
    required this.enabled,
    required this.items,
    this.wrapLabel = false,
    super.key,
  });

  final Widget icon;
  final String name;
  final bool enabled;
  final List<Widget> items;
  final bool wrapLabel;

  @override
  Widget build(BuildContext context) => KurumiPopupMenuButton(
    items: items,
    enabled: enabled,
    semanticLabel: name,
    child: MultiSelectButton(
      icon: icon,
      name: name,
      wrapLabel: wrapLabel,
      onPressed: enabled ? () {} : null,
    ),
  );
}
