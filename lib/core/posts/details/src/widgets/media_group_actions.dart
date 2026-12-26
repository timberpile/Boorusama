import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../../../../foundation/loggers.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../configs/config/types.dart';
import '../../../../content/content_access_provider.dart';
import '../../../../content/groups/group_members_provider.dart';
import '../../../../content/groups/group_source_provider.dart';
import '../../../../content/groups/group_capability.dart';
import '../../../../content/types.dart';
import '../../../../downloads/downloader/providers.dart';
import '../../../../navigation/destination_activity.dart';
import '../../../../widgets/adaptive_button_row.dart';
import '../../../../widgets/booru_menu_button_row.dart';
import '../../../cross_profile_lookup/page.dart';
import '../../../details_parts/src/toolbars/simple_post_action_toolbar.dart';
import '../../../links/share_group_link_button.dart';
import '../../../post/types.dart';
import '../providers/media_group_provider.dart';
import '../providers/viewer_source_access_provider.dart';
import '../types/viewer_entry.dart';
import '../types/inherited_post.dart';
import 'group_bookmark_button.dart';

/// Composes Work actions with the selected Page's toolbar.
class MediaGroupActions extends ConsumerStatefulWidget {
  const MediaGroupActions({
    required this.entry,
    required this.child,
    super.key,
  });
  final GroupViewerEntry entry;
  final Widget child;
  @override
  ConsumerState<MediaGroupActions> createState() => _MediaGroupActionsState();
}

class _MediaGroupActionsState extends ConsumerState<MediaGroupActions> {
  MediaGroupState? _retainedState;

