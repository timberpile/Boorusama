import 'dart:async';

import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../../core/configs/config/providers.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/content/content_access_provider.dart';
import '../../../core/content/content_media_access.dart';
import '../../../core/content/types.dart';
import '../../../core/http/client/coordination.dart';
import '../../../core/images/booru_image.dart';
import '../../../core/posts/details/routes.dart';
import '../../../core/posts/details/src/types/viewer_entry.dart';
import '../../../core/posts/details/types.dart';
import '../../../core/posts/details_parts/widgets.dart';
import '../../../core/posts/listing/src/widgets/infinite_scroll_listener.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/posts/post/widgets.dart';
import '../client_provider.dart';
import '../posts.dart';
import '../rule34video_repository.dart';
import 'providers.dart';

class Rule34VideoRelatedSection extends ConsumerWidget {
  const Rule34VideoRelatedSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfig;
    final post = InheritedPost.of<Post>(context);
    final request = watchRule34VideoViewerRequest(ref, post, config);
    final related = request == null
        ? null
        : ref.watch(
            rule34VideoViewerProvider(request)
                .select((state) => state.presentation?.related),
          );
    if (related == null || request == null) return const SliverToBoxAdapter();
    final access =
        request.access ??
        ref.watch(contentProfileAccessProvider(config.id))?.key;
    if (access == null || !ref.watch(_listingAccess(access, config.auth))) {
      return const SliverToBoxAdapter();
    }
    final bound = request.access != null;
    final posts = _visiblePosts(ref, config, access, related.items);
    final preview = posts.take(related.previewLimit ?? posts.length).toList();
    void open(int index) =>
        _openVideo(ref, config, access, bound, preview, index);
    return SliverRelatedPostsSection(
      title: context.t.post.detail.related_videos,
      posts: preview,
      imageUrl: (post) => post.thumbnailImageUrl,
      compact: true,
      preview: _VideoStrip(
        storageKey: PageStorageKey((request, 'related')),
        posts: preview,
        auth: config.auth,
        onTap: open,
      ),
      onTap: open,
      onViewAll: preview.length < posts.length || related.next != null
          ? () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => _VideoListPage(
                  config: config,
                  access: access,
                  bound: bound,
                  title: context.t.post.detail.related_videos,
                  seed: related.items,
                  next: related.next,
                  fetch: (client, next, token) async {
                    final page = await client.continueRelated(
                      post.id,
                      next,
                      cancelToken: token,
                    );
                    return (items: page.items, next: page.next);
                  },
                ),
              ),
            )
          : null,
    );
  }
}

const _previewCaptionPadding = 2.0;

class _VideoStrip extends StatelessWidget {
  const _VideoStrip({
    required this.storageKey,
    required this.posts,
    required this.auth,
    required this.onTap,
  });

