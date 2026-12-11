import 'dart:math' as math;

import 'package:i18n/i18n.dart';
import 'package:anchor_ui/anchor_ui.dart';
import 'package:kurumi/material.dart';

import '../../../posts/details/src/types/post_presentation_fallback_reason.dart';

class BookmarkUnavailableDetails extends StatelessWidget {
  const BookmarkUnavailableDetails({
    required this.counts,
    this.reasons = const {},
    this.onRetry,
    super.key,
  });

  final Map<String, int> counts;
  final Map<PostPresentationFallbackReason, int> reasons;
  final VoidCallback? onRetry;

  int get total => counts.values.fold(
    0,
    (total, count) => total + math.max(0, count),
  );

  List<(String, int)> _countGroups(BuildContext context) {
    final counts = reasons;
    final accountCount = _positive(
      counts[PostPresentationFallbackReason.missingProfile],
    );
    final ambiguousCount = _positive(
      counts[PostPresentationFallbackReason.ambiguousProfile],
    );
    final readerCount =
        _positive(
          counts[PostPresentationFallbackReason.unavailableEngine],
        ) +
        _positive(counts[PostPresentationFallbackReason.malformedData]) +
        _positive(counts[PostPresentationFallbackReason.unsupportedVersion]) +
        _positive(
          counts[PostPresentationFallbackReason.incompatiblePresentation],
        ) +
        _positive(counts[PostPresentationFallbackReason.removedUpstreamPost]);
    final temporaryCount = _positive(
      counts[PostPresentationFallbackReason.refreshFailed],
    );

    return [
      if (accountCount > 0)
        (context.t.bookmark.unavailable_account, accountCount),
      if (ambiguousCount > 0)
        (context.t.bookmark.unavailable_ambiguous, ambiguousCount),
      if (readerCount > 0) (context.t.bookmark.unavailable_reader, readerCount),
      if (temporaryCount > 0)
        (context.t.bookmark.unavailable_temporary, temporaryCount),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final groups = counts.entries.where((entry) => entry.value > 0).toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final reasonGroups = _countGroups(context);
    final titleStyle = Theme.of(context).textTheme.titleMedium;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                context.t.bookmark.unavailable_title,
                style: titleStyle,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '$total',
              key: const ValueKey('bookmark-unavailable-total'),
              style: titleStyle,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (reasons.isEmpty) Text(context.t.bookmark.unavailable_account),
        for (final (label, count) in reasonGroups)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: reasonGroups.length == 1
                ? Text(label)
                : Row(
                    children: [
                      Expanded(child: Text(label)),
                      const SizedBox(width: 12),
                      Text('$count'),
                    ],
                  ),
          ),
        const SizedBox(height: 8),
        for (final MapEntry(key: site, value: count) in groups)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    site.isEmpty
                        ? context.t.bookmark.unavailable_unknown_site
                        : site,
                  ),
                ),
                const SizedBox(width: 12),
                Text('$count'),
              ],
            ),
          ),
        if ((reasons[PostPresentationFallbackReason.refreshFailed] ?? 0) > 0 &&
            onRetry != null)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () {
                AnchorData.maybeOf(context)?.controller.hide();
                onRetry?.call();
              },
              child: Text(context.t.generic.action.retry),
            ),
          ),
      ],
    );
  }
}

int _positive(int? value) => math.max(0, value ?? 0);
