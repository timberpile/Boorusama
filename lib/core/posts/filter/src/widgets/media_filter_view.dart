import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

import '../../../../navigation/destination_id.dart';
import '../../../../navigation/destination_profile_scope.dart';
import '../../../../navigation/navigation_controller.dart';
import '../types/post_media_filter.dart';

typedef ChangeMediaFilter = void Function(
  PostMediaFilter Function(PostMediaFilter) change,
);

typedef MediaFilterTerms = List<String> Function(PostMediaFilter filter);

/// Keep profile and account identity out of widget diagnostics.
class MediaFilterViewKey extends ValueKey<Object> {
  const MediaFilterViewKey(super.value);

  @override
  String toString() => '[MediaFilterView]';
}

/// Owns the applied conditions for a single listing view.
class MediaFilterView extends StatefulWidget {
  const MediaFilterView({
    required this.child,
    this.nativeTerms,
    this.onApplied,
    this.collectionControls = false,
    super.key,
  });

  final Widget child;
  final MediaFilterTerms? nativeTerms;
  final ValueChanged<PostMediaFilter>? onApplied;
  final bool collectionControls;

  @override
  State<MediaFilterView> createState() => _MediaFilterViewState();
}

class _MediaFilterViewState extends State<MediaFilterView> {
  var _filter = const PostMediaFilter();
  var _profileRevision = 0;

  void _apply(PostMediaFilter selection) {
    if (selection == _filter) return;
    setState(() => _filter = selection);
    widget.onApplied?.call(selection);
  }

  @override
  Widget build(BuildContext context) {
    final revision = _profileRevision;
    final listing = MediaFilterScope(
      filter: _filter,
      resolveTerms: widget.nativeTerms,
      termsAtBuild: widget.nativeTerms?.call(_filter) ?? const [],
      collectionControls: widget.collectionControls,
      change: (change) {
        if (mounted && revision == _profileRevision) _apply(change(_filter));
      },
      child: widget.child,
    );
    final kind = DestinationScope.maybeOf(context)?.id.kind;
    if (kind != DestinationKind.browse && kind != DestinationKind.favorites) {
      return listing;
    }
    return Consumer(
      builder: (context, ref, child) {
        ref.listen(
          navigationControllerProvider.select(
            (preferences) => kind == DestinationKind.browse
                ? preferences.lastBrowseProfileId
                : preferences.lastFavoritesProfileId,
          ),
          (_, _) {
            _profileRevision++;
            _apply(const PostMediaFilter());
          },
        );
        return child!;
      },
      child: listing,
    );
  }
}

class MediaFilterScope extends InheritedWidget {
  const MediaFilterScope({
    required this.filter,
    required this.resolveTerms,
    required this.termsAtBuild,
    required this.collectionControls,
    required this.change,
    required super.child,
    super.key,
  });

  final PostMediaFilter filter;
  final MediaFilterTerms? resolveTerms;
  final List<String> termsAtBuild;
  List<String> get nativeTerms => resolveTerms?.call(filter) ?? const [];
  final bool collectionControls;
  final ChangeMediaFilter change;

  PostMediaFilter get localFilter => localPart(filter);

  PostMediaFilter localPart(PostMediaFilter value) =>
      (resolveTerms?.call(value).isEmpty ?? true)
      ? value
      : const PostMediaFilter();

  static MediaFilterScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MediaFilterScope>();

  @override
  bool updateShouldNotify(MediaFilterScope oldWidget) =>
      filter != oldWidget.filter ||
      !listEquals(termsAtBuild, oldWidget.termsAtBuild) ||
      collectionControls != oldWidget.collectionControls;
}
