import 'dart:async';
import 'dart:convert';

import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:intl/intl.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../../core/configs/config/providers.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/configs/manage/providers.dart';
import '../../../core/configs/manage/widgets.dart';
import '../../../core/content/content_access_provider.dart';
import '../../../core/content/content_media_access.dart';
import '../../../core/http/client/coordination.dart';
import '../../../core/navigation/destination_activity.dart';
import '../../../core/posts/listing/providers.dart';
import '../../../core/posts/listing/widgets.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/search/following_topics/src/widgets/follow_button_shape.dart';
import '../../../core/search/following_topics/src/widgets/topic_follow_control.dart';
import '../../../core/search/search/routes.dart';
import '../../../core/search/selected_tags/types.dart';
import '../../../core/tags/details/src/internal_widgets/tag_detail_region.dart';
import '../client_provider.dart';
import '../rule34video_repository.dart';
import '../search/query.dart';
import 'account_page.dart';
import 'automatic_sign_in.dart';
import 'client_provider.dart';
import 'collections_page.dart';
import 'member_avatars.dart';
import 'session.dart';

final rule34VideoMemberProvider = FutureProvider.autoDispose
    .family<Rule34VideoMember, (BooruConfig, int)>((ref, key) {
      final (profile, id) = key;
      if (!isRule34VideoProfile(profile.auth) ||
          !rule34VideoAllowsExplicit(profile.search.filter)) {
        throw const FormatException('Rule34Video member unavailable');
      }
      final access = ref.read(contentProfileAccessProvider(profile.id))?.key;
      final avatars = rule34VideoAvatarIndexProvider(profile.id);
      final index = ref.read(avatars.notifier);
      final token = CancelToken();
      ref.onDispose(token.cancel);
      return runWithApiRequestContext(
        ApiRequestContext(
          requestClass: ApiRequestClass.userInitiated,
          replaySafety: ApiReplaySafety.safeRead,
          cancelToken: token,
          canStart: () => !token.isCancelled,
          allowCooldownRetry: false,
        ),
        () => ref
            .read(rule34VideoClientProvider(profile.auth))
            .member(id, cancelToken: token),
      ).then((member) {
        if (!token.isCancelled &&
            access != null &&
            identical(index, ref.read(avatars.notifier)) &&
            ref.read(contentAccessContextProvider(access))?.config == profile) {
          final updated = {...index.state}..remove(id);
          if (member.avatar case final uri?) updated[id] = uri;
          if (updated.length > 64) updated.remove(updated.keys.first);
          index.state = updated;
        }
        return member;
      });
    });

void openRule34VideoMember(
  BuildContext context,
  BooruConfig profile,
  int id,
  String name,
) {
  final container = ProviderScope.containerOf(context, listen: false);
  final access = container.read(currentContentAccessKeyProvider);
  final required = container.read(contentAccessRequiredProvider);
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => CurrentBooruConfigScope(
        config: profile,
        accessKey: access,
        requireAccess: required,
        child: _Rule34VideoMemberPage(id, name),
      ),
    ),
  );
}

class _Rule34VideoMemberPage extends ConsumerStatefulWidget {
  const _Rule34VideoMemberPage(this.id, this.name);
  final int id;
  final String name;

  @override
  ConsumerState<_Rule34VideoMemberPage> createState() => _MemberPageState();
}

