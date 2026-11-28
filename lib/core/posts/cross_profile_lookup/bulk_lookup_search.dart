import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart' show Either;

import '../../../boorus/pixiv/works/bookmark_targets.dart';
import '../../bookmarks/src/services/bookmark_library_service.dart';
import '../../blacklists/providers.dart';
import '../../bookmarks/src/types/bookmark.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../content/content_access_provider.dart';
import '../../content/types.dart';
import '../../http/client/coordination.dart';
import '../../local_media/local_media_providers.dart';
import '../../local_media/local_media_reference.dart';
import '../post/providers.dart';
import '../post/types.dart';
import 'iqdb_lookup.dart';
import 'iqdb_remote_image.dart';
import 'iqdb_signature.dart';
import 'lookup_preferences.dart';
import 'providers.dart';
import 'types.dart';

typedef BulkLookupSource = ({
  Post post,
  BooruConfig? config,
  ContentAccessContext? access,
  PostBookmark? saved,
});

sealed class BulkLookupMatch {
  const BulkLookupMatch(this.profile, this.method);

  final BooruConfig profile;
  final PostLookupMatchKind method;
}

final class BulkPostMatch extends BulkLookupMatch {
  const BulkPostMatch(super.profile, super.method, this.post);

  final Post post;
}

final class BulkPixivMatch extends BulkLookupMatch {
  const BulkPixivMatch(BooruConfig profile, this.artwork)
    : super(profile, PostLookupMatchKind.pixivSource);

  final PixivArtworkMatch artwork;
}

typedef BulkLookupOutcome = ({
  List<BulkLookupMatch> matches,
  bool incomplete,
});

LocalMediaReference? bulkLocalReference(Post post) => switch (post.booruData) {
  LocalMediaPostData(:final reference) => reference,
  _ => null,
};

Set<PostLookupMatchKind> bulkLookupMethods(
  BulkLookupSource source,
  BooruConfig target,
) {
  final post = source.post;
  final originatingId =
      source.access?.key.profileId ??
      source.config?.id ??
      post.origin.profileIdHint;
  if (originatingId == target.id ||
      BookmarkIdentity.tryFromPost(post) == null) {
    return const {};
  }
  if (bulkLocalReference(post) != null) {
    return localLookupMethods(
      target,
      stillImage: supportsIqdbImageFormat(post.format),
    );
  }
  final methods = remoteLookupMethods(target, post);
  if (source.access == null) methods.remove(PostLookupMatchKind.similarImage);
  return methods;
}

final bulkLookupSearchProvider = Provider(BulkLookupSearch.new);

class BulkLookupSearch {
  BulkLookupSearch(this._ref);

  final Ref _ref;
  final _queue = CrossProfileLookupQueue();

  bool sourceCurrent(BulkLookupSource source) {
    if (source.config case final config?
        when !_ref.read(booruConfigProvider).contains(config)) {
      return false;
    }
    final access = source.access;
    return access == null ||
        (_ref
                .read(contentAccessContextProvider(access.key))
                ?.hasSameAuthorization(access) ??
            false);
  }

  bool matchCurrent(BulkLookupMatch match) {
    final profile = match.profile;
    final preferences = _ref.read(lookupPreferencesProvider);
    if (!_ref.read(booruConfigProvider).contains(profile) ||
        (match.method == PostLookupMatchKind.similarImage &&
            !preferences.allowIqdb)) {
      return false;
    }
    if (match case BulkPixivMatch(:final artwork)) {
      final access = _ref.read(contentAccessContextProvider(artwork.access));
      if (access == null ||
          access.config != profile ||
          !access.accepts(artwork.entry.reference)) {
        return false;
      }
      if (artwork.entry case PostContentEntry(:final post)) {
        return BookmarkIdentity.tryFromPost(post) != null &&
            _postVisible(post, profile);
      }
      return true;
    }
    return _postVisible((match as BulkPostMatch).post, profile);
  }

  Either<BookmarkGroupWriteMember, Post> memberForMatch(
    BulkLookupMatch match,
  ) => switch (match) {
    BulkPostMatch(:final post) => Either.right(post),
    BulkPixivMatch(:final artwork) => switch (artwork.entry) {
      PostContentEntry(:final post) => Either.right(post),
      GroupContentEntry(:final summary) => Either.left(
        (record: _workDraft(artwork, summary), isDraft: true),
      ),
    },
  };

  Bookmark _workDraft(PixivArtworkMatch artwork, ContentGroupSummary summary) {
    final access = _ref.read(contentAccessContextProvider(artwork.access))!;
    return PixivWorkBookmarkTarget(access: access, summary: summary).draft(
      currentAccess: access,
      at: DateTime.now().toUtc(),
    );
  }

  bool _postVisible(Post post, BooruConfig profile) {
    if (post.origin != postOriginFromConfig(profile)) return false;
    final state = _ref.read(blacklistTagsProvider(profile.filter));
    final tags = state.isLoading ? null : state.asData?.value;
    return tags != null && isExactLookupPostVisible(post, profile, tags);
  }

