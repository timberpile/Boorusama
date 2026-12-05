import 'dart:async';
import 'dart:convert';

import 'package:cache_manager/cache_manager.dart';
import 'package:crypto/crypto.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../boorus/gelbooru/posts/types.dart'
    show GelbooruImageUrlResolver;
import '../../../../../boorus/pixiv/posts/post_data.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../cache/persistent/providers.dart';
import '../../../../cache/persistent_cache_store.dart';
import '../../../../configs/config/types.dart';
import '../../../../images/providers.dart';
import '../../types.dart';

final class OriginalMediaTarget extends Equatable {
  OriginalMediaTarget._({
    required this.key,
    required this.urls,
    required this.format,
    required this.sharedCache,
    required this.checksum,
  }) : _uriDigests = urls.map(mediaUriDigest).toSet();

  static OriginalMediaTarget? fromPost(
    Post post,
    BooruConfigAuth auth, {
    String? profileId,
  }) {
    if (post.detailFacts.originalByteSize != null ||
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

    final format = _normalizeFormat(post.detailFacts.originalFormat);
    if (format == null) return null;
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
    final checksum = gelbooru && _md5.hasMatch(rawChecksum)
        ? rawChecksum
        : null;
    // Gelbooru serves the same public content-addressed asset across accounts.
    final sharedCache =
        checksum != null &&
        original.pathSegments.last.split('.').first == checksum;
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
      checksum: checksum,
    );
  }

  static final _gelbooruOriginalHost = RegExp(
    r'^(?:(?:www|img[0-9]+|video|videos)\.)?gelbooru\.com$',
  );
  static final _md5 = RegExp(r'^[0-9a-f]{32}$');

  final String key;
  final Set<Uri> urls;
  final String format;
  final bool sharedCache;
  final String? checksum;
  final Set<String> _uriDigests;

  bool acceptsUrl(String url) =>
      urls.contains(Uri.tryParse(url)?.removeFragment());

  int? sizeFromTransfer(CompletedMediaTransfer? transfer) =>
      transfer != null &&
          _uriDigests.contains(transfer.requestDigest) &&
          _uriDigests.contains(transfer.responseDigest) &&
          _normalizeFormat(originalFormatFromMime(transfer.contentType)) ==
              format
      ? transfer.byteLength
      : null;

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

  /// Drain writes queued before the application cache clear.
  Future<void> clearPendingSizes() {
    state = const {};
    return _writes;
  }
}

final cachedOriginalMediaSizeProvider = FutureProvider.autoDispose
    .family<int?, OriginalMediaTarget>((ref, target) async {
      final manager = ref.watch(defaultImageCacheManagerProvider);
      if (!target.sharedCache || manager is! ImageTransferCache) return null;
      final transfers = manager as ImageTransferCache;
      final keys = {
        for (final url in target.urls) manager.generateCacheKey('$url'),
      };
      final subscription = transfers.completedTransferKeys.listen((key) {
        if (keys.contains(key)) ref.invalidateSelf();
      });
      ref.onDispose(() => unawaited(subscription.cancel()));
      try {
        for (final key in keys) {
          final transfer = await transfers.getCompletedTransfer(key);
          final size = target.sizeFromTransfer(transfer);
          if (size != null) return size;
        }
      } on Object {
        // Cache metadata is optional when storage is unavailable or cleared.
      }
      return null;
    });
