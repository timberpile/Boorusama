import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:i18n/i18n.dart';
import 'package:intl/intl.dart';
import 'package:kurumi/material.dart';

double timelineLineHeight(
  BuildContext context,
  String text, [
  TextStyle? style,
]) => _timelineLineSize(context, text, style).height;

double timelineLineWidth(BuildContext context, String text) =>
    _timelineLineSize(context, text, null).width;

Size _timelineLineSize(
  BuildContext context,
  String text,
  TextStyle? style,
) {
  final defaults = DefaultTextStyle.of(context);
  final effectiveStyle = defaults.style.merge(style);
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: MediaQuery.boldTextOf(context)
          ? effectiveStyle.merge(const TextStyle(fontWeight: FontWeight.bold))
          : effectiveStyle,
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    textHeightBehavior: defaults.textHeightBehavior,
    locale: Localizations.maybeLocaleOf(context),
    maxLines: 1,
  )..layout();
  final size = painter.size;
  painter.dispose();
  return size;
}

/// Count content bounded by the space already available in its control row.
class TimelineCount extends StatelessWidget {
  const TimelineCount({
    required this.matches,
    required this.scope,
    required this.maxLineBlockHeight,
    required this.maxLineWidth,
    required this.countLabel,
    this.loaded,
    this.loading = false,
    super.key,
  });

  final int? matches;
  final int? scope;
  final int? loaded;
  final bool loading;
  final double maxLineBlockHeight;
  final double maxLineWidth;
  final String Function(int) countLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = context.t.posts.timeline_count;
    final locale = Localizations.localeOf(context).toString();
    final exact = NumberFormat.decimalPattern(locale);
    final (label, detail) = switch ((loading, matches, scope, loaded)) {
      (true, _, _, _) => ('…', t.loading),
      (false, final int matches, final int scope, _) when matches != scope => (
        countLabel(matches),
        t.matches_in_scope(
          matches: exact.format(matches),
          total: exact.format(scope),
        ),
      ),
      (false, final int count, _, _) => (countLabel(count), countLabel(count)),
      (false, null, final scope, final int loaded) => (
        t.loaded(count: exact.format(loaded)),
        scope == null
            ? t.loaded_unknown(count: exact.format(loaded))
            : t.loaded_in_scope(
                count: exact.format(loaded),
                total: exact.format(scope),
              ),
      ),
      (false, null, final int scope, null) => (
        t.scope(total: exact.format(scope)),
        t.scope_unknown(total: exact.format(scope)),
      ),
      _ => ('—', t.unknown),
    };

    final colors = theme.colorScheme;
    final compactStyle = theme.textTheme.bodySmall!.copyWith(
      color: colors.onSurface,
    );
    final singleStyle = theme.textTheme.titleLarge!;
    final compact = NumberFormat.compact(locale: locale);
    final ungrouped = NumberFormat.decimalPattern(locale)..turnOffGrouping();
    String? fittingLine(
      Iterable<String> labels,
      TextStyle style, {
      double reservedHeight = 0,
    }) {
      for (final label in labels) {
        final size = _timelineLineSize(context, label, style);
        if (size.width <= maxLineWidth &&
            size.height + reservedHeight <= maxLineBlockHeight) {
          return label;
        }
      }
      return null;
    }

    (String, TextStyle)? fittingSingleLine(List<String> labels) {
      for (final style in [singleStyle, compactStyle]) {
        final line = fittingLine(labels, style);
        if (line != null) return (line, style);
      }
      return null;
    }

    String approximate(int count) => '≈${compact.format(count)}';
    List<String> numericLabels(int count) => [
      exact.format(count),
      ungrouped.format(count),
    ];

    // Measure both complete lines under the active scaler. A centered single
    // line and its exact tooltip/semantics remain available when two won't fit.
    final matchingCount = matches;
    final scopeCount = scope;
    final loadedCount = loaded;
    final hasDistinctScope =
        !loading &&
        matchingCount != null &&
        scopeCount != null &&
        matchingCount != scopeCount;
    Widget? content;
    if (hasDistinctScope) {
      final secondary = '/ ${compact.format(scopeCount)}';
      final secondarySize = _timelineLineSize(context, secondary, compactStyle);
      final primary = fittingLine(
        [...numericLabels(matchingCount), approximate(matchingCount)],
        compactStyle,
        reservedHeight: secondarySize.height,
      );
      if (primary != null && secondarySize.width <= maxLineWidth) {
        content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(primary, maxLines: 1, style: compactStyle),
            Text(
              secondary,
              maxLines: 1,
              style: compactStyle.copyWith(
                // AMOLED can map both onSurface roles to the same color.
                color: Color.lerp(colors.onSurface, colors.surface, .22),
              ),
            ),
          ],
        );
      }
    }
    final stacked = content != null;
    var usesApproximateOrHiddenValue = false;
    if (content == null) {
      final exactLine = fittingSingleLine([
        label,
        if (!loading && matchingCount != null) ...numericLabels(matchingCount),
        if (!loading && matchingCount == null)
          if (loadedCount != null)
            t.loaded(count: ungrouped.format(loadedCount))
          else if (scopeCount != null)
            t.scope(total: ungrouped.format(scopeCount)),
      ]);
      final fallback =
          exactLine ??
          (loading
              ? null
              : fittingSingleLine([
                  if (matchingCount != null)
                    approximate(matchingCount)
                  else if (loadedCount != null)
                    t.loaded(count: approximate(loadedCount))
                  else if (scopeCount != null)
                    t.scope(total: approximate(scopeCount)),
                  '—',
                ]));
      if (fallback case (final text, final style)) {
        usesApproximateOrHiddenValue = exactLine == null;
        content = Text(text, maxLines: 1, style: style);
      }
    }
    final tooltip =
        content != null &&
            (usesApproximateOrHiddenValue || hasDistinctScope && !stacked)
        ? _KeyboardCountTooltip(message: detail, child: content)
        : _visualTooltip(detail, content ?? const SizedBox.shrink());
    return Semantics(
      label: detail,
      child: ExcludeSemantics(child: tooltip),
    );
  }
}

