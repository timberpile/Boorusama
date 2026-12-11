import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:selection_mode/selection_mode.dart';

import '../../../../configs/config/providers.dart';
import '../../../../posts/count/widgets.dart';
import '../../../../posts/filter/src/widgets/media_filter_view.dart';
import '../../../../posts/links/boorusama_search_link.dart';
import '../../../../posts/links/share_search_link_button.dart';
import '../../../../posts/listing/providers.dart';
import '../../../../posts/listing/widgets.dart';
import '../../../../posts/post/types.dart';
import '../../../options/media_search_controls.dart';
import '../../../selected_tags/types.dart';

class SearchResultsToolbar<T extends Post> extends ConsumerWidget {
  const SearchResultsToolbar({
    required this.controller,
    required this.selection,
    required this.requestTags,
    required this.follow,
    required this.shareLink,
    super.key,
  });

  final PostGridController<T> controller;
  final SelectionModeController selection;
  final SearchTagSet requestTags;
  final Widget Function(bool iconOnly) follow;
  final BoorusamaSearchLink? shareLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileName = ref.watchConfig.name;
    final media = MediaFilterScope.maybeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) => PostGridConfigurationHeader<T>(
        controller: controller,
        selectionModeController: selection,
        additionalControls: [
          if (media?.collectionControls ?? false) const MediaTimelineControls(),
        ],
        countPopup: SearchResultCount(
          controller: controller,
          requestTags: requestTags.rawTags,
        ),
        trailing: SearchLinkShareMenu(
          link: shareLink,
          profileName: profileName,
          actionBuilder: (context, onShare) {
            final compact = constraints.maxWidth < 600;
            final settings = context.t.posts.timeline_count.timeline_settings;
            final share = context.t.post.action.share;
            final textScale = MediaQuery.textScalerOf(context);
            final fontSize =
                Theme.of(context).textTheme.labelLarge?.fontSize ?? 14;
            final iconOnly =
                constraints.maxWidth < 360 &&
                textScale.scale(fontSize) >= fontSize * 1.5;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.min(constraints.maxWidth * .4, 240),
                  ),
                  child: follow(iconOnly),
                ),
                if (!compact)
                  IconButton(
                    tooltip: share,
                    icon: const Icon(Icons.share),
                    onPressed: onShare,
                  ),
                PostGridConfigIconButton<T>(
                  postController: controller,
                  selectionModeController: selection,
                  showWhenEmpty: true,
                  menuLabel: compact ? context.t.generic.action.more : settings,
                  viewOptionsLabel: settings,
                  icon: Icon(compact ? Icons.more_vert : Icons.settings),
                  extraItems: [
                    if (compact)
                      KurumiPopupMenuItem(
                        title: Text(share),
                        icon: const Icon(Icons.share, size: 18),
                        onTap: onShare,
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