class _MemberPageState extends ConsumerState<_Rule34VideoMemberPage>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 3, vsync: this);
  final _collections = GlobalKey();
  final _profileName = GlobalKey();
  final _subscription = GlobalKey();
  final _opened = {0};
  var _selected = 0;
  var _useProfileUploads = true;
  var _aboutExpanded = false;
  var _showToolbarTitle = false;
  var _titleCheckScheduled = false;
  CancelToken? _searchLookup;

  @override
  void dispose() {
    _searchLookup?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  void _updateToolbarTitle() {
    if (_titleCheckScheduled) return;
    _titleCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _titleCheckScheduled = false;
      if (!mounted) return;
      final name = _profileName.currentContext?.findRenderObject();
      if (name is! RenderBox || !name.hasSize) return;
      final viewport = RenderAbstractViewport.maybeOf(name);
      if (viewport == null) return;
      final bottom = name.localToGlobal(
        Offset(0, name.size.height),
        ancestor: viewport,
      );
      final collapsed = bottom.dy <= 0;
      if (collapsed != _showToolbarTitle) {
        setState(() => _showToolbarTitle = collapsed);
      }
    });
  }

  void _selectTab(int index) {
    setState(() {
      _selected = index;
      _opened.add(index);
    });
    _updateToolbarTitle();
  }

  Future<void> _searchArtist(BooruConfig profile, String name) async {
    if (_searchLookup != null) return;
    final token = CancelToken();
    final route = ModalRoute.of(context);
    setState(() => _searchLookup = token);
    bool current() =>
        mounted &&
        !token.isCancelled &&
        (route?.isCurrent ?? false) &&
        ref.readConfig == profile;
    try {
      final query = await _artistQuery(profile, name, token, current);
      if (!current()) return;
      await goToSearchPage(
        ref,
        config: profile,
        tags: SearchTagSet.fromList([query]),
      );
    } finally {
      if (mounted) setState(() => _searchLookup = null);
    }
  }

  Future<String> _artistQuery(
    BooruConfig profile,
    String name,
    CancelToken token,
    bool Function() current,
  ) async {
    // Member accounts and artist tags use independent IDs. Only a unique
    // artist-name match is used. Other accounts can still search their uploads.
    final uploader = rule34VideoUploaderQuery(widget.id);
    try {
      return await runWithApiRequestContext(
        ApiRequestContext(
          requestClass: ApiRequestClass.userInitiated,
          replaySafety: ApiReplaySafety.safeRead,
          cancelToken: token,
          canStart: current,
          allowCooldownRetry: false,
        ),
        () => Rule34VideoQuery.resolveNames(
          'artist:${jsonEncode(name)}',
          (kind, query) => ref
              .read(rule34VideoClientProvider(profile.auth))
              .suggest(kind: kind, query: query, cancelToken: token),
        ),
      );
    } on Rule34VideoQueryException {
      return uploader;
    } on DioException {
      return uploader;
    } on FormatException {
      return uploader;
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watchConfig;
    final id = widget.id;
    if (!isRule34VideoProfile(profile.auth) ||
        !rule34VideoAllowsExplicit(profile.search.filter)) {
      return Scaffold(
        appBar: KurumiAppBar(title: Text(widget.name)),
        body: Center(child: Text(context.t.navigation.unavailable_profile)),
      );
    }
    final request = rule34VideoMemberProvider((profile, id));
    final member = ref.watch(request);
    final identity =
        member.valueOrNull ?? Rule34VideoMember(id: id, name: widget.name);
    final wide = context.isLargeScreen;
    if (!wide) _updateToolbarTitle();
    final text = context.t.rule34video;
    Widget profileHeader({required bool selected}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MemberIdentity(
          member: identity,
          nameKey: selected && !wide ? _profileName : null,
          aboutExpanded: _aboutExpanded,
          onAboutTap: () => setState(() => _aboutExpanded = !_aboutExpanded),
          follow: member.hasValue
              ? FollowTopicButton(
                  query: rule34VideoUploaderQuery(id),
                  compact: true,
                )
              : null,
          subscribe: member.hasValue && selected
              ? _SubscribeButton(id, key: _subscription)
              : null,
        ),
        if (member.isLoading && !member.hasValue)
          const LinearProgressIndicator(),
        if (member.hasError)
          TextButton(
            onPressed: () => ref.invalidate(request),
            child: Text(context.t.generic.action.retry),
          ),
      ],
    );
    List<Widget> slivers(int index, [PostGridController<Post>? grid]) {
      final videos =
          _memberCount(identity, 'videos') ?? identity.uploads?.total;
      return [
        if (!wide)
          SliverToBoxAdapter(
            child: profileHeader(selected: _selected == index),
          ),
        PinnedHeaderSliver(
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TabBar(
                          controller: _tabs,
                          isScrollable: true,
                          tabAlignment: TabAlignment.start,
                          indicatorColor: Theme.of(context).colorScheme.primary,
                          indicatorSize: TabBarIndicatorSize.label,
                          labelPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          dividerHeight: 0,
                          onTap: _selectTab,
                          tabs: [
                            Tab(
                              text: videos == null
                                  ? text.videos
                                  : '${text.videos} ${_memberCountFormat(context).format(videos)}',
                            ),
                            Tab(text: context.t.profile.favorites),
                            Tab(text: text.playlists),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: context.t.generic.action.search,
                        onPressed: _searchLookup == null
                            ? () => _searchArtist(profile, identity.name)
                            : null,
                        icon: _searchLookup == null
                            ? const Icon(Icons.search)
                            : const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                      ),
                      if (grid != null)
                        PostGridConfigIconButton<Post>(
                          postController: grid,
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
              ],
            ),
          ),
        ),
      ];
    }

    final client = ref.watch(rule34VideoClientProvider(profile.auth));
    final active = NavigationActivity.of(context);
    Widget tab(int index, Widget child) => NavigationActivity(
      key: ValueKey((profile, index)),
      active: active && _selected == index,
      child: child,
    );
    return Scaffold(
      appBar: KurumiAppBar(
        title: !wide && _showToolbarTitle
            ? Text(
                identity.name,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              )
            : null,
      ),
      body: TagDetailsRegion(
        showBackButton: false,
        detailsBuilder: (_) => profileHeader(selected: true),
        builder: (_) => NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (!wide && notification.metrics.axis == Axis.vertical) {
              _updateToolbarTitle();
            }
            return false;
          },
          child: IndexedStack(
            key: _collections,
            index: _selected,
            children: [
              tab(
                0,
                Rule34VideoVideoGrid(
                  sliverHeaders: (grid) => slivers(0, grid),
                  fetch: (page, token) async {
                    if (page == 1 && _useProfileUploads) {
                      _useProfileUploads = false;
                      final data = await ref
                          .read(request.future)
                          .then<Rule34VideoMember?>(
                            (value) => value,
                            onError: (Object _, StackTrace _) => null,
                          );
                      if (token.isCancelled) throw token.cancelError!;
                      if (data?.uploads case final uploads?
                          when !uploads.hasMore &&
                              uploads.total == uploads.items.length) {
                        return uploads;
                      }
                    }
                    return client.memberVideos(
                      id,
                      page: page,
                      cancelToken: token,
                    );
                  },
                ),
              ),
              if (_opened.contains(1))
                tab(
                  1,
                  Rule34VideoVideoGrid(
                    sliverHeaders: (grid) => slivers(1, grid),
                    fetch: (page, token) => client.memberFavorites(
                      id,
                      page: page,
                      cancelToken: token,
                    ),
                  ),
                )
              else
                const SizedBox.shrink(),
              if (_opened.contains(2))
                tab(
                  2,
                  Rule34VideoPlaylistList(
                    sliverHeaders: slivers(2),
                    fetch: (page, token, from) => client.memberPlaylists(
                      id,
                      page: page,
                      from: from,
                      cancelToken: token,
                    ),
                    onOpen: (playlist) => openRule34VideoPublicPlaylist(
                      context,
                      profile,
                      playlist,
                    ),
                  ),
                )
              else
                const SizedBox.shrink(),
            ],
          ),
        ),
      ),
    );
  }
}