  @override
  void didUpdateWidget(MediaGroupActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.contentReference != widget.entry.contentReference ||
        oldWidget.entry.source?.config != widget.entry.source?.config) {
      _retainedState = null;
    }
  }

  var _downloading = false;
  var _cancel = false;
  var _queued = 0;
  var _total = 0;
  var _incomplete = false;

  bool _current(ContentAccessContext access) =>
      mounted &&
      NavigationActivity.of(context) &&
      identical(
        ref.read(contentAccessContextProvider(access.key)),
        access,
      );

  Future<bool> _download(Post post, ContentAccessContext access) async {
    bool allowed() =>
        _current(access) &&
        !_cancel &&
        (ref
                .read(
                  contentPostVisibilityProvider((
                    access: access.key,
                    post: post,
                  )),
                )
                .asData
                ?.value ??
            false);
    if (!allowed()) return false;
    final config = access.config!;
    final params = ref.read(
      sourceDownloadNotifierParamsProvider((config.auth, config.download)),
    );
    try {
      return await ref
              .read(downloadNotifierProvider(params).notifier)
              .download(
                post,
                isCurrent: allowed,
              ) !=
          null;
    } catch (error, stack) {
      ref
          .read(loggerProvider)
          .handledError(
            'Media',
            'work_page_download',
            error: error,
            stackTrace: stack,
            outcome: 'not_queued',
          );
      return false;
    }
  }

  Future<void> _downloadAll(MediaGroupState captured) async {
    final access = captured.access;
    final key = captured.loadKey;
    if (_downloading || access == null || key == null || !_current(access)) {
      return;
    }
    setState(() {
      _downloading = true;
      _cancel = false;
      _queued = 0;
      _total = 0;
      _incomplete = false;
    });
    try {
      var state = captured.members;
      var batches = 0;
      while (state?.next != null &&
          state!.members.length < 5000 &&
          batches++ < 128 &&
          !_cancel &&
          _current(access)) {
        await ref.read(groupMembersProvider(key).notifier).loadNext();
        final next = ref.read(groupMembersProvider(key)).valueOrNull;
        if (next == null ||
            next.nextPageError != null ||
            next.members.length <= state.members.length) {
          break;
        }
        state = next;
      }
      if (!_current(access) || _cancel || state == null) return;
      final posts = <Post>[
        for (final member in state.members.take(5000))
          if (member.availability == MemberAvailability.available)
            if (state.resolved[member.reference.identity] case PostContentEntry(
              :final post,
            ))
              post,
      ];
      setState(() {
        _total = state!.sourceTotal ?? state.members.length;
        _incomplete =
            posts.length != _total ||
            state.next != null ||
            state.nextPageError != null;
      });
      for (final post in posts) {
        if (_cancel || !_current(access)) break;
        final queued = await _download(post, access);
        if (!mounted) return;
        setState(() {
          if (queued) {
            _queued++;
          } else {
            _incomplete = true;
          }
        });
      }
    } catch (error, stack) {
      if (!mounted) return;
      ref
          .read(loggerProvider)
          .handledError(
            'Media',
            'work_download_all',
            error: error,
            stackTrace: stack,
            outcome: 'incomplete',
          );
      setState(() => _incomplete = true);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  void dispose() {
    _cancel = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Navigation activity controls actions, not the identity of this subtree.
    // Dropping the scope for a dialog disposed its chooser owner; dropping it
    // for a neighbor substituted the current Page's Bookmark status for Work.
    final MediaGroupState state;
    final active = NavigationActivity.of(context);
    if (active) {
      state = ref.watch(mediaGroupProvider(widget.entry));
      _retainedState = state;
    } else {
      // Covered routes and offscreen neighbors keep Work identity without
      // subscribing to metadata/member providers and starting hidden loads.
      final binding = widget.entry.source;
      final resolved = binding == null
          ? null
          : ref.watch(viewerSourceAccessProvider(binding));
      final access =
          resolved != null && resolved.accepts(widget.entry.contentReference)
          ? resolved
          : null;
      final retained = _retainedState;
      final current =
          access != null &&
          (retained?.access?.hasSameAuthorization(access) ?? false);
      state = MediaGroupState(
        access: access,
        details: current ? retained?.details : widget.entry.storedDetails,
        members: current ? retained?.members : null,
        rawMembers: current ? retained?.rawMembers : null,
      );
    }
    final presentation = ref
        .watch(
          booruGroupCapabilityProvider(widget.entry.contentReference.engine),
        )
        ?.presentation;
    final bookmarks = presentation is BooruMediaGroupBookmarkPresentation
        ? presentation as BooruMediaGroupBookmarkPresentation?
        : null;
    final access = state.access;
    final entry = widget.entry;
    // Use the entry only until the source responds. A fresh unknown total
    // supersedes a saved single, even if only one Page has resolved so far.
    final declaredCount = state.details == null && state.members == null
        ? entry.storedDetails?.summary.memberCount ?? entry.summary.memberCount
        : state.details?.summary.memberCount ?? state.members?.sourceTotal;
    final workOnly =
        entry.contentReference.engine == BooruType.pixiv && declaredCount == 1;
    final favoritePresentation = switch (presentation) {
      final BooruMediaGroupFavoritePresentation value => value,
      _ => null,
    };
    final page = InheritedPost.maybeOf<Post>(context);
    final bookmarkData = access == null
        ? null
        : GroupBookmarkPresentationData(
            access: access,
            summary: state.details?.summary ?? widget.entry.summary,
            details: state.details ?? widget.entry.storedDetails,
            page: page,
          );
    // A personal rule must not turn a visible sibling into the saved cover.
    // Use only the already-loaded, source-ordered metadata for the draft.
    final raw = state.rawMembers;
    final strings = context.t.content_viewer;
    final download = _downloading
        ? () => setState(() => _cancel = true)
        : access?.key.profileId == null || state.members == null || state.failed
        ? null
        : () => _downloadAll(state);
    return PostActionToolbarScope(
      buildGroupFavoriteActions:
          access == null || favoritePresentation == null || state.failed
          ? null
          : (builder) => favoritePresentation.buildFavoriteActions(
              access,
              state.details?.summary ?? entry.summary,
              detailsVerified: active && state.details != null,
              isCurrent: () =>
                  _current(access) &&
                  identical(widget.entry, entry) &&
                  !ref.read(mediaGroupProvider(entry)).failed,
              builder: builder,
            ),
      bookmarkButton: workOnly
          ? null
          : GroupScopedBookmarkButton(
              entry: entry,
              wholeGroup: false,
              metadata: bookmarkData,
              post: page,
            ),
      groupBookmarkButton: GroupScopedBookmarkButton(
        entry: widget.entry,
        wholeGroup: true,
        metadata: bookmarkData,
        cachedMembers: [
          if (raw != null && !state.failed && state.details != null) ...[
            for (final member in raw.members.take(40))
              if (member.availability == MemberAvailability.available)
                if (raw.resolved[member.reference.identity]
                    case PostContentEntry(:final post))
                  post,
          ] else ...[
            for (var i = 0; i < (state.members?.members.length ?? 0); i++)
              ?state.postAt(i),
          ],
        ],
      ),
      additionalButtons: [
        if (active &&
            access != null &&
            page == null &&
            state.details != null &&
            canFindPixivWorkOnOtherProfiles(
              ref,
              entry.contentReference,
              access,
            ))
          ButtonData(
            title: context.t.post.cross_profile.action,
            icon: const Icon(Icons.travel_explore),
            widget: const SizedBox.shrink(),
            onTap: () => findPixivWorkOnOtherProfiles(
              ref,
              entry.contentReference,
              access,
            ),
            placement: ButtonPlacement.menuOnly,
          ),
        if (bookmarks != null && bookmarkData != null)
          ...bookmarks.buildBookmarkMenuButtons(context, bookmarkData),
        if (entry.contentReference.sourceKey.startsWith('work:') ||
            entry.contentReference.sourceKey.startsWith('gallery:'))
          ButtonData(
            title: _downloading
                ? strings.download_progress(queued: _queued, total: _total)
                : _incomplete
                ? strings.download_incomplete
                : strings.download_all,
            icon: Icon(
              _downloading
                  ? Icons.cancel_outlined
                  : Icons.download_for_offline_outlined,
            ),
            widget: const SizedBox.shrink(),
            onTap: download,
            enabled: download != null,
            placement: ButtonPlacement.menuOnly,
          ),
      ],
      child: widget.child,
    );
  }
}

/// Summary-only actions use the existing row without inventing a current Post.
class MediaGroupSummaryActions extends StatelessWidget {
  const MediaGroupSummaryActions({super.key});

  @override
  Widget build(BuildContext context) {
    final actions = PostActionToolbarScope.maybeOf(context);
    if (actions == null) return const SliverToBoxAdapter();
    Widget buildRow(BuildContext context, List<ButtonData> favorites) =>
        BooruMenuButtonRow(
          buttonWidth: 48,
          buttons: [
            ...favorites,
            if (actions.bookmarkButton case final bookmark?)
              ButtonData(
                required: true,
                widget: bookmark,
                title: context.t.post.action.bookmark,
                icon: const Icon(Icons.bookmark_border),
              ),
            if (actions.groupBookmarkButton case final groupButton?)
              ButtonData(
                required: true,
                widget: groupButton,
                title: context.t.content_viewer.bookmark_group,
                icon: const Icon(Icons.bookmark_border),
              ),
            ButtonData(
              required: true,
              widget: const GroupLinkShareButton(),
              title: context.t.post.action.share,
              icon: const Icon(Icons.share),
            ),
            ...actions.additionalButtons,
          ],
        );
    return SliverToBoxAdapter(
      child:
          actions.buildGroupFavoriteActions?.call(buildRow) ??
          buildRow(context, const []),
    );
  }
}
