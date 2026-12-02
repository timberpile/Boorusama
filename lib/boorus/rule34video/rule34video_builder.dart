import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

import '../../core/boorus/defaults/widgets.dart';
import '../../core/boorus/engine/types.dart';
import '../../core/configs/config/types.dart';
import '../../core/configs/create/widgets.dart';
import '../../core/configs/manage/widgets.dart';
import '../../core/posts/details/widgets.dart';
import '../../core/posts/details_parts/types.dart';
import '../../core/posts/listing/widgets.dart';
import '../../core/posts/post/types.dart';
import 'account/favorites.dart';
import 'account/toolbar.dart';
import 'account/session.dart';
import 'account/sign_in.dart';
import 'posts.dart';
import 'viewer/comments.dart';
import 'viewer/details.dart';
import 'viewer/related.dart';
import 'viewer/widgets.dart';

final class Rule34VideoBuilder extends BaseBooruBuilder {
  @override
  BooruPostPresentation get postPresentation =>
      const _Rule34VideoPresentation();

  @override
  CreateConfigPageBuilder get createConfigPageBuilder =>
      (context, id, {backgroundColor}) => CreateBooruConfigScope(
        id: id,
        config: BooruConfig.defaultConfig(
          booruType: id.booruType,
          url: id.url,
          customDownloadFileNameFormat: null,
        ),
        child: CreateAnonConfigPage(backgroundColor: backgroundColor),
      );

  @override
  UpdateConfigPageBuilder get updateConfigPageBuilder =>
      (context, id, {backgroundColor, initialTab}) => UpdateBooruConfigScope(
        id: id,
        child: Consumer(
          builder: (context, ref, _) => CreateBooruConfigScaffold(
            backgroundColor: backgroundColor,
            initialTab: initialTab,
            authTab: ref.watch(rule34VideoSessionStoreProvider).isAvailable
                ? const Rule34VideoAuthView()
                : null,
          ),
        ),
      );

  @override
  PostDetailsPageBuilder get postDetailsPageBuilder =>
      (context, payload) => MixedPostDetailsPageAdapter(payload: payload);

  @override
  FavoritesPageBuilder get favoritesPageBuilder =>
      (_) => const Rule34VideoFavoritesPage();

  @override
  final postDetailsUIBuilder = _detailsUi;

  @override
  CommentPageBuilder get commentPageBuilder =>
      (context, useAppBar, post) =>
          Rule34VideoCommentPage(post: post, useAppBar: useAppBar);

  @override
  VideoQualitySelectionBuilder get videoQualitySelectionBuilder =>
      (context, post, {onPushPage, onPopPage}) => Rule34VideoQualitySelector(
        post: post,
        onPushPage: onPushPage,
        onPopPage: onPopPage,
      );
}

final _detailsUi = PostDetailsUIBuilder(
  viewerToolbarProfileActions: rule34VideoViewerToolbarActions,
  preview: {
    ...kFallbackPostDetailsUIBuilder.preview,
    DetailsPart.info: (_) => const Rule34VideoInfo(),
    DetailsPart.toolbar: (_) => const Rule34VideoActionToolbar(),
  },
  full: {
    ...kFallbackPostDetailsUIBuilder.full,
    DetailsPart.info: (_) => const Rule34VideoInfo(),
    DetailsPart.fileDetails: (_) => const Rule34VideoFileDetails(),
    DetailsPart.artistPosts: (_) => const Rule34VideoArtistPostsSection(),
    DetailsPart.uploaderPosts: (_) => const Rule34VideoUploaderSection(),
    DetailsPart.stats: (_) => const Rule34VideoStats(),
    DetailsPart.tags: (context) => const Rule34VideoTagsTile(),
    DetailsPart.toolbar: (_) => const Rule34VideoActionToolbar(),
    DetailsPart.relatedPosts: (_) => const Rule34VideoRelatedSection(),
  },
);

final class _Rule34VideoPresentation
    implements BooruPostPresentation, BooruPostGridPresentation {
  const _Rule34VideoPresentation();

  @override
  bool supports(BooruPostData data) => data is Rule34VideoPostData;

  @override
  PostDetailsUIBuilder detailsBuilder(Post post) => _detailsUi;

  @override
  PostDetailsWrapperBuilder get detailsWrapperBuilder =>
      ({required post, required child}) =>
          Rule34VideoRetainedDetails(post: post, child: child);

  @override
  PostGridItemAdditions buildGridItemAdditions(
    BuildContext context, {
    required WidgetRef ref,
    required Post post,
    required BooruConfigAuth config,
  }) => switch (post.booruData) {
    Rule34VideoPostData(:final title) => PostGridItemAdditions(title: title),
    _ => PostGridItemAdditions.empty,
  };
}