class Rule34VideoMemberAvatar extends ConsumerWidget {
  const Rule34VideoMemberAvatar({
    required this.name,
    this.image,
    this.radius = 24,

    super.key,
  });
  final String name;
  final Uri? image;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final initials = Text(name.characters.firstOrNull?.toUpperCase() ?? '');
    return CircleAvatar(
      radius: radius,
      child: switch (image) {
        final uri? => ClipOval(
          child: SizedBox.square(
            dimension: radius * 2,
            child: Rule34VideoCollectionImage(
              uri,
              fallback: Center(child: initials),
            ),
          ),
        ),
        null => initials,
      },
    );
  }
}

String _memberCountKey(String label) => label.trim().toLowerCase();

int? _memberCount(Rule34VideoMember member, String key) => member.counts.entries
    .where((count) => _memberCountKey(count.key) == key)
    .firstOrNull
    ?.value;

NumberFormat _memberCountFormat(BuildContext context) => NumberFormat.compact(
  locale: Localizations.localeOf(context).toString(),
);

class _MemberIdentity extends StatelessWidget {
  const _MemberIdentity({
    required this.member,
    required this.nameKey,
    required this.aboutExpanded,
    required this.onAboutTap,
    required this.follow,
    required this.subscribe,
  });

  final Rule34VideoMember member;
  final Key? nameKey;
  final bool aboutExpanded;
  final VoidCallback onAboutTap;
  final Widget? follow;
  final Widget? subscribe;

