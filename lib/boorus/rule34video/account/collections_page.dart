import 'dart:async';

import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../../core/configs/config/providers.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/configs/manage/widgets.dart';
import '../../../core/content/content_media_access.dart';
import '../../../core/errors/types.dart';
import '../../../core/http/client/coordination.dart';
import '../../../core/images/booru_image.dart';
import '../../../core/posts/listing/providers.dart';
import '../../../core/posts/listing/widgets.dart';
import '../../../core/posts/post/types.dart';
import '../client_provider.dart';
import '../posts.dart';
import '../rule34video_repository.dart';
import 'account_page.dart';

typedef Rule34VideoPageLoader = Future<Rule34VideoPage> Function(
  int page,
  CancelToken token,
);

class Rule34VideoVideoGrid extends ConsumerWidget {
  const Rule34VideoVideoGrid({
    required this.fetch,
    this.sliverHeaders,
    super.key,
  });
  final Rule34VideoPageLoader fetch;
  final List<Widget> Function(PostGridController<Post>)? sliverHeaders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watchConfig;
    if (!isRule34VideoProfile(profile.auth) ||
        !rule34VideoAllowsExplicit(profile.search.filter)) {
      return Center(child: Text(context.t.navigation.unavailable_profile));
    }
    return PostScope<Post>(
      cancelRefreshRequests: true,
      fetcher: (page) => TaskEither.tryCatch(() async {
        final caller = ApiRequestContext.current();
        final token = caller.cancelToken ?? CancelToken();
        if (caller.isPassive || token.isCancelled) {
          throw RequestCancelledError();
        }
        final result = await fetch(page, token);
        if (token.isCancelled) throw RequestCancelledError();
        return rule34VideoListingResult(profile, page, result);
      }, rule34VideoListingError),
      builder: (context, controller) => PostGrid<Post>(
        controller: controller,
        safeArea: false,
        sliverHeaders: sliverHeaders?.call(controller),
        header: sliverHeaders == null
            ? null
            : const PostGridConfigurationHeader<Post>(
                blacklistOnly: true,
                showCounter: false,
              ),
      ),
    );
  }
}

PostResult<Post> rule34VideoListingResult(
  BooruConfig profile,
  int page,
  Rule34VideoPage result, {
  List<Rule34VideoItem>? items,
  int? total,
  int? pageSize,
}) =>
    [
      for (final item in items ?? result.items)
        rule34VideoPostFromItem(item, profileId: profile.id),
    ].toResult(
      total: total ?? result.total,
      pageSize:
          pageSize ??
          (result.hasMore && result.items.isNotEmpty
              ? result.items.length
              : null),
      maxPage: page + (result.hasMore ? 1 : 0),
      hasMore: result.hasMore,
    );

BooruError rule34VideoListingError(Object error, StackTrace _) =>
    switch (error) {
      final RequestCancelledError cancelled => cancelled,
      DioException(type: DioExceptionType.cancel) => RequestCancelledError(),
      DioException(error: ApiCooldownException(:final retryAt)) =>
        RateLimitedError(retryAt),
      _ => AppError(
        type: AppErrorType.loadDataFromServerFailed,
        message: 'Rule34Video listing unavailable',
      ),
    };

class Rule34VideoMyPlaylistsPage extends StatelessWidget {
  const Rule34VideoMyPlaylistsPage({super.key});

  @override
  Widget build(BuildContext context) => Rule34VideoAccountPage(
    title: context.t.rule34video.my_playlists,
    builder: (context, access) => Scaffold(
      appBar: KurumiAppBar(title: Text(context.t.rule34video.my_playlists)),
      body: Rule34VideoPlaylistList(
        fetch: (page, token, from) => access.read(
          (client, token) =>
              client.playlists(page: page, from: from, cancelToken: token),
          cancelToken: token,
        ),
        onOpen: (playlist) => _openPlaylist(
          context,
          access.profile,
          playlist,
          accountId: access.accountId,
        ),
      ),
    ),
  );
}

void openRule34VideoPublicPlaylist(
  BuildContext context,
  BooruConfig profile,
  Rule34VideoPlaylist playlist,
) => _openPlaylist(context, profile, playlist);

void _openPlaylist(
  BuildContext context,
  BooruConfig profile,
  Rule34VideoPlaylist playlist, {
  String? accountId,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final accessKey = container.read(currentContentAccessKeyProvider);
  final required = container.read(contentAccessRequiredProvider);
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => CurrentBooruConfigScope(
        config: profile,
        accessKey: accessKey,
        requireAccess: required,
        child: accountId != null
            ? Rule34VideoAccountPage(
                title: playlist.title,
                accountId: accountId,
                builder: (_, access) =>
                    _PlaylistVideosPage(playlist, access: access),
              )
            : _PlaylistVideosPage(playlist),
      ),
    ),
  );
}

