// Project imports:
import '../../../post/types.dart';

enum AddFavoriteStatus {
  success,
  failure,
  alreadyExists;

  bool get confirmed => this == success || this == alreadyExists;
}

enum FavoriteActionFailure implements Exception {
  unconfirmed,
  statusUnavailable,
  websiteLoginRequired,
  websiteSessionRejected,
}

abstract class FavoriteRepository<T extends Post> {
  bool get needsWebsiteLogin => false;
  bool canFavorite();
  Future<AddFavoriteStatus> addToFavorites(int postId);
  Future<bool> removeFromFavorites(int postId);
  bool? isPostFavorited(T post) => null;

  /// Toggling an unobserved post must check its membership before any write.
  bool get requiresKnownStatus => false;

  bool get supportsFavoriteLookup => false;

  /// A non-null result resolves every requested ID for this repository's
  /// account. A null result leaves every requested ID unknown.
  Future<List<int>?> filterFavoritedPosts(List<int> postIds) async => null;
}
