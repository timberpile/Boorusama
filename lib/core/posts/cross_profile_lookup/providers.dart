import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../blacklists/providers.dart';
import '../../boorus/booru/types.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../content/content_access.dart';
import '../../content/content_access_provider.dart';
import '../post/providers.dart';
import '../post/types.dart';
import '../sources/types.dart';
import 'src/data/source_post_lookup.dart';
import 'data.dart';
import 'lookup_preferences.dart';
import 'pixiv_artwork_lookup.dart';
import 'types.dart';
import 'pixiv_original_hashes_provider.dart';
import 'src/data/pixiv_lookup_capabilities.dart';
import 'src/data/pixiv_original_hashes.dart';
import 'src/data/shared_pixiv_lookup_session.dart';

import 'src/data/post_lookup_visibility.dart';

export 'src/data/shared_pixiv_lookup_session.dart';
export 'src/data/post_lookup_visibility.dart';

// These engines' registered post repositories use their JSON APIs. Other
// engines (including separate HTML implementations) are deliberately excluded.
bool supportsExactPostLookup(BooruConfig config) =>
    switch (config.auth.booruType) {
      BooruType.danbooru || BooruType.gelbooru => true,
      BooruType.gelbooruV2 => const {
        'rule34.xxx',
        'safebooru.org',
      }.contains(postOriginFromConfig(config).sourceHost),
      _ => false,
    };

final exactPostLookupProvider = FutureProvider.autoDispose
    .family<ExactPostLookup, BooruConfig>((ref, target) async {
      final repository = ref.watch(originAwarePostRepoProvider(target));
      final blacklist = await ref.watch(
        blacklistTagsProvider(target.filter).future,
      );
      return ExactPostLookup(
        repository: repository,
        targetOrigin: postOriginFromConfig(target),
        apiMode: supportsExactPostLookup(target),
        isVisible: (post) => isExactLookupPostVisible(post, target, blacklist),
      );
    });

final sourcePostLookupProvider = FutureProvider.autoDispose
    .family<SourcePostLookup, BooruConfig>((ref, target) async {
      final repository = ref.watch(originAwarePostRepoProvider(target));
      final blacklist = await ref.watch(
        blacklistTagsProvider(target.filter).future,
      );
      return SourcePostLookup(
        repository: repository,
        targetOrigin: postOriginFromConfig(target),
        isVisible: (post) => isExactLookupPostVisible(post, target, blacklist),
      );
    });

/// One results page owns this session and shares its bounded metadata refresh
/// across all target profiles.
class CrossProfileLookupSession {
  CrossProfileLookupSession({
    required this.source,
    required this.refreshSource,
    required this.lookup,
    this.sourceLookup,
    this.artworkLookup,
  });

  final Post source;
  final Future<Post?> Function() refreshSource;
  final Future<ExactPostLookup> Function(BooruConfig) lookup;
  final Future<SourcePostLookup> Function(BooruConfig)? sourceLookup;
  final PixivArtworkLookup? artworkLookup;
  Future<Post?>? _refresh;
  final _methods = <String, PostLookupMatchKind>{};
  final _matched = <String>{};

  Future<PostLookupResult> findMethod(
    BooruConfig target,
    PostLookupMatchKind method, {
    required int page,
    required PostLookupCancellation cancellation,
  }) async {
    if (cancellation.isCancelled) return const PostLookupCancelled();
    try {
      if (method == PostLookupMatchKind.pixivSource &&
          supportsPixivArtworkTarget(target) &&
          artworkLookup != null) {
        final id = linkedPixivArtworkId(source);
        if (id == null) return const PostLookupInvalidResponse();
        return await artworkLookup!(target, id, cancellation);
      }
      if (method != PostLookupMatchKind.exactFile) {
        return (await sourceLookup!(target)).find(
          source,
          kind: method,
          page: page,
          cancellation: cancellation,
        );
      }
      final resolved = ExactPostLookup.normalizeMd5(source.md5) != null
          ? source
          : await (_refresh ??= Future<Post?>.sync(refreshSource)
                .timeout(const Duration(seconds: 15)));
      if (cancellation.isCancelled) return const PostLookupCancelled();
      if (resolved == null) {
        return const PostLookupUnavailable(
          PostLookupUnavailableReason.missingHash,
        );
      }
      return (await lookup(target)).find(
        resolved,
        page: page,
        cancellation: cancellation,
      );
    } catch (error) {
      return cancellation.isCancelled
          ? const PostLookupCancelled()
          : PostLookupFailed(error);
    }
  }