  final PageStorageKey<Object> storageKey;
  final List<Post> posts;
  final BooruConfigAuth auth;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const spacing = 8.0;
      final width = ((constraints.maxWidth - spacing * 3) / 2).clamp(
        0.0,
        double.infinity,
      );
      final captionHeight = ImageGridItem.captionExtentForTitles(
        context,
        posts.map((post) => (post.booruData as Rule34VideoPostData).title),
        width: width,
        verticalPadding: _previewCaptionPadding,
      );
      return DetailsWidgetSeparator(
        child: SizedBox(
          height: width * 9 / 16 + captionHeight,
          child: ListView.separated(
            key: storageKey,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: spacing),
            itemCount: posts.length,
            separatorBuilder: (_, _) => const SizedBox(width: spacing),
            itemBuilder: (_, index) => SizedBox(
              width: width,
              child: _RelatedVideoCard(
                post: posts[index],
                captionVerticalPadding: _previewCaptionPadding,
                captionHeight: captionHeight,
                auth: auth,
                onTap: () => onTap(index),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _RelatedVideoCard extends StatelessWidget {
  const _RelatedVideoCard({
    required this.post,
    required this.auth,
    required this.onTap,
    this.captionVerticalPadding = 4,
    this.captionHeight,
  });

  final Post post;
  final BooruConfigAuth auth;
  final VoidCallback onTap;
  final double captionVerticalPadding;
  final double? captionHeight;

  @override
  Widget build(BuildContext context) => ImageGridItem(
    title: (post.booruData as Rule34VideoPostData).title,
    captionVerticalPadding: captionVerticalPadding,
    captionHeight: captionHeight,
    duration: post.duration,
    isAnimated: post.isVideo,
    onTap: onTap,
    image: BooruImage(
      config: auth,
      imageUrl: post.thumbnailImageUrl,
      forceCover: true,
      fit: BoxFit.cover,
      decodeAtLayoutSize: true,
    ),
  );
}

// A name-only edit keeps the same key. Changes to credentials or content
// policy revoke the captured key even while a list or preview is offscreen.
ProviderListenable<bool> _listingAccess(
  ContentAccessKey key,
  BooruConfigAuth auth,
) => contentAccessContextProvider(key).select((access) {
  final config = access?.config;
  return config != null &&
      config.auth == auth &&
      rule34VideoAllowsExplicit(config.search.filter);
});

List<Post> _visiblePosts(
  WidgetRef ref,
  BooruConfig config,
  ContentAccessKey access,
  Iterable<Rule34VideoItem> items,
) => [
  for (final item in items)
    if (rule34VideoPostFromItem(item, profileId: config.id) case final post
        when ref
                .watch(
                  sessionPostVisibilityProvider((access: access, post: post)),
                )
                .asData
                ?.value ??
            false)
      post,
];

void _openVideo(
  WidgetRef ref,
  BooruConfig config,
  ContentAccessKey access,
  bool bound,
  List<Post> posts,
  int index,
) {
  if (!ref.read(_listingAccess(access, config.auth))) return;
  final binding = !bound
      ? null
      : access.profileId == null
      ? ViewerSourceBinding.publicRead(posts[index].origin)
      : ViewerSourceBinding(config);
  goToPostDetailsPageCore(
    ref: ref,
    config: config,
    posts: posts,
    initialIndex: index,
    initialThumbnailUrl: posts[index].thumbnailImageUrl,
    hero: false,
    entries: binding == null
        ? null
        : [
            for (final (index, post) in posts.indexed)
              PostViewerEntry(post: post, occurrenceId: index, source: binding),
          ],
  );
}

typedef _VideoPage<C> = ({List<Rule34VideoItem> items, C? next});

class _VideoListPage<C extends Object> extends ConsumerStatefulWidget {
  const _VideoListPage({
    required this.config,
    required this.access,
    required this.bound,
    required this.title,
    required this.seed,
    required this.next,
    required this.fetch,
  });

  final BooruConfig config;
  final ContentAccessKey access;
  final bool bound;
  final String title;
  final List<Rule34VideoItem> seed;
  final C? next;
  final Future<_VideoPage<C>> Function(Rule34VideoClient, C, CancelToken) fetch;

  @override
  ConsumerState<_VideoListPage<C>> createState() => _VideoListPageState<C>();
}

class _VideoListPageState<C extends Object>
    extends ConsumerState<_VideoListPage<C>> {
  late final _items = {for (final item in widget.seed) item.id: item};
  late var _next = widget.next;
  final _visited = <C>{};
  final _scroll = ScrollController();
  CancelToken? _pending;
  var _failed = false;
  var _active = true;
  var _checkScheduled = false;
  var _automaticPaused = false;
  var _visibleCount = 0;
  int? _visibleBeforeLoad;
  var _initialRequests = 0;
  var _lastScrollRequestOffset = 0.0;

  void _scheduleNearEndCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted || !_scroll.hasClients) return;
      if (_visibleBeforeLoad case final count?) {
        _visibleBeforeLoad = null;
        _automaticPaused = _visibleCount <= count;
      }
      final position = _scroll.position;
      if (!position.hasContentDimensions || position.viewportDimension <= 0) {
        return;
      }
      final firstPage = _items.isEmpty && _visited.isEmpty;
      final shortViewport =
          position.maxScrollExtent == 0 && _initialRequests < 2;
      if (firstPage || shortViewport) {
        if (_canAutomaticallyLoad) {
          _initialRequests++;
          unawaited(_load());
        }
      } else if (position.extentAfter <= position.viewportDimension) {
        _loadNearEnd();
      }
    });
  }

  bool get _canAutomaticallyLoad =>
      _active &&
      _next != null &&
      _pending == null &&
      !_automaticPaused &&
      !_failed &&
      _visibleBeforeLoad == null;

  void _loadNearEnd() {
    if (!_canAutomaticallyLoad || !_scroll.hasClients) return;
    final offset = _scroll.position.pixels;
    if (offset <= _lastScrollRequestOffset) return;
    _lastScrollRequestOffset = offset;
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = ModalRoute.isCurrentOf(context) ?? true;
    if (!_active) _pending?.cancel();
  }

  @override
  void dispose() {
    _pending?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final next = _next;
    if (_pending != null ||
        next == null ||
        !_active ||
        !ref.read(_listingAccess(widget.access, widget.config.auth))) {
      return;
    }
    final token = CancelToken();
    final previousCount = _visibleCount;
    setState(() {
      _pending = token;
      _failed = false;
    });
    bool current() =>
        mounted &&
        _active &&
        !token.isCancelled &&
        ref.read(_listingAccess(widget.access, widget.config.auth));
    try {
      final client = ref.read(rule34VideoClientProvider(widget.config.auth));
      final page = await runWithApiRequestContext(
        ApiRequestContext(
          requestClass: ApiRequestClass.userInitiated,
          canStart: current,
          cancelToken: token,
          allowCooldownRetry: false,
        ),
        () => widget.fetch(client, next, token),
      );
      if (!current()) return;
      setState(() {
        for (final item in page.items) {
          _items.putIfAbsent(item.id, () => item);
        }
        _visited.add(next);
        _next = _visited.contains(page.next) ? null : page.next;
        _visibleBeforeLoad = previousCount;
      });
    } catch (_) {
      if (current()) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final profile = _listingAccess(widget.access, config.auth);
    ref.listen(profile, (_, live) {
      if (!live) _pending?.cancel();
    });
    final profileLive = ref.watch(profile);
    final posts = profileLive
        ? _visiblePosts(ref, config, widget.access, _items.values)
        : const <Post>[];
    _visibleCount = posts.length;
    if (profileLive && _active && _pending == null && _next != null) {
      _scheduleNearEndCheck();
    }
    return Scaffold(
      appBar: KurumiAppBar(title: Text(widget.title)),
      body: InfiniteScrollListener(
        scrollController: _scroll,
        onBottomReached: _loadNearEnd,
        prefetchExtentFactor: 1,
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(8),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  const spacing = 8.0;
                  final extent = constraints.crossAxisExtent;
                  final columns = (extent / (208 + spacing)).ceil().clamp(
                    1,
                    100,
                  );
                  final width = (extent - (columns - 1) * spacing) / columns;
                  return SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisExtent:
                          width * 9 / 16 + ImageGridItem.captionExtent(context),
                      mainAxisSpacing: spacing,
                      crossAxisSpacing: spacing,
                    ),
                    itemCount: posts.length,
                    itemBuilder: (context, index) => _RelatedVideoCard(
                      post: posts[index],
                      auth: config.auth,
                      onTap: () => _openVideo(
                        ref,
                        config,
                        widget.access,
                        widget.bound,
                        posts,
                        index,
                      ),
                    ),
                  );
                },
              ),
            ),
            if (profileLive && _next != null)
              SliverToBoxAdapter(
                child: Center(
                  child: _pending != null
                      ? const CircularProgressIndicator.adaptive()
                      : TextButton(
                          onPressed: _load,
                          child: Text(
                            _failed
                                ? context.t.generic.action.retry
                                : context.t.infinite_scroll.load_more,
                          ),
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

void openRule34VideoUploader(
  BuildContext context,
  BooruConfig config,
  String name,
  int member,
) {
  final container = ProviderScope.containerOf(context, listen: false);
  final bound = container.read(currentContentAccessKeyProvider);
  final access =
      bound ?? container.read(contentProfileAccessProvider(config.id))?.key;
  if (access == null || !container.read(_listingAccess(access, config.auth))) {
    return;
  }
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _VideoListPage<int>(
        config: config,
        access: access,
        bound: bound != null,
        title: name,
        seed: const [],
        next: 1,
        fetch: (client, next, token) async {
          final page = await client.memberUploads(
            member,
            page: next,
            cancelToken: token,
          );
          return (items: page.items, next: page.hasMore ? next + 1 : null);
        },
      ),
    ),
  );
}
