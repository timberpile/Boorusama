// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../boorus/rule34video/viewer/comments.dart';
import '../../foundation/display.dart';
import '../boorus/engine/providers.dart';
import '../comments/routes.dart';
import '../configs/config/providers.dart';
import '../configs/config/types.dart';
import '../content/content_media_access.dart';
import '../posts/post/types.dart';
import '../router.dart';
import '../tags/favorites/providers.dart';
import '../widgets/widgets.dart';

void goToHomePage(WidgetRef ref) {
  ref.router.go('/');
}

void goToArtistPage(
  WidgetRef ref,
  String? artistName,
) {
  if (artistName == null) return;

  ref.pushRoute(
    Uri(
      path: '/artists',
      queryParameters: {
        kArtistNameKey: artistName,
      },
    ).toString(),
    extra: ref.readConfig,
  );
}

void goToCharacterPage(WidgetRef ref, String character) {
  if (character.isEmpty) return;

  ref.pushRoute(
    Uri(
      path: '/characters',
      queryParameters: {
        kCharacterNameKey: character,
      },
    ).toString(),
    extra: ref.readConfig,
  );
}

Future<Object?> goToFavoriteTagImportPage(
  BuildContext context,
) {
  return showGeneralDialog(
    context: context,
    routeSettings: const RouteSettings(
      name: RouterPageConstant.favoriteTagsImport,
    ),
    pageBuilder: (context, _, _) => ImportTagsDialog(
      padding: kPreferredLayout.isMobile ? 0 : 8,
      onImport: (tagString, ref) =>
          ref.read(favoriteTagsProvider.notifier).import(tagString),
    ),
  );
}

void goToCommentPage(BuildContext context, WidgetRef ref, Post post) {
  final config = ref.readConfig;
  final builder = ref
      .read(booruBuilderProvider(config.auth))
      ?.commentPageBuilder;

  if (builder == null) return;

  // The new route has its own scope and can outlive the selected video.
  final source = readRule34VideoCommentSource(ref, post, config);
  if (source != null &&
      source.access == null &&
      ref.read(contentAccessRequiredProvider)) {
    return;
  }

  showCommentPage(
    context,
    config: config,
    settings: const RouteSettings(
      name: RouterPageConstant.comment,
    ),
    builder: (context, useAppBar) => source == null
        ? builder(context, useAppBar, post)
        : Rule34VideoCommentPage(
            post: post,
            useAppBar: useAppBar,
            source: source,
          ),
  );
}
