import 'package:i18n/i18n.dart';
import 'package:intl/intl.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import 'timeline_count.dart';

/// A count for the current projection, with exact details in an anchored menu.
class TimelineCountPopup extends StatefulWidget {
  const TimelineCountPopup({
    required this.count,
    this.loading = false,
    this.siteEstimate = false,
    this.loadingLabel,
    this.compactLoadingLabel,
    this.label,
    this.compactLabel,
    this.details = const [],
    this.sections = const [],
    super.key,
  });

  final int? count;
  final bool loading;
  final bool siteEstimate;
  final String? loadingLabel;
  final String? compactLoadingLabel;
  final String Function(int)? label;
  final String Function(int)? compactLabel;
  final List<String> details;
  final List<Widget> sections;

  @override
  State<TimelineCountPopup> createState() => _TimelineCountPopupState();
}

class _TimelineCountPopupState extends State<TimelineCountPopup> {
  final _focus = FocusNode(debugLabel: 'Timeline count');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.t.posts.timeline_count;
    final value = widget.count;
    final title = value == null
        ? (widget.loading
              ? widget.loadingLabel ?? strings.loading
              : strings.unknown)
        : widget.label?.call(value) ?? context.t.posts.counter(n: value);
    final locale = Localizations.localeOf(context).toString();
    final estimated = widget.siteEstimate && value != null;
    final semanticLabel = estimated
        ? strings.site_estimate(count: title)
        : title;
    String visibleCount(String text) => estimated ? '≈$text' : text;
    return LayoutBuilder(
      builder: (context, constraints) {
        const padding = EdgeInsets.symmetric(horizontal: 4);
        final available = constraints.maxWidth - padding.horizontal;
        final marker = widget.loading ? '…' : '—';
        final candidates = [
          if (value != null) ...[
            visibleCount(title),
            if (widget.compactLabel?.call(value) case final compact?)
              visibleCount(compact),
            if (estimated)
              visibleCount(NumberFormat.compact(locale: locale).format(value)),
            visibleCount(NumberFormat.decimalPattern(locale).format(value)),
            visibleCount(
              (NumberFormat.decimalPattern(
                locale,
              )..turnOffGrouping()).format(value),
            ),
          ] else if (widget.loadingLabel case final loading?
              when widget.loading) ...[
            loading,
            ?widget.compactLoadingLabel,
          ],
          marker,
        ];
        final visible = candidates.firstWhere(
          (line) => timelineLineWidth(context, line) <= available,
          orElse: () => '',
        );
        final content = Padding(
          padding: padding,
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(visible, maxLines: 1, softWrap: false),
          ),
        );
        if (widget.details.isEmpty && widget.sections.isEmpty) {
          return Semantics(
            label: semanticLabel,
            excludeSemantics: true,
            child: content,
          );
        }
        return KurumiPopupMenuButton(
          semanticLabel: semanticLabel,
          maxWidth: 380,
          items: [
            Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final detail in widget.details) Text(detail),
                  for (final (index, section) in widget.sections.indexed) ...[
                    if (index > 0 || widget.details.isNotEmpty) const Divider(),
                    section,
                  ],
                ],
              ),
            ),
          ],
          buttonBuilder: (context, activate) => Material(
            color: Colors.transparent,
            child: InkWell(
              focusNode: _focus,
              onTap: () {
                _focus.requestFocus();
                activate?.call();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                child: content,
              ),
            ),
          ),
        );
      },
    );
  }
}