  @override
  Widget build(BuildContext context) {
    final theme = Kurumi.themeOf(context);
    final countFormat = _memberCountFormat(context);
    final subscribers = _memberCount(member, 'subscribers');
    final facts = [
      ...member.facts.entries,
      for (final count in member.counts.entries)
        if (!const {
          'videos',
          'subscribers',
        }.contains(_memberCountKey(count.key)))
          MapEntry(count.key, countFormat.format(count.value)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (member.cover case final cover?)
          SizedBox(height: 130, child: Rule34VideoCollectionImage(cover)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final wrapFollow =
                      constraints.maxWidth < 320 ||
                      MediaQuery.textScalerOf(context).scale(14) > 20;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Rule34VideoMemberAvatar(
                            name: member.name,
                            image: member.avatar,
                            radius: 30,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  member.name,
                                  key: nameKey,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                                if (subscribers != null)
                                  Text(
                                    context.t.rule34video.subscriber_count(
                                      n: subscribers,
                                      count: countFormat.format(subscribers),
                                    ),
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (follow case final button? when !wrapFollow) ...[
                            const SizedBox(width: 8),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth * .42,
                              ),
                              child: button,
                            ),
                          ],
                        ],
                      ),
                      if (wrapFollow || subscribe != null)
                        Wrap(
                          spacing: 8,
                          children: [
                            if (wrapFollow && follow != null) follow!,
                            ?subscribe,
                          ],
                        ),
                    ],
                  );
                },
              ),
              if (member.about case final description?
                  when description.isNotEmpty) ...[
                const SizedBox(height: 8),
                SelectableText(description),
              ],
              if (facts.isNotEmpty)
                Semantics(
                  expanded: aboutExpanded,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 48,
                    title: Text(context.t.post.detail.about),
                    trailing: Icon(
                      aboutExpanded ? Icons.expand_less : Icons.expand_more,
                    ),
                    onTap: onAboutTap,
                  ),
                ),
              if (aboutExpanded)
                for (final fact in facts)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            fact.key,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Text(fact.value)),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SubscribeButton extends ConsumerWidget {
  const _SubscribeButton(this.id, {super.key});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watchConfig;
    final account = ref
        .watch(rule34VideoCredentialAccountProvider(profile.id))
        .valueOrNull;
    if (account == null ||
        account == '$id' ||
        !rule34VideoAllowsExplicit(profile.search.filter)) {
      return const SizedBox.shrink();
    }
    final session = ref
        .watch(rule34VideoSessionProvider(profile.id))
        .asData
        ?.value;
    final client = ref.watch(rule34VideoAccountClientProvider(profile.id));
    return _SubscriptionControl(
      key: ValueKey((profile, id, account, session?.generation)),
      profile: profile,
      id: id,
      accountId: account,
      session: session?.accountId == account ? session : null,
      client: session?.accountId == account ? client : null,
    );
  }
}

class _SubscriptionControl extends ConsumerStatefulWidget {
  const _SubscriptionControl({
    required this.profile,
    required this.id,
    required this.accountId,
    required this.session,
    required this.client,
    super.key,
  });
  final BooruConfig profile;
  final int id;
  final String accountId;
  final Rule34VideoSession? session;
  final Rule34VideoAccountClient? client;

  @override
  ConsumerState<_SubscriptionControl> createState() =>
      _SubscriptionControlState();
}

