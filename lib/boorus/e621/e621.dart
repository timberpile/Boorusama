// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'e621_builder.dart';
import 'e621_repository.dart';

BooruComponents createE621() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    sites: {
      'e621.net': _favorites,
      'e926.net': _favorites,
    },
  ),
  parser: DefaultBooruParser(
    config: BooruYamlConfigs.e621,
  ),
  createBuilder: E621Builder.new,
  createRepository: (ref) => E621Repository(ref: ref),
);

final _favorites = BooruFavoritesCapability.additivePosts(
  adapter: FavoritesSyncAdapter.e621Posts,
  completenessReason: 'The favorites endpoint is authenticated, but page exhaustion has not been qualified for removals.',
);
