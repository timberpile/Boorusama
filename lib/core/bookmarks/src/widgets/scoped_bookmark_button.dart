import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../navigation/destination_activity.dart';
import '../providers/bookmark_group_selectors.dart';
import '../providers/bookmark_button_state_provider.dart';
import '../providers/bookmark_provider.dart';
import 'bookmark_group_picker.dart';

enum BookmarkTargetScope { member, group }

/// The small marker describes the target; the main glyph keeps Bookmark's
/// established meaning and its independent saved/folder state.
class ScopedBookmarkIcon extends StatelessWidget {
  const ScopedBookmarkIcon({
    required this.scope,
    this.saved = false,
    super.key,
  });
  final BookmarkTargetScope scope;
  final bool saved;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 28,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(Symbols.bookmark, fill: saved ? 1 : 0),
        PositionedDirectional(
          end: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              shape: BoxShape.circle,
            ),
            child: Icon(
              scope == BookmarkTargetScope.group
                  ? Symbols.layers
                  : Symbols.image,
              size: 12,
            ),
          ),
        ),
      ],
    ),
  );
}

class ScopedBookmarkButton extends ConsumerWidget {
  const ScopedBookmarkButton({
    required this.request,
    required this.scope,
    required this.label,
    this.requestBuilder,
    this.authorized = true,
    super.key,
  });
  final BookmarkPickerRequest? request;
  final BookmarkPickerRequest Function()? requestBuilder;
  final BookmarkTargetScope scope;
  final String label;
  final bool authorized;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(bookmarkProvider);
    final memberships = selectLocalPickerMemberships(
      library.valueOrNull,
      request,
      ignoredGroups: request is PostBookmarkPickerRequest
          ? ref.watch(ignoredFavoritesBookmarkGroupsProvider)
          : const {},
    );
    Widget button(VoidCallback? show) => IconButton(
      tooltip: label,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      onPressed:
          authorized &&
              request != null &&
              !library.isLoading &&
              NavigationActivity.of(context)
          ? show
          : null,
      icon: ScopedBookmarkBadge(
        label: label,
        count: memberships.length,
        scope: scope,
      ),
    );
    return request == null
        ? button(null)
        : BookmarkGroupPickerAnchor(
            request: request!,
            requestBuilder: requestBuilder,
            builder: (context, show) => button(show),
          );
  }
}

class ScopedBookmarkBadge extends StatelessWidget {
  const ScopedBookmarkBadge({
    required this.label,
    required this.count,
    required this.scope,
    super.key,
  });
  final String label;
  final int count;
  final BookmarkTargetScope scope;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    value: count == 0 ? null : '$count',
    excludeSemantics: true,
    child: Badge(
      isLabelVisible: count > 1,
      label: Text('$count'),
      child: ScopedBookmarkIcon(
        scope: scope,
        saved: count > 0,
      ),
    ),
  );
}