  Future<PostLookupResult> find(
    BooruConfig target, {
    int page = 1,
    required PostLookupCancellation cancellation,
  }) async {
    if (cancellation.isCancelled) return const PostLookupCancelled();
    if (!supportsExactPostLookup(target)) {
      return const PostLookupUnavailable(
        PostLookupUnavailableReason.unsupported,
      );
    }
    try {
      var resolved = source;
      if (ExactPostLookup.normalizeMd5(source.md5) == null) {
        try {
          resolved =
              await (_refresh ??= Future<Post?>.sync(refreshSource)
                  .timeout(const Duration(seconds: 15))) ??
              source;
        } catch (_) {
          // A refresh failure must not prevent using a source reference already
          // present on the post. With no reference, preserve the actual failure.
          if (lookupSourceUrl(source.source.url) == null) rethrow;
        }
      }
      if (cancellation.isCancelled) return const PostLookupCancelled();
      if (page == 1) {
        _methods.remove(target.id);
        _matched.remove(target.id);
      }
      final sourceReference = lookupSourceUrl(resolved.source.url) != null
          ? resolved
          : source;
      final methods = [
        if (ExactPostLookup.normalizeMd5(resolved.md5) != null)
          PostLookupMatchKind.exactFile,
        if (sourceLookup != null &&
            target.auth.booruType == BooruType.danbooru &&
            pixivArtworkId(sourceReference.source.url) != null)
          PostLookupMatchKind.pixivSource,
        if (sourceLookup != null &&
            supportsSourceUrlLookup(target.auth.booruType) &&
            lookupSourceUrl(sourceReference.source.url) != null)
          PostLookupMatchKind.sourceUrl,
      ];
      if (methods.isEmpty) {
        return const PostLookupUnavailable(
          PostLookupUnavailableReason.missingHash,
        );
      }
      var currentPage = page;
      var index = methods.indexOf(_methods[target.id] ?? methods.first);
      if (index < 0) index = 0;
      PostLookupResult? last;
      for (; index < methods.length; index++) {
        if (cancellation.isCancelled) return const PostLookupCancelled();
        final method = methods[index];
        _methods[target.id] = method;
        final result = method == PostLookupMatchKind.exactFile
            ? await (await lookup(target))
                  .find(resolved, page: currentPage, cancellation: cancellation)
            : await (await sourceLookup!(target)).find(
                sourceReference,
                kind: method,
                page: currentPage,
                cancellation: cancellation,
              );
        if (result is! PostLookupPage) return result;
        last = result;
        if (result.posts.isNotEmpty) _matched.add(target.id);
        if (result.hasMore || _matched.contains(target.id)) return result;
        // Only a completed empty search advances to the next matching method.
        currentPage = 1;
      }
      return last!;
    } catch (error) {
      return cancellation.isCancelled
          ? const PostLookupCancelled()
          : PostLookupFailed(error);
    }
  }
}

final crossProfileLookupSessionProvider = Provider.autoDispose
    .family<CrossProfileLookupSession, Post>((ref, source) {
      return CrossProfileLookupSession(
        source: source,
        artworkLookup: (target, id, cancellation) =>
            ref.read(pixivArtworkLookupProvider)(target, id, cancellation),
        refreshSource: () async {
          final profiles = ref.read(booruConfigProvider);
          // An explicit originating account must not fall back to another
          // account on the same host after removal or configuration changes.
          final candidates = source.origin.profileIdHint == null
              ? profiles
              : profiles.where((p) => p.id == source.origin.profileIdHint);
          final resolution = const PostOriginResolver().resolve(
            source.origin,
            candidates,
          );
          if (resolution is! ResolvedPostOrigin || source.sitePostId == null) {
            return null;
          }
          final config = resolution.config;
          final response = await ref
              .read(originAwarePostRepoProvider(config))
              .getPost(
                PostId.from(source.sitePostId!),
                options: PostFetchOptions.raw,
              )
              .run();
          return response.fold((error) => throw error, (post) {
            if (post == null) return null;
            if (post.origin != postOriginFromConfig(config) ||
                post.sitePostId != source.sitePostId) {
              throw StateError('Source metadata identity mismatch');
            }
            return post;
          });
        },
        sourceLookup: (target) async {
          if (!ref.read(booruConfigProvider).contains(target)) {
            throw StateError('Target profile changed');
          }
          return ref.read(sourcePostLookupProvider(target).future);
        },
        lookup: (target) async {
          if (!ref.read(booruConfigProvider).contains(target)) {
            throw StateError('Target profile changed');
          }
          return ref.read(exactPostLookupProvider(target).future);
        },
      );
    });

