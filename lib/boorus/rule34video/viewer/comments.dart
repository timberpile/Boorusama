import 'package:booru_clients/rule34video.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../../core/comments/providers.dart';
import '../../../core/comments/types.dart';
import '../../../core/comments/widgets.dart';
import '../../../core/configs/config/providers.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/content/content_access_provider.dart';
import '../../../core/content/content_media_access.dart';
import '../../../core/content/types.dart';
import '../../../core/configs/manage/providers.dart';
import '../../../core/http/client/coordination.dart';
import '../../../core/posts/post/types.dart';
import '../posts.dart';
import '../rule34video_repository.dart';
import 'providers.dart';

typedef Rule34VideoCommentSource = ({
  ContentAccessKey? access,
  Post post,
  Rule34VideoComments? embedded,
});

Rule34VideoCommentSource? readRule34VideoCommentSource(
  WidgetRef ref,
  Post post,
  BooruConfig config,
) {
  final request = rule34VideoViewerRequest(
    post,
    config,
    viewer: ref.read(rule34VideoViewerScopeProvider),
    access: ref.read(currentContentAccessKeyProvider),
  );
  if (request == null) return null;
  final detail = ref.read(rule34VideoViewerProvider(request)).presentation;
  return (
    access: request.access,
    post: detail == null
        ? post
        : rule34VideoPostFromItem(
            detail.item,
            tags: detail.tags,
            profileId: config.id,
          ),
    embedded: detail == null
        ? null
        : detail.comments ?? const Rule34VideoComments(items: []),
  );
}

class Rule34VideoCommentPage extends ConsumerStatefulWidget {
  const Rule34VideoCommentPage({
    required this.post,
    required this.useAppBar,
    this.source,
    super.key,
  });

  final Post post;
  final bool useAppBar;
  final Rule34VideoCommentSource? source;

  @override
  ConsumerState<Rule34VideoCommentPage> createState() =>
      _Rule34VideoCommentPageState();
}

class _Rule34VideoCommentPageState
    extends ConsumerState<Rule34VideoCommentPage> {
  var _token = CancelToken();
  var _active = true;
  (
    Rule34VideoCommentRepository,
    BooruConfigAuth,
    String,
    Post,
    Rule34VideoCommentSource?,
  )?
  _repositoryKey;
  Rule34VideoCommentRepository? _repository;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = ModalRoute.isCurrentOf(context) ?? true;
    if (!_active) {
      _token.cancel();
    } else if (_token.isCancelled) {
      _token = CancelToken();
    }
  }

  @override
  void dispose() {
    _token.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watchConfig;
    final profile = booruConfigProvider.select((profiles) {
      final live = profiles.where((profile) => profile.id == config.id);
      final match = live.singleOrNull;
      return match != null &&
          match.auth == config.auth &&
          rule34VideoAllowsExplicit(match.search.filter);
    });
    final source = widget.source;
    final access = source?.access;
    final visibility = access == null
        ? null
        : contentPostVisibilityProvider((access: access, post: source!.post));
    bool current() =>
        mounted &&
        _active &&
        ref.read(profile) &&
        (visibility == null || (ref.read(visibility).asData?.value ?? false));

    ref.listen(profile, (_, live) {
      if (!live) _token.cancel();
    });
    if (visibility != null) {
      ref.listen(visibility, (_, allowed) {
        if (allowed.asData?.value != true) _token.cancel();
      });
    }
    final profileLive = ref.watch(profile);
    final visible =
        visibility == null || (ref.watch(visibility).asData?.value ?? false);
    if (!profileLive || !visible) {
      return Scaffold(
        appBar: widget.useAppBar
            ? KurumiAppBar(title: Text(context.t.comment.comments))
            : null,
        body: Center(child: Text(context.t.search.errors.access_denied)),
      );
    }
    final repo = ref.watch(commentRepoProvider(config.auth));
    if (repo is! Rule34VideoCommentRepository) return const SizedBox.shrink();
    if (_active && _token.isCancelled) _token = CancelToken();
    final key = (repo, config.auth, config.id, widget.post, source);
    if (_repositoryKey != key) {
      _repositoryKey = key;
      _repository = repo.forVideo(
        detailPath: switch (widget.post.booruData) {
          Rule34VideoPostData(:final detailPath) => detailPath,
          _ => null,
        },
        embedded: source?.embedded,
        cancellation: () => _token,
        current: current,
        authorizeDetail: access == null
            ? null
            : (detail) {
                final post = rule34VideoPostFromItem(
                  detail.item,
                  tags: detail.tags,
                  profileId: config.id,
                );
                return ref
                        .read(
                          contentPostVisibilityProvider((
                            access: access,
                            post: post,
                          )),
                        )
                        .asData
                        ?.value ??
                    false;
              },
      );
    }
    return CommentPageScaffold(
      key: ObjectKey(_repository),
      repository: _repository,
      postId: widget.post.id,
      useAppBar: widget.useAppBar,
      singlePage: false,
      commentItemBuilder: (context, comment) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CommentHeader(
            authorName:
                comment.creatorName ?? comment.creatorId?.toString() ?? '—',
            authorTitleColor: Kurumi.themeOf(context).colorScheme.primary,
            createdAt: comment.createdAt,
          ),
          if (comment.createdAt == null &&
              comment is _Comment &&
              comment.relativeDate != null)
            Text(
              comment.relativeDate!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          const SizedBox(height: 4),
          SelectableText(comment.body),
        ],
      ),
    );
  }
}

