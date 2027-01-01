// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'philomena_builder.dart';
import 'philomena_repository.dart';

BooruComponents createPhilomena() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    sites: {
      'derpibooru.org': _favorites,
      'ponybooru.org': _favorites,
    },
  ),
  parser: DefaultBooruParser(
    config: BooruYamlConfigs.philomena,
  ),
  createBuilder: PhilomenaBuilder.new,
  createRepository: (ref) => PhilomenaRepository(ref: ref),
);

final _favorites = BooruFavoritesCapability.unsupported(
  'The app reads aggregate faves but has no account Favorites adapter.',
);
