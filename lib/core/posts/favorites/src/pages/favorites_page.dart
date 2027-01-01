// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../boorus/registry.dart';
import '../../../../boorus/engine/providers.dart';
import '../../../../configs/config/providers.dart';
import '../../../filter/src/widgets/media_filter_view.dart';
import 'favorites_unavailable_page.dart';

class FavoritesPage extends ConsumerWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfig;
    final auth = ref.watchConfigAuth;
    final booruBuilder = ref.watch(booruBuilderProvider(auth));
    final builder = booruBuilder?.favoritesPageBuilder;
    final capability = ref.watch(booruFavoritesCapabilityProvider(auth));

    return builder != null && capability.read.adapter != null
        ? MediaFilterView(
            key: MediaFilterViewKey((config.id, auth)),
            collectionControls: true,
            child: Builder(builder: builder),
          )
        : const FavoritesUnavailablePage();
  }
}
