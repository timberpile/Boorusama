import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../configs/config/types.dart';
import '../../../../content/types.dart';
import '../../../post/types.dart';

/// The actual listing entry and its resolved local actor.
final class NativeFavoriteSelectionSource {
  const NativeFavoriteSelectionSource.post(
    this.config,
    Post this.post, {
    required this.onPreview,
    this.access,
    this.ownFavorites = false,
  }) : group = null,
       isBindingCurrent = null;

  const NativeFavoriteSelectionSource.group(
    this.config,
    ContentGroupSummary this.group, {
    required this.onPreview,
    required this.access,
    this.isBindingCurrent,
    this.ownFavorites = false,
  }) : post = null;

  final void Function() onPreview;
  final BooruConfig config;
  final ContentAccessContext? access;
  final ContentGroupSummary? group;
  final Post? post;
  final bool ownFavorites;
  final bool Function()? isBindingCurrent;
}

enum NativeFavoriteIntent {
  add,
  addPublic,
  addPrivate,
  remove,
  checkVisibility,
}

enum NativeFavoriteUnit { work, gallery, video }

sealed class NativeFavoriteResult {}

/// Counts refer to distinct remote targets. A pre-existing favorite never
/// counts as an addition, even when it already has the requested visibility.
enum NativeFavoriteOutcome implements NativeFavoriteResult {
  added,
  removed,
  nowFavorite,
  nowAbsent,
  alreadyFavorite,
  alreadyAbsent,
  addedPublic,
  addedPrivate,
  alreadyPublic,
  alreadyPrivate,
  alreadyUnknownVisibility,
  verifiedPublic,
  verifiedPrivate,
  verifiedAbsent,
  failed,
}

enum NativeFavoriteVisibility { public, private }

final class NativeFavoriteVisibilityWarning implements NativeFavoriteResult {
  const NativeFavoriteVisibilityWarning(this.requested, this.actual);

  final NativeFavoriteVisibility requested;
  final NativeFavoriteVisibility? actual;
}

/// The engine supplies all account and destination checks for this target.
final class NativeFavoriteSelectionTarget {
  const NativeFavoriteSelectionTarget({
    required this.identity,
    required this.favorited,
    required this.isCurrent,
    required this.actorDependencies,
    required this.apply,
    required this.unit,
    required this.id,
    this.warning,
    this.alreadyFavorite = NativeFavoriteOutcome.alreadyFavorite,
  });

  final Object identity;
  final bool? favorited;
  final NativeFavoriteUnit unit;
  final int id;
  final NativeFavoriteVisibilityWarning? warning;
  final NativeFavoriteOutcome alreadyFavorite;
  bool get canAdd => warning == null && favorited != true;
  bool get choosePrivacy => unit == NativeFavoriteUnit.work;
  final bool Function() isCurrent;
  // The dialog lives on another route and must react even between requests.
  final List<ProviderListenable<Object?>> actorDependencies;
  final Future<NativeFavoriteResult> Function(
    NativeFavoriteIntent intent,
    bool Function() canStart,
    CancelToken cancellation,
  )
  apply;
}

typedef NativeFavoriteSelectionAdapter =
    NativeFavoriteSelectionTarget? Function(
      WidgetRef ref,
      NativeFavoriteSelectionSource source,
    );
