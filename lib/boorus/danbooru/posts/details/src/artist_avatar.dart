import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cache_manager/cache_manager.dart';
import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/cache/persistent/providers.dart';
import '../../../../../core/cache/persistent_cache_store.dart';
import '../../../../../core/configs/config/types.dart';
import '../../../../../core/configs/manage/providers.dart';
import '../../../../../core/http/client/coordination.dart';
import '../../../../../core/images/providers.dart';
import '../../../../../core/posts/cross_profile_lookup/lookup_preferences.dart';
import '../../../../../core/posts/cross_profile_lookup/src/types/source_reference.dart';
import '../../../../../core/posts/cross_profile_lookup/types.dart';
import '../../../../pixiv/auth/auth_interceptor.dart';
import '../../../../pixiv/client_provider.dart';
import '../../../../pixiv/public_artist_avatar.dart';

final danbooruArtistAvatarProvider = StreamProvider.autoDispose
    .family<Uint8List?, ({String site, String artist, String? source})>(
      (ref, request) {
        // Browser transports can follow redirects and disregard Referer.
        if (kIsWeb || request.site.isEmpty) return const Stream.empty();
        final resolver = ref.watch(danbooruArtistAvatarsProvider);
        var active = true;
        ref
          ..onCancel(() => active = false)
          ..onResume(() => active = true)
          ..onDispose(() => active = false);

        Stream<Uint8List?> watchAvatar() async* {
          final cached = await resolver.cached(
            request.artist,
            site: request.site,
          );
          if (cached != null) yield cached;
          yield await resolver.resolve(
            request.artist,
            request.source,
            site: request.site,
            isCurrent: () => active,
          );
        }

        return watchAvatar();
      },
      dependencies: [danbooruArtistAvatarsProvider],
    );

int? danbooruAvatarArtworkId(String? source) {
  final artwork = PixivArtworkReference.parseSharedText(
    lookupSourceUrl(source),
  );
  return artwork == null ? null : int.tryParse(artwork.id);
}

final danbooruArtistAvatarsProvider = Provider<DanbooruArtistAvatars>(
  (ref) {
    var disposed = false;
    ref.onDispose(() => disposed = true);
    return DanbooruArtistAvatars(
      associations: ref.watch(persistentCacheStoreProvider),
      images: ref.watch(defaultImageCacheManagerProvider),
      web: ref.watch(pixivPublicArtistAvatarProvider),
      authenticated: (id, hasDemand) => disposed
          ? Future.value()
          : _authenticatedAvatar(ref, id, () => !disposed && hasDemand()),
    );
  },
  dependencies: [
    persistentCacheStoreProvider,
    defaultImageCacheManagerProvider,
    pixivPublicArtistAvatarProvider,
    booruConfigProvider,
    pixivClientProvider,
  ],
);

typedef AuthenticatedArtistAvatar = ({
  Uri url,
  int? userId,
  bool Function() current,
});

Future<AuthenticatedArtistAvatar?> _authenticatedAvatar(
  Ref ref,
  int artworkId,
  bool Function() alive,
) async {
  final profile = ref
      .read(booruConfigProvider)
      .where(supportsPixivArtworkTarget)
      .firstOrNull;
  if (profile == null) return null;

  bool current() =>
      alive() &&
      ref
          .read(booruConfigProvider)
          .any(
            (saved) => saved.id == profile.id && saved.auth == profile.auth,
          );

  final cancel = CancelToken();
  try {
    final client = ref.read(pixivClientProvider(profile.auth));
    final artwork = await withoutPixivLoginPrompt(
      () => runWithApiRequestContext(
        ApiRequestContext(
          requestClass: ApiRequestClass.automatic,
          allowCooldownRetry: false,
          admissionBehavior: ApiAdmissionBehavior.dropIfUnavailable,
          canStart: current,
          canAdmit: current,
          cancelToken: cancel,
        ),
        () => client.getIllustDetail(illustId: artworkId),
      ),
    ).timeout(const Duration(seconds: 8));
    if (!current() ||
        artwork == null ||
        artwork.id != artworkId ||
        artwork.visible == false ||
        (artwork.isMuted ?? false)) {
      return null;
    }
    final user = artwork.user;
    final url = pixivArtistAvatarUri(user?.profileImageUrls?.medium);
    final id = user?.id;
    return url != null
        ? (url: url, userId: id != null && id > 0 ? id : null, current: current)
        : null;
    // The existing DTO uses casts on untrusted Pixiv response fields.
    // ignore: avoid_catching_errors
  } on TypeError {
    return null;
  } finally {
    cancel.cancel();
  }
}

