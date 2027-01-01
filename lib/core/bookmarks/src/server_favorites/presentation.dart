import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../../boorus/engine/types.dart';
import '../types/bookmark_group.dart';
import '../types/bookmark_library_state.dart';
import 'target_settings.dart';

String serverFavoriteProblemText(
  BuildContext context,
  ServerFavoriteProblem problem, {
  BooruFavoritesCapability? capability,
}) {
  final t = context.t.bookmark.server_favorites;
  if (problem == ServerFavoriteProblem.unsupported) {
    if (capability?.read.support == FavoritesSupport.unverified) {
      return t.unverified_site;
    }
    if (capability?.sync.support == FavoritesSupport.unverified) {
      return t.sync_unverified;
    }
  }
  return switch (problem) {
    ServerFavoriteProblem.unsupported => t.unsupported,
    ServerFavoriteProblem.signedOut => t.signedOut,
    ServerFavoriteProblem.ambiguousAccount => t.ambiguousAccount,
    ServerFavoriteProblem.noTarget => t.noTarget,
    ServerFavoriteProblem.targetMissing => t.targetMissing,
    ServerFavoriteProblem.targetChanged => t.targetChanged,
    ServerFavoriteProblem.accountChanged => t.accountChanged,
    ServerFavoriteProblem.missingPostIdentity => t.missingPostIdentity,
    ServerFavoriteProblem.paginationStalled => t.paginationStalled,
    ServerFavoriteProblem.remoteFailure => t.remoteFailure,
    ServerFavoriteProblem.localFailure => t.localFailure,
    ServerFavoriteProblem.timedOut => t.timedOut,
  };
}

String serverFavoriteGroupLabel(
  BookmarkLibraryState library,
  BookmarkGroup group,
) {
  return [
    ...library.groupTree.ancestors(group.id).map((ancestor) => ancestor.name),
    group.name,
  ].join(' / ');
}
