import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../boorus/nhentai/availability.dart';
import '../../../boorus/booru/types.dart';
import '../../../configs/config/types.dart';
import '../../../content/content_access.dart';
import '../../../content/content_access_provider.dart';
import '../../../content/content_media_dio.dart';
import '../../../http/client/providers.dart';
import '../../../http/client/src/data/source_media_http_adapter.dart';
import '../../links/boorusama_post_link.dart';
import '../../post/types.dart';

bool matchesGifVideoSource(Post post, ContentAccessKey key) =>
    post.isVideo &&
    post.origin.booruType == key.engine &&
    post.origin.sourceHost == key.siteNamespace &&
    (post.origin.profileIdHint == null ||
        post.origin.profileIdHint == key.profileId);

/// A deliberate video download follows the captured account, not its feed
/// filters. Public reads still require their original isolated transport.
final gifVideoAuthProvider = Provider.autoDispose
    .family<BooruConfigAuth?, ContentAccessKey>(
      (ref, key) {
        final id = key.profileId;
        if (id == null) {
          final auth = ref
              .watch(contentAccessContextProvider(key))
              ?.config
              ?.auth;
          return (auth?.anonymousReadScope?.isCurrent ?? false) ? auth : null;
        }
        final auth = ref.watch(
          contentAccessScopesProvider.select((scopes) {
            final scope = scopes[id];
            return scope?.authEpoch == key.authEpoch
                ? scope?.config.auth
                : null;
          }),
        );
        if (auth == null ||
            auth.booruType != key.engine ||
            normalizePostSourceHost(auth.url) != key.siteNamespace ||
            (key.engine == BooruType.nhentai &&
                !ref.watch(nhentaiAvailableProvider))) {
          return null;
        }
        return auth;
      },
      dependencies: [
        contentAccessScopesProvider,
        contentAccessContextProvider,
        nhentaiAvailableProvider,
      ],
    );

/// Keep the same credential and redirect boundary as contentMediaDioProvider,
/// but do not tear down the stream when only the display policy rotates.
final gifVideoDioProvider = Provider.autoDispose.family<Dio?, ContentAccessKey>(
  (ref, key) {
    final auth = ref.watch(gifVideoAuthProvider(key));
    if (auth == null) return null;
    if (key.profileId == null) return ref.watch(contentMediaDioProvider(key));
    final source = ref.watch(dioForWidgetProvider(auth));
    var active = true;
    final client = Dio(source.options.copyWith(queryParameters: const {}))
      ..httpClientAdapter = SourceMediaHttpClientAdapter(
        delegate: source.httpClientAdapter,
        source: BoorusamaPostLink.parseSourceSite(auth.url),
        current: () => active && ref.read(gifVideoAuthProvider(key)) == auth,
      );
    ref.onDispose(() {
      active = false;
      client.close(force: true);
    });
    return client;
  },
  dependencies: [
    gifVideoAuthProvider,
    contentMediaDioProvider,
    dioForWidgetProvider,
  ],
);
