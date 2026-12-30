import 'dart:convert';

import 'package:cache_manager/cache_manager.dart';
import 'package:coreutils/coreutils.dart' show tryPathSegments;
import 'package:crypto/crypto.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../boorus/gelbooru/posts/post_data.dart';
import '../../../../../boorus/gelbooru/posts/types.dart'
    show GelbooruImageUrlResolver;
import '../../../../../boorus/gelbooru_v2/posts/types.dart'
    show GelbooruV2PostData;
import '../../../../../boorus/pixiv/posts/post_data.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../cache/persistent/providers.dart';
import '../../../../cache/persistent_cache_store.dart';
import '../../../../configs/config/types.dart';
import '../../../../content/content_access.dart';
import '../../../../local_media/local_media_models.dart';
import '../../types.dart';

final class OriginalMediaTarget extends Equatable {
  OriginalMediaTarget._({
    required this.key,
    required this.urls,
    required this.format,
    required this.sharedCache,
    required this.canVerifyCachedContent,
    required this.checksum,
  }) : _uriDigests = urls.map(mediaUriDigest).toSet();

  static OriginalMediaTarget? fromPost(
    Post post,
    BooruConfigAuth auth, {
    String? profileId,
  }) {
    final format = _normalizeFormat(post.detailFacts.originalFormat);
    if ((post.detailFacts.originalByteSize != null && format != null) ||
        !post.hasOriginalMedia ||
        post.origin.booruType != auth.booruType ||
        post.origin.sourceHost.isEmpty ||
        post.origin.sourceHost != normalizePostSourceHost(auth.url)) {
      return null;
    }

    if (post.booruData case VideoPreviewPostData(isVideoPreview: true)) {
      return null;
    }
    final original = Uri.tryParse(post.originalImageUrl)?.removeFragment();
    if (original == null ||
        !const ['https', 'http'].contains(original.scheme) ||
        original.host.isEmpty ||
        original.userInfo.isNotEmpty ||
        (auth.networkSettings?.activeMediaHostOverrides.any(
              (rule) => rule.from == original.host,
            ) ??
            false)) {
      return null;
    }

    final gelbooru =
        post.origin.booruType == BooruType.gelbooru &&
        const {
          'gelbooru.com',
          'www.gelbooru.com',
        }.contains(post.origin.sourceHost);
    final pixiv = post.booruData;
    final eligible = switch (post.origin.booruType) {
      BooruType.gelbooru =>
        gelbooru &&
            original.scheme == 'https' &&
            original.port == 443 &&
            _gelbooruOriginalHost.hasMatch(original.host) &&
            (original.path.startsWith('/images/') ||
                original.path.startsWith('/videos/')),
      BooruType.pixiv =>
        pixiv is PixivPostData &&
            !pixiv.isRestricted &&
            !pixiv.isUgoira &&
            original.host == 'i.pximg.net' &&
            original.path.startsWith('/img-original/'),
      BooruType.nozomi =>
        (format == 'gif' &&
                original.host == 'g.gold-usergeneratedcontent.net') ||
            (post.isVideo &&
                original.host == 'v.gold-usergeneratedcontent.net'),
      BooruType.gelbooruV1 ||
      BooruType.rule34video ||
      BooruType.localMedia ||
      BooruType.unknown => false,
      // These engines map originalFormat only for source-identified media.
      _ => true,
    };
    if (!eligible) return null;

    final resolved = gelbooru
        ? Uri.parse(
            const GelbooruImageUrlResolver().resolveImageUrl('$original'),
          )
        : original;
    if (auth.networkSettings?.activeMediaHostOverrides.any(
          (rule) => rule.from == resolved.host,
        ) ??
        false) {
      return null;
    }
    final rawChecksum = post.md5.toLowerCase();
    final segments = tryPathSegments(original);
    if (segments == null) return null;
    final originalNameParts = segments.lastOrNull?.split('.');
    final canonicalBasename = originalNameParts?.first == rawChecksum;
    // A native Rule34 API original can name the CDN directly. The site's
    // directory-based URL fallback stays on the installation host.
    final rule34Original =
        post.origin.booruType == BooruType.gelbooruV2 &&
        post.origin.sourceHost == 'rule34.xxx' &&
        post.booruData is GelbooruV2PostData &&
        format != null &&
        !post.isVideo &&
        original.scheme == 'https' &&
        original.port == 443 &&
        original.host == 'api-cdn.rule34.xxx' &&
        original.path.startsWith('/images/') &&
        !original.hasQuery &&
        canonicalBasename &&
        originalNameParts?.length == 2;
    final checksum = (gelbooru || rule34Original) && _md5.hasMatch(rawChecksum)
        ? rawChecksum
        : null;
    final contentAddressed = checksum != null && canonicalBasename;
    final canVerifyCachedContent =
        contentAddressed &&
        (post.booruData == gelbooruPostData || rule34Original);
    if (format == null &&
        (original == Uri.tryParse(post.thumbnailImageUrl)?.removeFragment() ||
            !switch (post.origin.booruType) {
              BooruType.danbooru =>
                post.origin.sourceHost == 'danbooru.donmai.us',
              BooruType.gelbooruV2 => post.origin.sourceHost == 'rule34.xxx',
              // Canonical identity is provisional until the decoded payload
              // matches the source-provided checksum.
              BooruType.gelbooru => canVerifyCachedContent,
              _ => false,
            })) {
      return null;
    }
    // Retain existing persisted size keys, but bind newly recovered format
    // facts to the profile even for a public content-addressed asset.
    final sharedCache = gelbooru && contentAddressed && format != null;
    final profile = auth.anonymousReadScope == null
        ? profileId ?? post.origin.profileIdHint
        : null;
    if (!sharedCache && profile == null && auth.anonymousReadScope == null) {
      return null;
    }
    final identity = jsonEncode([
      post.origin.booruType.id,
      post.origin.sourceHost,
      if (!sharedCache) profile,
      post.id,
      post.sitePostId,
      mediaUriDigest(resolved),
      rawChecksum,
    ]);
    return OriginalMediaTarget._(
      key: sha256.convert(utf8.encode(identity)).toString(),
      urls: {resolved, original},
      format: format,
      sharedCache: sharedCache,
      canVerifyCachedContent: canVerifyCachedContent,
      checksum: checksum,
    );
  }

