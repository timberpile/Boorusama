import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../configs/config/types.dart';
import '../../configs/network/providers.dart';
import '../../content/content_access.dart';
import '../../content/content_access_provider.dart';
import '../../content/content_media_dio.dart';
import '../../http/client/providers.dart';
import '../../http/client/src/coordination/api_request_context.dart';
import '../../local_media/local_media_enrichment.dart';
import '../../local_media/local_media_library.dart';
import '../../local_media/local_media_models.dart';
import '../../local_media/local_media_reference.dart';
import '../links/boorusama_post_link.dart';
import '../post/types.dart';
import '../rating/types.dart';

// A saved post can retain original media facts even when its preview is
// represented by a different URL. Never silently export that poster as a JPEG.
bool expectsGif(Post post) =>
    post.isGif ||
    post.detailFacts.originalFormat == 'gif' ||
    originalFormatFromUrl(post.originalImageUrl) == 'gif';

/// An animation stored separately from its grid poster has no still rendition
/// that can stand in for the original in Remix.
bool isRemixImageSource(Post post) {
  if (post.requiresDetailLookup || post.isFlash || post.isVideo) return false;
  if (post.booruData
      case GifPreviewPostData(isGifPreview: true) ||
          VideoPreviewPostData(isVideoPreview: true)) {
    return false;
  }
  return expectsGif(post) || post.detailFacts.originalAnimated != true;
}

sealed class CaptionSource {
  const CaptionSource();
}

/// Attribution captured at handoff, not permission to fetch the original.
typedef GifVideoOrigin = ({
  Post post,
  LocalCaptionSource? local,
  BoorusamaPostLink? originalPost,
});

final class ConvertedGifSource extends CaptionSource {
  const ConvertedGifSource(
    this.origin,
    this.path,
    this.isCurrent,
    this.validatedSha256,
  );
  final String validatedSha256;

  Future<LocalMediaReference> verify(Uint8List bytes) async {
    if (await compute(_sha256, bytes) != validatedSha256) {
      throw const LocalMediaUnsupported();
    }
    return LocalMediaReference.parse(validatedSha256);
  }

  final GifVideoOrigin origin;
  final String path;
  final bool Function() isCurrent;
}

final class LocalCaptionSource extends CaptionSource {
  const LocalCaptionSource(this.item, {this.originalPost});

  final LocalMediaItem item;
  final BoorusamaPostLink? originalPost;

  Future<String> verifiedMd5(Uint8List bytes) async {
    final (sha, digest) = await compute(_digests, bytes);
    if (sha != item.reference.sha256 || digest != item.md5) {
      throw const LocalMediaUnsupported();
    }
    return digest;
  }

  static (String, String) _digests(Uint8List bytes) =>
      (_sha256(bytes), captionSourceMd5(bytes));

  LocalCaptionSource capture(LocalMediaLibrary library) {
    final current = library.find(item.reference);
    if (current == null ||
        current.id != item.id ||
        current.libraryGeneration != item.libraryGeneration) {
      throw const LocalMediaUnsupported();
    }
    return LocalCaptionSource(
      current,
      originalPost: library.originalPost(current),
    );
  }
}

final class RemoteCaptionSource extends CaptionSource {
  const RemoteCaptionSource(this.post, this.access, this.url);

  final Post post;
  final ContentAccessContext access;
  final String url;

  ProviderListenable<AsyncValue<bool>> get visibility =>
      remixVisibility(post, access);

  bool isCurrent(WidgetRef ref) => isRemoteRemixCurrent(ref, post, access);

  Future<Stream<Uint8List>> open(WidgetRef ref, CancelToken token) async {
    final config = access.config!;
    final policy = config.anonymousReadScope?.source;
    bool allowedUrl(String value) {
      final uri = Uri.tryParse(value);
      return uri != null &&
          const {'https', 'http'}.contains(uri.scheme) &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty &&
          (policy?.allowsMedia(uri) ?? true);
    }

    if (!allowedUrl(url)) throw const LocalMediaUnsupported();
    final request = ref
        .read(networkSettingsProvider(config.auth))
        .resolveMedia(
          url,
          headers: ref.read(httpHeadersProvider(config.auth)),
          sourceUrl: config.url,
        );
    if (!allowedUrl(request.url)) throw const LocalMediaUnsupported();
    final dio = ref.read(contentMediaDioProvider(access.key));
    final response = await dio.get<ResponseBody>(
      request.url,
      cancelToken: token,
      options: Options(
        headers: request.headers,
        extra: const {apiMediaRequestKey: true},
        responseType: ResponseType.stream,
        followRedirects: true,
        receiveTimeout: const Duration(seconds: 20),
      ),
    );
    final body = response.data;
    if (response.statusCode != 200 || body == null) {
      throw const LocalMediaUnsupported();
    }
    return body.stream;
  }
}