/// Bounds fan-out without coupling request scheduling to result presentation.
class CrossProfileLookupQueue {
  CrossProfileLookupQueue({this.concurrency = 3})
    : assert(concurrency > 0, 'Concurrency must be positive');
  final int concurrency;
  var _running = 0;
  final _waiting = <Completer<void>>[];

  Future<T> run<T>(
    Future<T> Function() action,
  ) async {
    if (_running >= concurrency) {
      final ready = Completer<void>();
      _waiting.add(ready);
      await ready.future;
    } else {
      _running++;
    }
    try {
      return await action();
    } finally {
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeAt(0).complete();
      }
    }
  }
}

bool supportsSharedPixivLookup(BooruConfig profile) =>
    supportsSharedPixivOrigin(postOriginFromConfig(profile));

final sharedPixivLookupSessionProvider = Provider.autoDispose
    .family<SharedPixivLookupSession, PixivArtworkReference>((ref, artwork) {
      final resolver = ref.watch(pixivOriginalHashResolverProvider(artwork));
      return _sharedPixivLookupSession(ref, artwork, resolver);
    });

final nativePixivLookupSessionProvider = Provider.autoDispose
    .family<SharedPixivLookupSession, NativePixivLookupRequest>((ref, request) {
      final resolver = ref.watch(
        nativePixivOriginalHashResolverProvider(request),
      );
      return _sharedPixivLookupSession(
        ref,
        request.artwork,
        resolver,
        sourceAccess: request.sourceAccess,
      );
    });

SharedPixivLookupSession _sharedPixivLookupSession(
  Ref ref,
  PixivArtworkReference artwork,
  PixivOriginalHashResolver resolver, {
  ContentAccessKey? sourceAccess,
}) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  void validate(BooruConfig target) {
    if (disposed ||
        (sourceAccess != null &&
            ref.read(contentAccessContextProvider(sourceAccess)) == null) ||
        !ref.read(booruConfigProvider).contains(target)) {
      throw StateError('Lookup profile changed');
    }
  }

  return SharedPixivLookupSession(
    artwork: artwork,
    resolveHashes: resolver.resolve,
    lookup: (target) {
      validate(target);
      return ref.read(sourcePostLookupProvider(target).future);
    },
    exactLookup: (target) {
      validate(target);
      return ref.read(exactPostLookupProvider(target).future);
    },
  );
}

typedef LocalFileHashLookup = Future<PostLookupResult> Function(
  BooruConfig target,
  String md5, {
  required int page,
  required PostLookupCancellation cancellation,
});

/// Local files can only be looked up by their original byte hash.
final localFileHashLookupProvider = Provider<LocalFileHashLookup>((ref) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return (target, md5, {required page, required cancellation}) async {
    bool isCurrent() =>
        !disposed &&
        !cancellation.isCancelled &&
        ref.read(booruConfigProvider).contains(target);

    if (!isCurrent()) return const PostLookupCancelled();
    try {
      final lookup = await ref.read(exactPostLookupProvider(target).future);
      if (!isCurrent()) return const PostLookupCancelled();
      final result = await lookup.findHash(
        md5,
        page: page,
        cancellation: cancellation,
      );
      return isCurrent() ? result : const PostLookupCancelled();
    } catch (error) {
      return isCurrent()
          ? PostLookupFailed(error)
          : const PostLookupCancelled();
    }
  };
});
