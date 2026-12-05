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

typedef MediaFilterResolver = MediaFilterPlan Function(PostMediaFilter filter);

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
    this.resolve,
    this.onApplied,
    this.collectionControls = false,
    this.availableFormats,
    super.key,
  });

  final Widget child;
  final MediaFilterResolver? resolve;
  final ValueChanged<PostMediaFilter>? onApplied;
  final bool collectionControls;
  final Set<OriginalMediaFormat>? availableFormats;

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
      profileRevision: revision,
      resolve: widget.resolve,
      termsAtBuild: widget.resolve?.call(_filter).nativeTerms ?? const [],
      collectionControls: widget.collectionControls,
      availableFormats: widget.availableFormats,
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
            final changed = _filter.isActive;
            setState(() {
              _profileRevision++;
              _filter = const PostMediaFilter();
            });
            if (changed) widget.onApplied?.call(_filter);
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
    required this.profileRevision,
    required this.resolve,
    required this.termsAtBuild,
    required this.collectionControls,
    this.availableFormats,
    required this.change,
    required super.child,
    super.key,
  });

  final PostMediaFilter filter;
  final int profileRevision;
  final MediaFilterResolver? resolve;
  final List<String> termsAtBuild;
  List<String> get nativeTerms => resolve?.call(filter).nativeTerms ?? const [];
  final bool collectionControls;
  final Set<OriginalMediaFormat>? availableFormats;
  final ChangeMediaFilter change;

  PostMediaFilter get localFilter => localPart(filter);

  PostMediaFilter localPart(PostMediaFilter value) =>
      resolve?.call(value).localFilter ?? value;

  static MediaFilterScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MediaFilterScope>();

  @override
  bool updateShouldNotify(MediaFilterScope oldWidget) =>
      filter != oldWidget.filter ||
      profileRevision != oldWidget.profileRevision ||
      !listEquals(termsAtBuild, oldWidget.termsAtBuild) ||
      collectionControls != oldWidget.collectionControls ||
      !setEquals(availableFormats, oldWidget.availableFormats);
}
