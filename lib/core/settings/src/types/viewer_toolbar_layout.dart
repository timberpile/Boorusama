import 'dart:math' as math;

import 'package:equatable/equatable.dart';

/// Unavailable actions stay in the saved layout when the profile changes.
enum ViewerToolbarAction {
  comments,
  download,
  bookmark,
  favorite,
  share,
  vote,
  tags,
  browser,
  original,
  slideshow,
  favoriteGroup,
  tagHistory,
  edit,
}

/// A null profile layout retains the engine's native arrangement.
/// An explicit empty toolbar is valid: all actions then live in More.
final class ViewerToolbarLayout extends Equatable {
  factory ViewerToolbarLayout({
    required Iterable<ViewerToolbarAction> toolbar,
    Iterable<ViewerToolbarAction> more = const [],
  }) {
    final pinned = toolbar.toSet();
    final overflow = more.toSet()..removeAll(pinned);
    return ViewerToolbarLayout._(
      List.unmodifiable(pinned),
      List.unmodifiable(overflow),
    );
  }

  const ViewerToolbarLayout._(this.toolbar, this.more);

  static const maxToolbarActions = 5;
  final List<ViewerToolbarAction> toolbar;
  final List<ViewerToolbarAction> more;

  static ViewerToolbarLayout? tryParse(Object? value) {
    if (value is! Map ||
        value['version'] != 1 ||
        value['toolbar'] is! List ||
        value['more'] is! List) {
      return null;
    }
    Iterable<ViewerToolbarAction> read(List values) sync* {
      for (final value in values) {
        if (value == 'upvote' || value == 'downvote') {
          yield ViewerToolbarAction.vote;
          continue;
        }
        for (final action in ViewerToolbarAction.values) {
          if (value == action.name) {
            yield action;
            break;
          }
        }
      }
    }

    return ViewerToolbarLayout(
      toolbar: read(value['toolbar'] as List),
      more: read(value['more'] as List),
    );
  }

  Map<String, Object> toJson() => {
    'version': 1,
    'toolbar': toolbar.map(_wireId).toList(),
    'more': more.map(_wireId).toList(),
  };

  // Released readers know upvote. Keep that ID for the consolidated slot so
  // they preserve its placement when reading a newly saved profile or backup.
  static String _wireId(ViewerToolbarAction action) =>
      action == ViewerToolbarAction.vote ? 'upvote' : action.name;

  ViewerToolbarLayout availableOnly(Set<ViewerToolbarAction> available) =>
      ViewerToolbarLayout(
        toolbar: toolbar.where(available.contains),
        more: [
          ...more.where(available.contains),
          ...available.difference({...toolbar, ...more}),
        ],
      );

  /// Apply an edit to the visible subsequence while retaining hidden entries.
  ViewerToolbarLayout withAvailableOrder(
    ViewerToolbarLayout edited,
    Set<ViewerToolbarAction> available,
  ) {
    List<ViewerToolbarAction> merge(
      List<ViewerToolbarAction> original,
      List<ViewerToolbarAction> updated,
    ) {
      var next = 0;
      return [
        for (final action in original)
          if (!available.contains(action))
            action
          else if (next < updated.length)
            updated[next++],
        ...updated.skip(next),
      ];
    }

    return ViewerToolbarLayout(
      toolbar: merge(toolbar, edited.toolbar),
      more: merge(more, edited.more),
    );
  }

  /// [index] is an insertion boundary in the destination before removal.
  /// A full toolbar requires an explicit replacement, never silent eviction.
  ViewerToolbarLayout move(
    ViewerToolbarAction action, {
    required bool toToolbar,
    required int index,
  }) {
    if (toToolbar &&
        !toolbar.contains(action) &&
        toolbar.length >= maxToolbarActions) {
      return this;
    }
    final nextToolbar = [...toolbar];
    final nextMore = [...more];
    final target = toToolbar ? nextToolbar : nextMore;
    var destination = index.clamp(0, target.length);
    final oldIndex = target.indexOf(action);
    if (oldIndex >= 0 && oldIndex < destination) destination--;
    nextToolbar.remove(action);
    nextMore.remove(action);
    target.insert(destination, action);
    return ViewerToolbarLayout(toolbar: nextToolbar, more: nextMore);
  }

  /// Swap an explicit toolbar slot with an action from More. The displaced
  /// action takes its place in More, retaining the rest of both arrangements.
  ViewerToolbarLayout replace(
    ViewerToolbarAction target, {
    required ViewerToolbarAction withAction,
  }) {
    final targetIndex = toolbar.indexOf(target);
    final sourceIndex = more.indexOf(withAction);
    if (targetIndex < 0 || sourceIndex < 0) return this;
    final nextToolbar = [...toolbar]..[targetIndex] = withAction;
    final nextMore = [...more]..[sourceIndex] = target;
    return ViewerToolbarLayout(toolbar: nextToolbar, more: nextMore);
  }

  ViewerToolbarProjection project(
    Set<ViewerToolbarAction> available, {
    required int capacity,
  }) {
    final visible = availableOnly(available);
    final eligible = visible.toolbar;
    final count = math.min(
      math.max(0, capacity),
      math.min(eligible.length, maxToolbarActions),
    );
    // A central contiguous run preserves user ordering. For even/odd ties,
    // the left outer action moves first, matching the approved prototype.
    final start = ((eligible.length - count) / 2).ceil();
    final shown = eligible.sublist(start, start + count);
    final displaced = eligible.where((action) => !shown.contains(action));
    return ViewerToolbarProjection(
      toolbar: List.unmodifiable(shown),
      more: List.unmodifiable([
        ...displaced,
        ...visible.more,
      ]),
    );
  }

  @override
  List<Object> get props => [toolbar, more];
}

final class ViewerToolbarProjection {
  const ViewerToolbarProjection({required this.toolbar, required this.more});
  final List<ViewerToolbarAction> toolbar;
  final List<ViewerToolbarAction> more;
}

/// Reserve one 48-dp More target; each ordinary action adds one preceding gap.
/// Very short panes may show only More; never pass negative counts to a row.
int viewerToolbarCapacity(double width, {double buttonWidth = 48}) {
  if (!width.isFinite) return ViewerToolbarLayout.maxToolbarActions;
  final available = math.max(0, width - buttonWidth);
  return (available / (buttonWidth + 8)).floor().clamp(
    0,
    ViewerToolbarLayout.maxToolbarActions,
  );
}
