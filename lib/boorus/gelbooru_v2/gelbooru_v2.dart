// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'gelbooru_v2_builder.dart';
import 'gelbooru_v2_repository.dart';

BooruComponents createGelbooruV2() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _unverifiedFavorites,
    sites: {
      'rule34.xxx': _rule34Favorites,
      'realbooru.com': _realbooruFavorites,
      'www.realbooru.com': _realbooruFavorites,
      'hypnohub.net': _unverifiedFavorites,
      'bbooru.com': _unverifiedFavorites,
      'xbooru.com': _unverifiedFavorites,
      'tbib.org': _unverifiedFavorites,
      'safebooru.org': _unverifiedFavorites,
    },
  ),
  parser: CustomBooruParser(
    parseFn: () => GelbooruV2(
      config: BooruYamlConfigs.gelbooruV2,
      globalUserParams: BooruYamlConfigs.gelbooruV2.globalUserParams ?? {},
    ),
  ),
  createBuilder: GelbooruV2Builder.new,
  createRepository: (ref) => GelbooruV2Repository(ref: ref),
);

class GelbooruV2 extends FeatureAwareBooru {
  const GelbooruV2({
    required super.config,
    required super.globalUserParams,
  });
}

final _rule34Favorites = BooruFavoritesCapability.additivePosts(
  adapter: FavoritesSyncAdapter.gelbooruV2Posts,
  completenessReason: 'The website listing parser has no authenticated account exhaustion proof.',
);
final _realbooruFavorites = BooruFavoritesCapability.additivePosts(
  adapter: FavoritesSyncAdapter.realbooruPosts,
  completenessReason: 'Strict pagination validates listing markup but does not prove complete account membership.',
);
final _unverifiedFavorites = BooruFavoritesCapability.unverified(
  'The inherited HTML Favorites endpoint and mutation handlers are unverified on this host.',
);
