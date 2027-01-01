// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'szurubooru_builder.dart';
import 'szurubooru_repository.dart';
import 'pools/group_capability.dart';

BooruComponents createSzurubooru() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    selfHosted: true,
  ),
  parser: DefaultBooruParser(
    config: BooruYamlConfigs.szurubooru,
  ),
  createBuilder: SzurubooruBuilder.new,
  createRepository: (ref) => SzurubooruRepository(ref: ref),
  createGroupCapability: createSzurubooruGroupCapability,
);

final _favorites = BooruFavoritesCapability.additivePosts(
  adapter: FavoritesSyncAdapter.szurubooruPosts,
  completenessReason:
      'The special:fav search has no qualified account exhaustion proof.',
);