  Future<BulkLookupOutcome> find(
    BulkLookupSource source,
    List<LookupTarget> targets,
    CancelToken token, {
    required int iqdbThreshold,
    required bool Function(BooruConfig profile) profileCurrent,
    required bool Function() iqdbAllowed,
  }) async {
    bool sourceAllowed() =>
        !token.isCancelled &&
        (source.config == null || profileCurrent(source.config!)) &&
        sourceCurrent(source);
    const incomplete = (matches: <BulkLookupMatch>[], incomplete: true);
    const empty = (matches: <BulkLookupMatch>[], incomplete: false);
    if (!sourceAllowed()) return incomplete;

    final available = [
      for (final target in targets)
        if (target.methods.intersection(
              bulkLookupMethods(source, target.profile),
            )
            case final methods when methods.isNotEmpty)
          (profile: target.profile, methods: methods),
    ];
    if (available.isEmpty) return incomplete;

    final localRef = bulkLocalReference(source.post);
    final library = localRef == null
        ? null
        : await _ref
              .read(localMediaLibraryProvider.future)
              .onError((_, _) => null);
    final item = localRef == null ? null : library?.find(localRef);
    if (!sourceAllowed() || (localRef != null && item == null)) {
      return incomplete;
    }
    bool inputCurrent() =>
        sourceAllowed() &&
        (item == null || library?.find(item.reference)?.id == item.id);

    final sessionProvider = crossProfileLookupSessionProvider(source.post);
    final session = item == null
        ? _ref.listen(sessionProvider, (_, _) {}, fireImmediately: true)
        : null;
    try {
      final checked = await Future.wait([
        for (final target in available)
          for (final method in target.methods)
            if (method != PostLookupMatchKind.similarImage)
              _queue.run(
                () => _pages(
                  target,
                  method,
                  token,
                  () => inputCurrent() && profileCurrent(target.profile),
                  (page, cancel) => item == null
                      ? session!.read().findMethod(
                          target.profile,
                          method,
                          page: page,
                          cancellation: cancel,
                        )
                      : _ref.read(localFileHashLookupProvider)(
                          target.profile,
                          item.md5,
                          page: page,
                          cancellation: cancel,
                        ),
                ),
              ),
      ]);
      if (!inputCurrent()) return incomplete;
      final matches = [for (final result in checked) ...result.matches];
      final partial = checked.any((result) => result.incomplete);
      if (partial || matches.isNotEmpty) {
        return (matches: matches, incomplete: partial);
      }
      final similar = [
        for (final target in available)
          if (target.methods.contains(PostLookupMatchKind.similarImage)) target,
      ];
      if (similar.isEmpty) return empty;
      bool similarCurrent() =>
          inputCurrent() &&
          iqdbAllowed() &&
          similar.every((target) => profileCurrent(target.profile));
      if (!similarCurrent()) return incomplete;

      final signature = await iqdbSignatureQueue.run(() async {
        if (!similarCurrent()) return null;
        if (item != null) {
          final file = await library!.resolve(item.reference);
          return file == null || !similarCurrent()
              ? null
              : iqdbSignatureFromFile(file.path);
        }
        return remoteIqdbSignature(
          _ref.container,
          source.post,
          source.access!,
          () => !similarCurrent(),
          cancelToken: token,
        );
      });
      if (signature == null || !similarCurrent()) return incomplete;
      final search = _ref.read(iqdbSearchProvider);
      final responses = await Future.wait([
        for (final target in similar)
          _queue.run(
            () => _request(
              token,
              similarCurrent,
              () => search(
                target,
                signature,
                IqdbPermission.persistent,
                () => !similarCurrent(),
              ),
            ),
          ),
      ]);
      if (!similarCurrent() || responses.any((result) => result == null)) {
        return incomplete;
      }
      final hits = [for (final response in responses) ...response!];
      final ranked = rankIqdbHits(hits, iqdbThreshold);
      if (ranked.automatic case final accepted?) {
        return (
          matches: [
            BulkPostMatch(
              accepted.profile,
              PostLookupMatchKind.similarImage,
              accepted.post!,
            ),
          ],
          incomplete: false,
        );
      }
      return ranked.visible.isNotEmpty || hits.any((hit) => hit.post == null)
          ? incomplete
          : empty;
    } catch (_) {
      return incomplete;
    } finally {
      session?.close();
    }
  }

  Future<BulkLookupOutcome> _pages(
    LookupTarget target,
    PostLookupMatchKind method,
    CancelToken token,
    bool Function() current,
    Future<PostLookupResult> Function(int page, PostLookupCancellation cancel)
    findPage,
  ) async {
    final matches = <int, BulkLookupMatch>{};
    var incomplete = false;
    final cancellation = PostLookupCancellation(shouldCancel: () => !current());
    // Limit one source/target/method even when an endpoint never ends paging.
    const pageLimit = 20;
    for (var page = 1; page <= pageLimit; page++) {
      final result = await _request(
        token,
        current,
        () => findPage(page, cancellation),
      );
      if (!current()) return (matches: <BulkLookupMatch>[], incomplete: true);
      if (result is PixivArtworkMatch) {
        return (
          matches: <BulkLookupMatch>[BulkPixivMatch(target.profile, result)],
          incomplete: false,
        );
      }
      if (result is! PostLookupPage) {
        incomplete = true;
        break;
      }
      for (final post in result.posts) {
        if (BookmarkIdentity.tryFromPost(post) == null) {
          incomplete = true;
          continue;
        }
        matches[post.id] = BulkPostMatch(target.profile, method, post);
      }
      incomplete |= result.hasFilteredMatches || result.coverageIssue != null;
      if (!result.hasMore) break;
      if (page == pageLimit) incomplete = true;
    }
    return (matches: matches.values.toList(), incomplete: incomplete);
  }

  Future<T?> _request<T>(
    CancelToken token,
    bool Function() current,
    Future<T> Function() action,
  ) async {
    if (!current()) return null;
    try {
      return await runWithApiRequestContext(
        ApiRequestContext(
          requestClass: ApiRequestClass.bulkTransfer,
          cancelToken: token,
          canStart: current,
        ),
        action,
      );
    } catch (_) {
      return null;
    }
  }
}