  static final _gelbooruOriginalHost = RegExp(
    r'^(?:(?:www|img[0-9]+|video|videos)\.)?gelbooru\.com$',
  );
  static final _md5 = RegExp(r'^[0-9a-f]{32}$');

  final String key;
  final Set<Uri> urls;
  final String? format;
  final bool sharedCache;
  final bool canVerifyCachedContent;
  final String? checksum;
  final Set<String> _uriDigests;

  bool acceptsUrl(String url) =>
      urls.contains(Uri.tryParse(url)?.removeFragment());

  bool _matchesTransfer(CompletedMediaTransfer transfer) =>
      _uriDigests.contains(transfer.requestDigest) &&
      _uriDigests.contains(transfer.responseDigest);

  int? sizeFromTransfer(CompletedMediaTransfer? transfer) =>
      transfer != null &&
          format != null &&
          _matchesTransfer(transfer) &&
          _normalizeFormat(originalFormatFromMime(transfer.contentType)) ==
              format
      ? transfer.byteLength
      : null;

  /// Called after the viewer decodes the exact original from a complete
  /// transfer. The MIME and encoded signature must agree.
  DecodedOriginalImageFacts? factsFromDecodedImage(
    Uint8List bytes,
    CompletedMediaTransfer? transfer,
  ) {
    if (format != null ||
        transfer == null ||
        !_matchesTransfer(transfer) ||
        transfer.byteLength != bytes.lengthInBytes) {
      return null;
    }
    final detected = LocalMediaFormat.detect(bytes);
    if (detected == null ||
        detected.isVideo ||
        detected.mime != transfer.contentType) {
      return null;
    }
    return (format: detected.extension, byteLength: bytes.lengthInBytes);
  }

