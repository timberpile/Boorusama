// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'nozomi_builder.dart';
import 'nozomi_repository.dart';

BooruComponents createNozomi() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    sites: {
      'nozomi.la': _favorites,
    },
  ),
  parser: DefaultBooruParser(
    config: BooruYamlConfigs.nozomi,
  ),
  createBuilder: NozomiBuilder.new,
  createRepository: (ref) => NozomiRepository(ref: ref),
);

final _favorites = BooruFavoritesCapability.unsupported(
  'The static index client has no account or Favorites mutations.',
);
