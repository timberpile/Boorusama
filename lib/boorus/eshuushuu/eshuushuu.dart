// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'eshuushuu_builder.dart';
import 'eshuushuu_repository.dart';

BooruComponents createEshuushuu() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    sites: {
      'e-shuushuu.net': _favorites,
    },
  ),
  parser: DefaultBooruParser(
    config: BooruYamlConfigs.eshuushuu,
  ),
  createBuilder: EshuushuuBuilder.new,
  createRepository: (ref) => EshuushuuRepository(ref: ref),
);

final _favorites = BooruFavoritesCapability.accountOnly(
  gate: FavoritesAccountGate.eshuushuuAccount,
  actions: const FavoritesFeature.supported(
    FavoritesActionAdapter.postRepository,
  ),
  syncReason: 'The user-Favorites browsing query has no qualified account exhaustion proof.',
);
