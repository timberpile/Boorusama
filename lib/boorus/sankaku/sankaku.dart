// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'sankaku_builder.dart';
import 'sankaku_repository.dart';

BooruComponents createSankaku() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    sites: {
      'chan.sankakucomplex.com': _favorites,
      'beta.sankakucomplex.com': _favorites,
      'sankakucomplex.com': _favorites,
      'sankaku.app': _favorites,
      'idol.sankakucomplex.com': _idolFavorites,
      'www.idolcomplex.com': _idolFavorites,
      'idolcomplex.com': _idolFavorites,
    },
  ),
  parser: DefaultBooruParser(
    config: BooruYamlConfigs.sankaku,
  ),
  createBuilder: SankakuBuilder.new,
  createRepository: (ref) => SankakuRepository(ref: ref),
);

final _favorites = BooruFavoritesCapability.accountOnly(
  gate: FavoritesAccountGate.sankakuLogin,
  actions: const FavoritesFeature.supported(FavoritesActionAdapter.engine),
  syncReason:
      'The Favorites browsing query has no qualified full account pagination.',
);
final _idolFavorites = BooruFavoritesCapability.accountOnly(
  gate: FavoritesAccountGate.sankakuLogin,
  actions: const FavoritesFeature.unsupported(
    'The Sankaku action adapter explicitly excludes Idol hosts.',
  ),
  syncReason: 'The Idol listing has no qualified complete account snapshot.',
);
