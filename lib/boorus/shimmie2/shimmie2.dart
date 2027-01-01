// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'shimmie2_builder.dart';
import 'shimmie2_repository.dart';

BooruComponents createShimmie2() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    selfHosted: true,
    sites: {
      'rule34.paheal.net': _favorites,
    },
  ),
  parser: DefaultBooruParser(
    config: BooruYamlConfigs.shimmie2,
  ),
  createBuilder: Shimmie2Builder.new,
  createRepository: (ref) => Shimmie2Repository(ref: ref),
);

final _favorites = BooruFavoritesCapability.accountOnly(
  gate: FavoritesAccountGate.shimmieExtension,
  actions: const FavoritesFeature.supported(
    FavoritesActionAdapter.postRepository,
  ),
  syncReason: 'The optional Favorites extension supplies a browsing query without qualified full-account pagination.',
);
