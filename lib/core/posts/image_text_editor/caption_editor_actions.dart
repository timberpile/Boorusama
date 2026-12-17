import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../../foundation/platform.dart';
import '../../configs/config/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../content/content_access_provider.dart';
import '../../content/content_media_access.dart';
import '../../local_media/local_media_models.dart';
import '../../local_media/local_media_providers.dart';
import '../../settings/src/providers/viewer_providers.dart';
import '../../settings/types.dart';
import '../../widgets/adaptive_button_row.dart';
import '../details/providers.dart';
import '../details/types.dart';
import '../post/types.dart';
import '../shares/src/gif_ffmpeg_runner.dart';
import 'caption_editor_page.dart';
import 'caption_source.dart';
import 'gif_remix_page.dart';

ButtonData? localRemixAction(
  BuildContext context,
  WidgetRef ref,
  LocalMediaItem item,
) {
  if (!isAndroid()) return null;
  if (isLocalGifSource(item)) {
    if (ref.watch(gifEncoderBackendProvider) == null) return null;
    return _remix(
      context,
      () => unawaited(_openGif(context, GifRemixPage.local(item))),
    );
  }
  if (item.format.isVideo) return null;
  return _remix(
    context,
    () => unawaited(openCaptionEditor(ref, LocalCaptionSource(item))),
  );
}

ButtonData? remoteRemixAction(
  BuildContext context,
  WidgetRef ref,
  Post post,
  BooruConfigAuth? auth,
  BooruConfigViewer? viewer,
) {
  if (!isAndroid() ||
      auth == null ||
      viewer == null ||
      post.requiresDetailLookup ||
      post.isFlash) {
    return null;
  }
  if (post.isVideo) {
    if (ref.watch(gifEncoderBackendProvider) == null ||
        !isRemoteGifSource(ref, post, auth)) {
      return null;
    }
  } else if (!isRemixImageSource(post) ||
      !ref.watch(localMediaAvailableProvider)) {
    return null;
  }

  final key =
      auth.anonymousReadScope?.key ??
      ref.watch(currentContentAccessKeyProvider);
  final profiles = ref.watch(booruConfigProvider);
  final profile = ref.watchConfig;
  final access = key != null
      ? ref.watch(contentAccessContextProvider(key))
      : ref.watch(contentAccessRequiredProvider)
      ? null
      : switch (const PostOriginResolver().resolve(
          post.origin,
          profiles.where((p) => p.id == profile.id),
          allowProfileHintFallback: false,
        )) {
          ResolvedPostOrigin(:final config) => ref.watch(
            contentProfileAccessProvider(config.id),
          ),
          _ => null,
        };
  final hint = post.origin.profileIdHint;
  if (access == null ||
      access.config?.auth != auth ||
      post.origin.booruType != access.key.engine ||
      post.origin.sourceHost != access.key.siteNamespace ||
      (hint != null && hint != access.key.profileId)) {
    return null;
  }
  if (post.isVideo) {
    return _remix(
      context,
      () => unawaited(_openGif(context, GifRemixPage.remote(post, access))),
    );
  }
  final visible = ref.watch(
    contentPostVisibilityProvider((access: access.key, post: post)),
  );
  if (visible.isLoading || visible.asData?.value != true) return null;
  final details = PostDetails.maybeOf<Post>(context);
  return _remix(context, () {
    if (!context.mounted) return;
    final quality = ref.read(postQualityProvider(auth));
    final resolver = ref.read(mediaUrlResolverProvider(auth));
    final original =
        (details?.controller.usesOriginalImage(post) ?? false) ||
        viewer.imageDetaisQuality == 'original' ||
        (viewer.imageDetaisQuality == null && quality == PostQuality.original);
    final url = original
        ? post.originalImageUrl
        : resolver.resolveMediaUrl(post, viewer);
    unawaited(openCaptionEditor(ref, RemoteCaptionSource(post, access, url)));
  });
}

ButtonData _remix(BuildContext context, VoidCallback action) =>
    SimpleButtonData(
      icon: Icons.auto_fix_high,
      title: context.t.post.action.remix,
      placement: ButtonPlacement.menuOnly,
      onPressed: action,
    );

Future<void> _openGif(BuildContext context, GifRemixPage page) async {
  if (!context.mounted) return;
  await Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => page));
}