Tooltip _visualTooltip(
  String message,
  Widget child, {
  Key? tooltipKey,
  Key? overlayKey,
}) => Tooltip(
  key: tooltipKey,
  richMessage: WidgetSpan(
    child: ExcludeSemantics(
      key: overlayKey,
      // WidgetSpan scales its child using the enclosing tooltip text size.
      child: Text(message, textScaler: TextScaler.noScaling),
    ),
  ),
  excludeFromSemantics: true,
  ignorePointer: true,
  child: child,
);

/// Makes the existing count detail reachable from the keyboard.
class _KeyboardCountTooltip extends StatefulWidget {
  const _KeyboardCountTooltip({required this.message, required this.child});

  final String message;
  final Widget child;

  @override
  State<_KeyboardCountTooltip> createState() => _KeyboardCountTooltipState();
}

class _KeyboardCountTooltipState extends State<_KeyboardCountTooltip> {
  var _tooltipKey = GlobalKey<TooltipState>();
  GlobalKey<TooltipState>? _pendingTooltipKey;
  final _overlayKey = GlobalKey();
  var _shownFromKeyboard = false;
  var _hovering = false;
  var _hoverDismissed = false;

  void _show() {
    if (_pendingTooltipKey != null) return;
    final tooltipKey = _tooltipKey;
    if (_hoverDismissed) {
      _shownFromKeyboard = true;
      _pendingTooltipKey = tooltipKey;
      setState(() => _hoverDismissed = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pendingTooltipKey == tooltipKey) {
          _showTooltip(tooltipKey);
        }
      });
      return;
    }
    _showTooltip(tooltipKey);
  }

  void _showTooltip(GlobalKey<TooltipState> tooltipKey) {
    if (!(tooltipKey.currentState?.ensureTooltipVisible() ?? false)) {
      _pendingTooltipKey = null;
      return;
    }
    _shownFromKeyboard = true;
    // RawTooltip opens before its overlay child mounts in the next frame.
    _pendingTooltipKey = tooltipKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pendingTooltipKey == tooltipKey) {
        _pendingTooltipKey = null;
      }
    });
  }

  bool _dismiss() {
    _shownFromKeyboard = false;
    final pending = _pendingTooltipKey != null;
    _pendingTooltipKey = null;
    if (!pending && _overlayKey.currentContext == null) return false;
    // Flutter only exposes global dismissal. Replacing our tooltip disposes
    // its owned overlay without contacting siblings.
    setState(() {
      _tooltipKey = GlobalKey<TooltipState>();
      // Replacing a hovered tooltip sends it a new mouse-enter event.
      _hoverDismissed = _hovering;
    });
    return true;
  }

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
    onShowFocusHighlight: (focused) {
      if (focused) {
        _show();
      } else if (_shownFromKeyboard) {
        _dismiss();
      }
    },
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
    },
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _show()),
      DismissIntent: _DismissCountTooltipAction(_dismiss),
    },
    child: MouseRegion(
      onEnter: (_) => _hovering = true,
      onExit: (_) {
        _hovering = false;
        if (_hoverDismissed) setState(() => _hoverDismissed = false);
      },
      child: TooltipVisibility(
        visible: !_hoverDismissed,
        child: _visualTooltip(
          widget.message,
          widget.child,
          tooltipKey: _tooltipKey,
          overlayKey: _overlayKey,
        ),
      ),
    ),
  );
}

class _DismissCountTooltipAction extends CallbackAction<DismissIntent> {
  _DismissCountTooltipAction(bool Function() dismiss)
    : super(onInvoke: (_) => dismiss());

  @override
  KeyEventResult toKeyEventResult(DismissIntent intent, Object? result) =>
      result == true
      ? KeyEventResult.handled
      // Leave Escape unhandled for the platform while bypassing WidgetsApp's
      // global RawTooltip dismissal.
      : KeyEventResult.skipRemainingHandlers;
}
