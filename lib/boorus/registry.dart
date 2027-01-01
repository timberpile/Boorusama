// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../core/boorus/booru/types.dart';
import '../core/boorus/engine/types.dart';
import '../core/configs/config/types.dart';
import 'registry.g.dart';

export 'registry.g.dart';

final booruRegistryProvider = Provider<BooruRegistry>(
  (ref) => createBooruRegistry(),
);

/// Resolves only local metadata. Account/platform checks stay in the adapters.
final booruFavoritesCapabilityProvider =
    Provider.family<BooruFavoritesCapability, BooruConfigAuth>((ref, auth) {
      if (auth.anonymousReadScope != null) {
        return BooruFavoritesCapability.unsupported(
          'Anonymous content access has no Favorites account.',
        );
      }
      return ref
              .watch(booruRegistryProvider)
              .getFavorites(auth.booruType)
              ?.forUrl(auth.url) ??
          BooruFavoritesRegistration.unregistered;
    });

typedef EngineParams = ({BooruDb db, BooruRegistry registry});

final booruInitEngineProvider =
    Provider.family<BooruEngineRegistry, EngineParams>((ref, params) {
      final registry = BooruEngineRegistry();

      for (final booru in params.db.boorus.values) {
        registry.register(
          booru.type,
          params.registry.createEngine(booru, ref),
        );
      }

      return registry;
    });