class _PlaylistVideosPage extends ConsumerWidget {
  const _PlaylistVideosPage(this.playlist, {this.access});
  final Rule34VideoPlaylist playlist;
  final Rule34VideoAccountAccess? access;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: KurumiAppBar(title: Text(playlist.title)),
    body: Rule34VideoVideoGrid(
      fetch: (page, token) {
        if (access case final account?) {
          return account.read(
            (client, token) =>
                client.playlistVideos(playlist, page: page, cancelToken: token),
            cancelToken: token,
          );
        }
        return ref
            .read(rule34VideoClientProvider(ref.readConfigAuth))
            .playlistVideos(playlist, page: page, cancelToken: token);
      },
    ),
  );
}

class Rule34VideoPlaylistList extends ConsumerStatefulWidget {
  const Rule34VideoPlaylistList({
    required this.fetch,
    required this.onOpen,
    this.sliverHeaders = const [],
    super.key,
  });
  final Future<Rule34VideoPlaylistsPage> Function(int, CancelToken, String?)
  fetch;
  final ValueChanged<Rule34VideoPlaylist> onOpen;
  final List<Widget> sliverHeaders;

  @override
  ConsumerState<Rule34VideoPlaylistList> createState() => _PlaylistListState();
}

class _PlaylistListState extends ConsumerState<Rule34VideoPlaylistList> {
  final _items = <int, Rule34VideoPlaylist>{};
  final _scroll = ScrollController();
  CancelToken? _pending;
  int? _next = 1;
  String? _from;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _nearEnd() {
    if (_scroll.hasClients && _scroll.position.extentAfter < 240 && !_failed) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _pending?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final next = _next;
    if (!mounted || next == null || _pending != null) return;
    if (!rule34VideoAllowsExplicit(ref.readConfig.search.filter)) {
      setState(() => _next = null);
      return;
    }
    final token = CancelToken();
    setState(() {
      _pending = token;
      _failed = false;
    });
    try {
      final result = await widget.fetch(next, token, _from);
      if (!mounted || token.isCancelled) return;
      setState(() {
        for (final item in result.items) {
          _items.putIfAbsent(item.id, () => item);
        }
        _from = result.nextPageParameter;
        _next = result.hasMore ? next + 1 : null;
      });
    } catch (error) {
      if (mounted && !token.isCancelled) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(
    controller: _scroll,
    slivers: [
      ...widget.sliverHeaders,
      SliverList.builder(
        itemCount: _items.length,
        itemBuilder: (context, index) {
          final playlist = _items.values.elementAt(index);
          return ListTile(
            leading: SizedBox(
              width: 72,
              height: 48,
              child: switch (playlist.cover) {
                final cover? => Rule34VideoCollectionImage(cover),
                null => const Icon(Icons.playlist_play),
              },
            ),
            title: Text(playlist.title),
            subtitle: switch (playlist.videoCount) {
              final count? => Text(context.t.rule34video.video_count(n: count)),
              null => null,
            },
            trailing: const Icon(Icons.chevron_right),
            onTap: () => widget.onOpen(playlist),
          );
        },
      ),
      SliverToBoxAdapter(
        child: Center(
          child: switch ((_pending, _next, _failed, _items.isEmpty)) {
            (final CancelToken _, _, _, _) => const Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator.adaptive(),
            ),
            (_, final int _, final failed, _) => TextButton(
              onPressed: _load,
              child: Text(
                failed
                    ? context.t.generic.action.retry
                    : context.t.infinite_scroll.load_more,
              ),
            ),
            (_, null, _, true) => Padding(
              padding: const EdgeInsets.all(20),
              child: Text(context.t.rule34video.no_playlists),
            ),
            _ => const SizedBox.shrink(),
          },
        ),
      ),
    ],
  );
}

class Rule34VideoCollectionImage extends ConsumerWidget {
  const Rule34VideoCollectionImage(this.uri, {this.fallback, super.key});
  final Uri uri;
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) => BooruImage(
    config: ref.watchConfigAuth,
    imageUrl: uri.toString(),
    fit: BoxFit.cover,
    forceCover: true,
    decodeAtLayoutSize: true,
    placeholderWidget: fallback,
    errorWidget: fallback,
  );
}
