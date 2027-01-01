// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../core/configs/config/types.dart';
import '../../../core/posts/favorites/providers.dart';
import '../../../core/posts/favorites/types.dart';
import '../../../core/posts/favorites/src/types/favorite_interruption.dart';
import '../client_provider.dart';
import '../configs/extra_data.dart';
import '../posts/types.dart';

bool _hasCredentials(BooruConfigAuth config) =>
    (config.login?.trim().isNotEmpty ?? false) &&
    (config.apiKey?.trim().isNotEmpty ?? false);

int? eshuushuuFavoriteUserId(BooruConfigAuth config) {
  if (!_hasCredentials(config)) return null;
  final id = EshuushuuExtraData.fromPassHash(config.passHash).userId;
  return id != null && id > 0 ? id : null;
}

final eshuushuuFavoriteRepoProvider =
    Provider.family<FavoriteRepository<Post>, BooruConfigAuth>(
      (ref, config) {
        final client = ref.watch(eshuushuuClientProvider(config));
        final hasAuth = _hasCredentials(config);

        return FavoriteRepositoryBuilder(
          add: (postId) async {
            try {
              final result = await client.addFavorite(postId);
              return (result?.favorited ?? false)
                  ? AddFavoriteStatus.success
                  : AddFavoriteStatus.alreadyExists;
            } catch (e) {
              if (isFavoriteRequestInterruption(e)) rethrow;
              return AddFavoriteStatus.failure;
            }
          },
          remove: (postId) async {
            try {
              await client.removeFavorite(postId);
              return true;
            } catch (e) {
              if (isFavoriteRequestInterruption(e)) rethrow;
              return false;
            }
          },
          isFavorited: (post) => post.isFavorited,
          canFavorite: () => hasAuth,
        );
      },
    );
