import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'galleries/capability.dart';
import 'nhentai_builder.dart';
import 'nhentai_repository.dart';

import 'favorites/selection.dart';

BooruComponents createNhentai() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    sites: {
      'nhentai.net': _favorites,
    },
  ),
  favoriteSelection: nhentaiFavoriteSelection,
  parser: DefaultBooruParser(config: BooruYamlConfigs.nhentai),
  createBuilder: NhentaiBuilder.new,
  createRepository: (ref) => NhentaiRepository(ref: ref),
  createGroupCapability: createNhentaiGroupCapability,
);

final _favorites = BooruFavoritesCapability.accountOnly(
  identity: FavoritesIdentity.gallery,
  gate: FavoritesAccountGate.nhentaiAccount,
  actions: const FavoritesFeature.supported(FavoritesActionAdapter.engine),
  syncReason: 'Issue #215 owns the native Gallery sync adapter and authenticated pagination qualification.',
);
