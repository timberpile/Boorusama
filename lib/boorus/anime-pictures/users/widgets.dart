// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../core/configs/config/providers.dart';
import '../../../core/posts/favorites/widgets.dart';
import 'providers.dart';

class AnimePicturesCurrentUserIdScope extends ConsumerWidget {
  const AnimePicturesCurrentUserIdScope({
    required this.child,
    super.key,
  });

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = animePicturesCurrentUserIdProvider(ref.watchConfigAuth);
    return ref
        .watch(account)
        .when(
          skipLoadingOnRefresh: false,
          data: (value) => value != null && value > 0
              ? ProviderScope(
                  overrides: [
                    uidProvider.overrideWithValue(value),
                  ],
                  child: child,
                )
              : const FavoritesUnavailablePage(),
          loading: () => const Scaffold(
            appBar: KurumiAppBar(),
            body: Center(
              child: CircularProgressIndicator(),
            ),
          ),
          error: (_, _) => FavoritesUnavailablePage(
            onRetry: () => ref.invalidate(account),
          ),
        );
  }
}