final class Rule34VideoCommentRepository
    extends EmptyCommentRepository<SimpleComment> {
  Rule34VideoCommentRepository(
    this.client, {
    this.detailPath,
    this.embedded,
    this.cancellation,
    this.current,
    this.authorizeDetail,
  });

  final Rule34VideoClient client;
  final String? detailPath;
  final Rule34VideoComments? embedded;
  var _seedConsumed = false;
  final _visited = <Uri>{};
  Uri? _next;
  var _pageRevision = 0;
  final CancelToken Function()? cancellation;
  final bool Function()? current;
  final bool Function(Rule34VideoDetail)? authorizeDetail;

  Rule34VideoCommentRepository forVideo({
    required String? detailPath,
    required Rule34VideoComments? embedded,
    required CancelToken Function() cancellation,
    required bool Function() current,
    bool Function(Rule34VideoDetail)? authorizeDetail,
  }) => Rule34VideoCommentRepository(
    client,
    detailPath: detailPath,
    embedded: embedded,
    cancellation: cancellation,
    current: current,
    authorizeDetail: authorizeDetail,
  );

  @override
  Future<List<SimpleComment>> getComments(int postId, {int? page}) async =>
      page == null || page == 1
      ? (await getCommentPage(
          postId,
          pageKey: const InitialCommentPageKey(),
        )).items
      : const [];

  @override
  Future<CommentPage<SimpleComment>> getCommentPage(
    int postId, {
    required CommentPageKey pageKey,
    CommentSortOrder? sortOrder,
  }) async {
    final token =
        cancellation?.call() ?? ApiRequestContext.current().cancelToken;
    final revision = pageKey is InitialCommentPageKey
        ? ++_pageRevision
        : _pageRevision;
    bool allowed() =>
        revision == _pageRevision &&
        (current?.call() ?? true) &&
        !(token?.isCancelled ?? false);
    if (!allowed()) return const CommentPage(items: []);
    final seed = pageKey is InitialCommentPageKey && !_seedConsumed
        ? embedded
        : null;
    if (pageKey is InitialCommentPageKey) {
      _visited.clear();
      _next = null;
      _seedConsumed = true;
    }
    if (pageKey case CursorCommentPageKey(:final cursor)) {
      final uri = Uri.parse(cursor);
      if (uri != _next || _visited.contains(uri)) {
        return const CommentPage(items: []);
      }
    }
    Rule34VideoComments? page;
    try {
      page = await runWithApiRequestContext<Rule34VideoComments?>(
        ApiRequestContext(
          requestClass: ApiRequestClass.userInitiated,
          cancelToken: token,
          canStart: allowed,
          allowCooldownRetry: false,
        ),
        () async {
          switch (pageKey) {
            case InitialCommentPageKey():
              if (seed != null) return seed;
              final detail = await client.detail(
                postId,
                path: detailPath,
                cancelToken: token,
              );
              if (!allowed() || authorizeDetail?.call(detail) == false) {
                return null;
              }
              return detail.comments;
            case CursorCommentPageKey(:final cursor):
              return client.continueComments(
                postId,
                Uri.parse(cursor),
                cancelToken: token,
              );
            case NumberedCommentPageKey():
              return null;
          }
        },
      );
    } catch (_) {
      if (!allowed()) return const CommentPage(items: []);
      rethrow;
    }
    if (page == null || !allowed()) return const CommentPage(items: []);
    if (pageKey case CursorCommentPageKey(:final cursor)) {
      _visited.add(Uri.parse(cursor));
    }
    final next = page.next;
    _next = next == null || _visited.contains(next) ? null : next;
    return CommentPage(
      items: [for (final comment in page.items) _Comment(comment)],
      nextPageKey: _next == null
          ? null
          : CursorCommentPageKey(_next.toString()),
    );
  }
}

final class _Comment extends SimpleComment {
  _Comment(Rule34VideoComment comment)
    : relativeDate = comment.relativeDate,
      super(
        id: comment.id,
        body: comment.body,
        createdAt: comment.createdAt,
        updatedAt: null,
        creatorName: comment.author,
        creatorId: comment.authorId,
      );

  final String? relativeDate;
}
