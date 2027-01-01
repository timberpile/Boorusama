// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'pixiv_builder.dart';
import 'pixiv_repository.dart';
import 'works/work_presentation.dart';

import 'favorites/selection.dart';

BooruComponents createPixiv() => BooruComponents(
  favorites: const BooruFavoritesRegistration(
    engine: _favorites,
    sites: {
      'pixiv.net': _favorites,
      'www.pixiv.net': _favorites,
    },
  ),
  favoriteSelection: pixivFavoriteSelection,
  parser: DefaultBooruParser(
    config: BooruYamlConfigs.pixiv,
  ),
  createBuilder: PixivBuilder.new,
  createRepository: (ref) => PixivRepository(ref: ref),
  createGroupCapability: createPixivGroupCapability,
);

const _favorites = BooruFavoritesCapability(
  identity: FavoritesIdentity.work,
  read: FavoritesFeature.supported(FavoritesAccountGate.pixivAccount),
  actions: FavoritesFeature.supported(FavoritesActionAdapter.engine),
  sync: FavoritesFeature.supported(FavoritesSyncAdapter.pixivWorks),
  completeness: FavoritesSnapshotCompleteness.unverified,
  completenessReason: 'The public and private cursors are both traversed, but full authenticated account coverage needs qualification.',
);