typedef _Association = ({Uri url, int? userId, bool large});
typedef _AvatarLookup = ({
  int? artworkId,
  List<bool Function()> sources,
  Future<Uint8List?> result,
});

const _canonicalDanbooruSite = 'danbooru.donmai.us';

bool _alwaysCurrent() => true;

String _associationKey(String site, String tag) =>
    site == _canonicalDanbooruSite
    ? 'danbooru-pixiv-artist-avatar:$tag'
    : 'danbooru-site-pixiv-artist-avatar:${Uri.encodeComponent(site)}:$tag';

/// A best-effort cache for the first Danbooru artist tag on a Pixiv-sourced
/// post. Only this tag can acquire an association from that artwork.
final class DanbooruArtistAvatars {
  DanbooruArtistAvatars({
    required PersistentCacheStore associations,
    required ImageCacheManager images,
    required PixivPublicArtistAvatar web,
    required Future<AuthenticatedArtistAvatar?> Function(int, bool Function())
    authenticated,
  }) : _associations = associations,
       _images = images,
       _web = web,
       _authenticated = authenticated;

  final PersistentCacheStore _associations;
  final ImageCacheManager _images;
  final PixivPublicArtistAvatar _web;
  final Future<AuthenticatedArtistAvatar?> Function(int, bool Function())
  _authenticated;

  final _inFlight = <String, _AvatarLookup>{};
  final _running = <Future<void>>{};
  final _retryAfter = <(String, int?, int?), DateTime>{};

  Future<Uint8List?> cached(String artist, {required String site}) async {
    final stored = _readAssociation(_associationKey(site, artist.trim()));
    return stored == null ? null : _cachedImage(stored.url);
  }

  Future<Uint8List?> resolve(
    String artist,
    String? source, {
    String site = _canonicalDanbooruSite,
    bool Function() isCurrent = _alwaysCurrent,
  }) async {
    final tag = artist.trim();
    if (tag.isEmpty || site.isEmpty) return null;

    final key = _associationKey(site, tag);
    final artworkId = danbooruAvatarArtworkId(source);
    if (_inFlight[key] case final pending?) {
      // Cache-only and different-artwork callers can share the result, but
      // they do not have a source for an authenticated request for this work.
      if (artworkId != null && pending.artworkId == artworkId) {
        pending.sources.add(isCurrent);
      }
      final bytes = await pending.result;
      if (bytes != null ||
          artworkId == null ||
          pending.artworkId == artworkId ||
          !isCurrent()) {
        return bytes;
      }
      // A newer post may have a usable source even when the first one failed.
      return resolve(tag, source, site: site, isCurrent: isCurrent);
    }

    final stored = _readAssociation(key);
    if (stored == null && artworkId == null) return null;

    final now = clock.now();
    _retryAfter.removeWhere((_, until) => !until.isAfter(now));
    (String, int?, int?) attemptFor(int? creatorId) =>
        (key, creatorId, creatorId == null ? artworkId : null);

    final attempt = attemptFor(stored?.userId);
    final mayDownload = !_retryAfter.containsKey(attempt);
    final sources = [if (artworkId != null) isCurrent];
    bool hasDemand() => sources.any((current) => current());
    final lookup = _resolve(key, stored, artworkId, mayDownload, hasDemand);
    _inFlight[key] = (artworkId: artworkId, sources: sources, result: lookup);
    try {
      final bytes = await lookup;
      final verified = bytes == null ? null : _readAssociation(key);
      if (mayDownload && (bytes == null || verified?.large != true)) {
        if (_retryAfter.length >= 256) {
          _retryAfter.remove(_retryAfter.keys.first);
        }
        // A successful small image may have established the creator during
        // this request. A source-free page now uses the same cooldown.
        final completed = attemptFor(verified?.userId ?? stored?.userId);
        _retryAfter[completed] = clock.now().add(const Duration(minutes: 1));
      }
      return bytes;
    } finally {
      _inFlight.remove(key);
    }
  }

  _Association? _readAssociation(String key) {
    try {
      final value = _associations.get(key);
      if (value == null) return null;
      final json = jsonDecode(value);
      if (json case {'url': final String image, 'userId': final int? id}) {
        final url = pixivArtistAvatarUri(image);
        if (url != null && (id == null || id > 0)) {
          return (url: url, userId: id, large: json['large'] == true);
        }
      }
    } on Exception {
      // Unreadable cache entries are misses.
    }
    return null;
  }

