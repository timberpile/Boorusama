// Project imports:
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'zerochan_builder.dart';
import 'zerochan_repository.dart';

BooruComponents createZerochan() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    sites: {
      'zerochan.net': _favorites,
      'kpop.asiachan.com': _favorites,
    },
  ),
  parser: DefaultBooruParser(
    config: BooruYamlConfigs.zerochan,
  ),
  createBuilder: ZerochanBuilder.new,
  createRepository: (ref) => ZerochanRepository(ref: ref),
);

final _favorites = BooruFavoritesCapability.unsupported(
  'The listing client has no Favorites account read or mutation adapter.',
);