ProviderListenable<AsyncValue<bool>> remixVisibility(
  Post post,
  ContentAccessContext access,
) => contentPostVisibilityProvider((access: access.key, post: post));

bool isRemoteRemixCurrent(
  WidgetRef ref,
  Post post,
  ContentAccessContext access,
) {
  final visible = ref.read(remixVisibility(post, access));
  return identical(
        ref.read(contentAccessContextProvider(access.key)),
        access,
      ) &&
      (access.config?.anonymousReadScope?.isCurrent ?? true) &&
      !visible.isLoading &&
      (visible.asData?.value ?? false);
}

Future<Uint8List> readCaptionBytes(
  Stream<List<int>> stream,
  LocalMediaCancellation cancellation,
) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    cancellation.check();
    if (bytes.length + chunk.length > LocalMediaImportBudget.imageBytes) {
      throw const LocalMediaLimit();
    }
    bytes.add(chunk);
  }
  cancellation.check();
  return bytes.takeBytes();
}

Future<LocalMediaItem> saveCaptionCopy({
  required LocalMediaLibrary library,
  required CaptionSource source,
  required String? sourceMd5,
  required Uint8List encoded,
  LocalMediaFormat outputFormat = LocalMediaFormat.jpeg,
  required LocalMediaProbe probe,
  required LocalMediaCancellation cancellation,
  LocalMediaReference? verifiedReference,
  void Function(double? fraction)? onProgress,
}) async {
  final reference =
      verifiedReference ??
      LocalMediaReference.parse(await compute(_sha256, encoded));
  cancellation.check();
  if (source case LocalCaptionSource(:final item)
      when item.reference == reference) {
    throw StateError('Caption copy matches its source');
  }
  (List<LocalMediaTag>, Rating, String?, BoorusamaPostLink?) remote(
    Post post,
    BoorusamaPostLink? link,
  ) {
    final metadata = metadataFromMatches(
      [post],
      automatic: false,
      applyMetadata: true,
    );
    return (
      metadata.tags,
      metadata.rating,
      metadata.source,
      link,
    );
  }

  final (tags, rating, origin, originalPost) = switch (source) {
    LocalCaptionSource(:final item, :final originalPost) ||
    ConvertedGifSource(
      origin: (
        local: LocalCaptionSource(:final item, :final originalPost),
        post: _,
        originalPost: _,
      ),
    ) => (item.tags, item.rating, item.source, originalPost),
    RemoteCaptionSource(:final post, :final access) => remote(
      post,
      BoorusamaPostLink.fromPost(post, auth: access.config?.auth),
    ),
    ConvertedGifSource(:final origin) => remote(
      origin.post,
      origin.originalPost,
    ),
  };
  await library.import(
    _stagedBytes(encoded, cancellation, onProgress),
    inspect: (_, format) async {
      if (format != outputFormat) throw const LocalMediaUnsupported();
      return probe;
    },
    cancellation: cancellation,
    budget: LocalMediaImportBudget(maxBytes: LocalMediaImportBudget.imageBytes),
    tags: tags,
    rating: rating,
    source: origin,
    sourceMd5: sourceMd5,
    editorMade: true,
    originalPost: originalPost,
  );
  return library.find(reference) ??
      (throw StateError('Saved item unavailable'));
}

// The importer consumes each chunk only after writing and hashing the previous
// one. Flush, commit and durability checks follow the final byte.
Stream<Uint8List> _stagedBytes(
  Uint8List bytes,
  LocalMediaCancellation cancellation,
  void Function(double?)? onProgress,
) async* {
  const chunkSize = 256 * 1024;
  for (var start = 0; start < bytes.length;) {
    cancellation.check();
    final end = (start + chunkSize).clamp(0, bytes.length);
    yield Uint8List.sublistView(bytes, start, end);
    cancellation.check();
    onProgress?.call(end / bytes.length);
    start = end;
  }
  onProgress?.call(null);
}

String _sha256(Uint8List bytes) => sha256.convert(bytes).toString();
String captionSourceMd5(Uint8List bytes) => md5.convert(bytes).toString();