  Future<Uint8List?> _resolve(
    String key,
    _Association? stored,
    int? artworkId,
    bool mayDownload,
    bool Function() hasDemand,
  ) async {
    final cached = stored == null ? null : await _cachedImage(stored.url);
    if ((stored?.large ?? false) && cached != null) return cached;
    // Keep a warm small image usable even if an upgrade is throttled.
    if (!mayDownload || _inFlight.length >= 16) return cached;
    while (_running.length >= 2) {
      await Future.any(_running);
    }
    final slot = Completer<void>();
    _running.add(slot.future);
    try {
      return await _download(key, stored, artworkId, cached, hasDemand);
    } finally {
      _running.remove(slot.future);
      slot.complete();
    }
  }

  Future<Uint8List?> _download(
    String key,
    _Association? stored,
    int? artworkId,
    Uint8List? cachedBytes,
    bool Function() hasDemand,
  ) async {
    var cached = cachedBytes;
    final attempted = <Uri>{};
    Future<Uint8List?> load(Uri url) async {
      if (!attempted.add(url)) return null;
      final cached = await _cachedImage(url);
      if (cached != null) return cached;
      final bytes = await _web.download(url);
      if (bytes == null || !await _decodes(bytes)) return null;
      try {
        await _images.saveFile(_imageKey(url), bytes);
      } on Exception {
        // A cache write error need not hide a valid in-memory avatar.
      }
      return bytes;
    }

    final checkedProfiles = <int>{};
    Future<Uint8List?> loadProfile(
      int userId, {
      bool Function()? current,
    }) async {
      if (!checkedProfiles.add(userId)) return null;
      final images = await _web.imagesOf(userId);
      for (final (url, large) in [
        (images.large, true),
        (images.small, false),
      ]) {
        if (current?.call() == false) return null;
        if (url == null || (!large && cached != null)) continue;
        final bytes = await load(url);
        if (bytes == null) continue;
        if (current?.call() == false) return null;
        await _remember(key, url, userId, large: large);
        return current?.call() == false ? null : bytes;
      }
      return null;
    }

    if (stored != null) {
      // A verified creator ID can upgrade a legacy entry on source-free pages.
      if (stored.userId case final id? when !stored.large) {
        if (await loadProfile(id) case final bytes?) return bytes;
      }
      if (cached ?? await load(stored.url) case final bytes?) {
        if (stored.userId != null || artworkId == null) return bytes;
        // A legacy entry without an ID needs the current artwork to upgrade.
        cached = bytes;
      }
    }
    if (artworkId == null) return cached;

    final publicId = await _web.creatorOf(artworkId);
    final knownId = stored?.userId ?? publicId;
    if (publicId != null && publicId == knownId) {
      if (await loadProfile(publicId) case final bytes?) return bytes;
    }
    if (cached != null || !hasDemand()) return cached;

    AuthenticatedArtistAvatar? fallback;
    try {
      fallback = await _authenticated(artworkId, hasDemand);
    } on Exception {
      return null;
    }
    if (fallback == null ||
        (knownId != null && fallback.userId != knownId) ||
        !fallback.current()) {
      return null;
    }
    // The app API only supplies medium. Its verified creator ID can still
    // locate an explicit larger URL through the credential-free profile API.
    if (fallback.userId case final id?) {
      if (await loadProfile(id, current: fallback.current) case final bytes?) {
        return bytes;
      }
    }
    if (!fallback.current()) return null;
    final bytes = await load(fallback.url);
    if (bytes == null || !fallback.current()) return null;
    await _remember(key, fallback.url, fallback.userId, large: false);
    return fallback.current() ? bytes : null;
  }

  Future<Uint8List?> _cachedImage(Uri url) async {
    try {
      final bytes = await _images.getCachedFileBytes(_imageKey(url));
      if (bytes != null && await _decodes(bytes)) return bytes;
      if (bytes != null) await _images.clearCache(_imageKey(url));
    } on Exception {
      // A missing/unreadable file can be fetched again.
    }
    return null;
  }

  String _imageKey(Uri url) =>
      _images.generateCacheKey('pixiv-artist-avatar:$url');

  Future<void> _remember(
    String key,
    Uri url,
    int? id, {
    required bool large,
  }) async {
    try {
      await _associations.put(
        key,
        jsonEncode({'url': url.toString(), 'userId': id, 'large': large}),
      );
    } on Exception {
      // This cache is disposable; the current row can still paint its image.
    }
  }
}

Future<bool> _decodes(Uint8List bytes) async {
  if (bytes.isEmpty || bytes.length > 512 * 1024) return false;
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    if (descriptor.width > 1024 || descriptor.height > 1024) return false;
    codec = await descriptor.instantiateCodec();
    if (codec.frameCount != 1) return false;
    final frame = await codec.getNextFrame();
    frame.image.dispose();
    return true;
  } on Exception {
    return false;
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}
