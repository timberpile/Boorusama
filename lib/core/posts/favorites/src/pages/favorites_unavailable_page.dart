import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../../../../boorus/registry.dart';
import '../../../../bookmarks/server_favorites.dart';
import '../../../../bookmarks/src/server_favorites/presentation.dart';
import '../../../../configs/config/providers.dart';
import '../../../../navigation/navigation_profile_picker.dart';
import '../widgets/favorites_page_menu.dart';

/// Keep configuration reachable even when this profile cannot fetch favorites.
class FavoritesUnavailablePage extends ConsumerWidget {
  const FavoritesUnavailablePage({this.onRetry, super.key});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watchConfigAuth;
    final capability = ref.watch(booruFavoritesCapabilityProvider(auth));
    // A supported listing reaches this fallback through its account gate.
    // Whether the site has a sync adapter is independent of signing in.
    final problem = capability.read.adapter == null
        ? ServerFavoriteProblem.unsupported
        : ServerFavoriteProblem.signedOut;
    return Scaffold(
      appBar: KurumiAppBar(
        title: Text(context.t.profile.favorites),
        actions: const [
          NavigationProfilePicker(favorites: true),
          FavoritesPageMenu(),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  onRetry == null
                      ? serverFavoriteProblemText(
                          context,
                          problem,
                          capability: capability,
                        )
                      : context.t.search.errors.failed_to_load_data,
                ),
              ),
              if (onRetry != null)
                OutlinedButton(
                  onPressed: onRetry,
                  child: Text(context.t.generic.action.retry),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