class _SubscriptionControlState extends ConsumerState<_SubscriptionControl> {
  CancelToken? _pending;
  bool? _selected;
  bool? _unconfirmed;
  var _unknown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _update(readOnly: true),
    );
  }

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  Future<void> _update({required bool readOnly}) async {
    if (!mounted || _pending != null) return;
    final profile = widget.profile;
    final id = widget.id;
    final sessionProvider = rule34VideoSessionProvider(profile.id);
    final session = widget.session;
    final client = widget.client;
    final token = CancelToken();
    bool current() =>
        mounted &&
        !token.isCancelled &&
        ref.readConfig == profile &&
        ref.read(booruConfigProvider).contains(profile) &&
        ref
                .read(rule34VideoCredentialAccountProvider(profile.id))
                .valueOrNull ==
            widget.accountId &&
        identical(ref.read(sessionProvider).valueOrNull, session);
    final before = _selected;
    final desired = readOnly || _unknown || before == null ? null : !before;
    setState(() {
      _pending = token;
      if (desired != null) _selected = desired;
    });
    Future<T> request<T>(Future<T> Function() call, {required bool write}) =>
        runWithApiRequestContext(
          ApiRequestContext(
            requestClass: ApiRequestClass.userInitiated,
            replaySafety: write
                ? ApiReplaySafety.mutation
                : ApiReplaySafety.safeRead,
            allowCooldownRetry: false,
            cancelToken: token,
            canStart: current,
          ),
          call,
        );
    void invalidateFeed() => ref
        .read(rule34VideoSubscriptionsRevisionProvider(profile.id).notifier)
        .state++;
    Future<bool> recover() => ref
        .read(sessionProvider.notifier)
        .recover(expected: session, token: token, automatic: () => readOnly);
    Future<void> readState() async {
      final state = await request(
        () => client!.subscriptionState(id, cancelToken: token),
        write: false,
      );
      if (!current()) return;
      if (_unconfirmed case final unconfirmed?) {
        _unknown = state == null;
        if (state == null) return;
        if (state == unconfirmed) invalidateFeed();
        _unconfirmed = null;
      }
      _selected = state;
      _unknown = false;
    }

    try {
      if (client == null) {
        if (!await recover() && current()) _unknown = true;
        return;
      }
      if (desired == null) {
        try {
          await readState();
        } on Rule34VideoSessionExpiredException {
          if (current() && await recover() && current()) await readState();
        }
      } else {
        Future<void> write() => request(
          () => client.setSubscription(id, desired, cancelToken: token),
          write: true,
        );
        try {
          await write();
        } on Rule34VideoSessionExpiredException catch (error) {
          if (!error.beforeMutation ||
              !current() ||
              !await recover() ||
              !current()) {
            rethrow;
          }
          await write();
        }
        if (current()) invalidateFeed();
      }
    } on Rule34VideoAccountMutationRejectedException {
      if (current()) {
        _selected = before;
        _reportError();
      }
    } on Rule34VideoAccountMutationPreparationException {
      if (current()) {
        _selected = before;
        _reportError();
      }
    } catch (error) {
      if (!current()) return;
      _unknown = true;
      if (desired != null) {
        _unconfirmed = desired;
        try {
          if (error is Rule34VideoSessionExpiredException) {
            if (error.beforeMutation) {
              _unconfirmed = null;
              _selected = before;
              _reportError();
              return;
            }
            if (!await recover() || !current()) return;
          }
          await readState();
          if (!current() || !_unknown && _selected == desired) return;
        } catch (_) {
          // A later tap reads the state before issuing another write.
        }
      }
      if (current() && !readOnly) _reportError();
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  void _reportError() => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(context.t.rule34video.subscription_failed),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final text = context.t.rule34video;
    if (_selected == null && !_unknown) return const SizedBox.shrink();
    return OutlinedButton.icon(
      onPressed: _pending == null ? () => _update(readOnly: false) : null,
      style: OutlinedButton.styleFrom(
        shape: followButtonShape,
        minimumSize: const Size(48, 36),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
      ),
      icon: Icon(
        switch ((_unknown, _selected)) {
          (true, _) => Icons.refresh,
          (_, true) => Icons.notifications_active_outlined,
          _ => Icons.notifications_none,
        },
        size: 20,
      ),
      label: Text(
        _unknown
            ? context.t.generic.action.retry
            : _selected!
            ? text.subscribed
            : text.subscribe,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
