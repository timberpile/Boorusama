import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../../configs/config/providers.dart';
import '../providers/bookmark_group_selectors.dart';
import '../providers/bookmark_provider.dart';
import '../types/pool_bookmark_capability.dart';
import 'bookmark_group_picker.dart';
import 'scoped_bookmark_button.dart';

class PoolBookmarkButton extends ConsumerWidget {
  const PoolBookmarkButton({required this.pool, super.key});
  final RemoteBookmarkPool pool;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfig;
    final library = ref.watch(bookmarkProvider).valueOrNull;
    final request = RemotePoolBookmarkPickerRequest(config: config, pool: pool);
    final memberships = selectLocalPickerMemberships(library, request);
    return BookmarkGroupPickerAnchor(
      request: request,
      builder: (context, show) => KurumiTooltip(
        message: context.t.bookmark.groups.selector,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onLongPress: library == null ? null : show,
          child: IconButton(
            onPressed: library == null ? null : show,
            icon: ScopedBookmarkBadge(
              label: context.t.bookmark.groups.selector,
              count: memberships.length,
              scope: BookmarkTargetScope.group,
            ),
          ),
        ),
      ),
    );
  }
}