  /// Used only when the viewer already holds the encoded original bytes.
  Future<int?> sizeFromResidentBytes(Uint8List bytes) async {
    final expected = checksum;
    if (expected == null || bytes.isEmpty) return null;
    try {
      final actual = await compute(_md5Of, bytes);
      return expected == actual ? bytes.lengthInBytes : null;
    } on Object {
      return null;
    }
  }

  static String _md5Of(Uint8List bytes) => md5.convert(bytes).toString();

  static String? _normalizeFormat(String? format) => switch (format) {
    'jpeg' => 'jpg',
    final value => value,
  };

  @override
  List<Object?> get props => [key, format];
}

typedef DecodedOriginalImageFacts = ({String format, int byteLength});

typedef DecodedOriginalImageKey = ({String target, ContentAccessKey? access});

// Format evidence comes from this session's decoded original, never from the
// size-only persistent store or from the extension of a legacy URL.
final decodedOriginalImageFactsProvider =
    StateProvider<Map<DecodedOriginalImageKey, DecodedOriginalImageFacts>>(
      (ref) => const {},
    );

final originalMediaSizesProvider =
    NotifierProvider<OriginalMediaSizes, Map<String, int>>(
      OriginalMediaSizes.new,
      dependencies: [persistentCacheStoreProvider],
    );

class OriginalMediaSizes extends Notifier<Map<String, int>> {
  static const storageKey = 'verifiedOriginalMediaSizes';
  static const _maxEntries = 1024;
  static final _keyPattern = RegExp(r'^[a-f0-9]{64}$');
  Future<void> _writes = Future.value();
  PersistentCacheStore? _store;

  @override
  Map<String, int> build() {
    _store = null;
    try {
      final store = ref.watch(persistentCacheStoreProvider);
      _store = store;
      final raw = jsonDecode(store.get(storageKey) ?? '{}') as Map;
      return Map.unmodifiable({
        for (final entry in raw.entries.take(_maxEntries))
          if (entry.key case final String key
              when _keyPattern.hasMatch(key) &&
                  entry.value is int &&
                  (entry.value as int) > 0)
            key: entry.value as int,
      });
    } on Object {
      return const {};
    }
  }

  Future<void> remember(OriginalMediaTarget target, int? byteLength) async {
    if (byteLength == null ||
        byteLength <= 0 ||
        state[target.key] == byteLength) {
      return;
    }
    final next = Map<String, int>.of(state)
      ..remove(target.key)
      ..[target.key] = byteLength;
    if (next.length > _maxEntries) next.remove(next.keys.first);
    state = Map.unmodifiable(next);
    final store = _store;
    if (store == null) return;
    final value = jsonEncode(next);
    _writes = _writes
        .then((_) => store.put(storageKey, value))
        .then<void>((_) {}, onError: (Object _, StackTrace _) {});
    await _writes;
  }

  void rememberDecodedImage(
    OriginalMediaTarget target,
    ContentAccessKey? access,
    DecodedOriginalImageFacts facts,
  ) {
    final key = (target: target.key, access: access);
    final images = ref.read(decodedOriginalImageFactsProvider.notifier);
    if (images.state[key] == facts) return;
    final next =
        Map<DecodedOriginalImageKey, DecodedOriginalImageFacts>.of(
            images.state,
          )
          ..remove(key)
          ..[key] = facts;
    if (next.length > _maxEntries) next.remove(next.keys.first);
    images.state = Map.unmodifiable(next);
  }

  /// Drain writes queued before the application cache clear.
  Future<void> clearPendingSizes() {
    ref.read(decodedOriginalImageFactsProvider.notifier).state = const {};
    state = const {};
    return _writes;
  }
}
