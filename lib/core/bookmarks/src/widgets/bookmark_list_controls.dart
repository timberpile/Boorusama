// Package imports:
import 'package:kurumi/material.dart';

// Project imports:
import '../../../posts/listing/src/widgets/timeline_count_popup.dart';
import '../../../posts/listing/src/widgets/post_list_configuration_header.dart';
import '../types/bookmark_view.dart';
import 'bookmark_booru_type_selector.dart';
import 'bookmark_shuffle_button.dart';
import 'bookmark_sort_button.dart';

class BookmarkListControls extends StatelessWidget {
  const BookmarkListControls({
    required this.count,
    this.countLoading = false,
    this.view = const BookmarkView.all(),
    this.gridConfig,
    this.mediaFilter,
    this.unavailableDetails,
    this.seenFilter,
    this.blacklistControls,
    this.hiddenCount = 0,
    super.key,
  });

  final int? count;
  final bool countLoading;
  final BookmarkView view;
  final Widget? gridConfig;
  final Widget? mediaFilter;
  final Widget? unavailableDetails;
  final Widget? seenFilter;
  final Widget? blacklistControls;
  final int hiddenCount;

  @override
  Widget build(BuildContext context) {
    final groups = <Widget>[
      ?seenFilter,
      const Row(
        mainAxisSize: MainAxisSize.min,
        children: [BookmarkSortButton(), BookmarkShuffleButton()],
      ),
      BookmarkBooruSourceUrlSelector(view: view),
      ?mediaFilter,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth,
                      ),
                      child: TimelineCountPopup(
                        count: count,
                        loading: countLoading,
                        sections: [?unavailableDetails],
                      ),
                    ),
                    if (blacklistControls case final controls?)
                      TimelineBlacklistButton(
                        hiddenCount: hiddenCount,
                        postCount: (count ?? 0) + hiddenCount,
                        blacklistControls: controls,
                      ),
                    for (final group in groups) ...[
                      const SizedBox(
                        height: 24,
                        child: VerticalDivider(width: 12, thickness: 1),
                      ),
                      group,
                    ],
                  ],
                ),
              ),
            ),
          ),
          ?gridConfig,
        ],
      ),
    );
  }
}
