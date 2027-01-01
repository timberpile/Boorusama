// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'hydrus_builder.dart';
import 'hydrus_repository.dart';

BooruComponents createHydrus() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    selfHosted: true,
  ),
  parser: DefaultBooruParser(
    config: BooruYamlConfigs.hydrus,
  ),
  createBuilder: HydrusBuilder.new,
  createRepository: (ref) => HydrusRepository(ref: ref),
);

final _favorites = BooruFavoritesCapability.accountOnly(
  gate: FavoritesAccountGate.hydrusRatingService,
  actions: const FavoritesFeature.supported(
    FavoritesActionAdapter.postRepository,
  ),
  syncReason: 'Favorites use a local rating service and require service-scoped completeness evidence.',
);
