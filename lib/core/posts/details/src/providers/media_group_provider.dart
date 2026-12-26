import '../../../cross_profile_lookup/src/data/post_lookup_visibility.dart';
import '../../../../content/content_access_provider.dart';
import '../../../../blacklists/session.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../boorus/booru/types.dart';
import '../../../../blacklists/providers.dart';

import '../../../../content/groups/group_capability.dart';
import '../../../../content/groups/group_members_provider.dart';
import '../../../../content/groups/group_source_provider.dart';
import '../../../../content/types.dart';
import '../../../../settings/providers.dart';
import '../../../listing/types.dart';
import '../../../post/types.dart';
import '../types/viewer_entry.dart';
import 'viewer_source_access_provider.dart';
import 'group_reading_provider.dart';

/// One occurrence's observers share the engine's source and envelope. Loading
/// or losing its actor deliberately exposes no previous actionable Page.
final mediaGroupProvider = Provider.autoDispose
    .family<MediaGroupState, GroupViewerEntry>(
      (ref, entry) {
        final binding = entry.source;
        final access = binding == null
            ? null
            : ref.watch(viewerSourceAccessProvider(binding));
        if (access == null || !access.accepts(entry.contentReference)) {
          return const MediaGroupState(failed: true);
        }
        final source = ref.watch(contentGroupSourceStateProvider(access.key));
        if (source.isLoading || source.hasError) {
          return MediaGroupState(access: access, failed: source.hasError);
        }
        final reading = ref.watch(groupReadingProvider(entry));
        if (reading.initializing) return MediaGroupState(access: access);
        final metadata = GroupMetadataKey(
          reference: entry.contentReference,
          access: access.key,
        );
        final listing = ref.watch(
          listingSettingsForAccessProvider(access.key),
        );
        final details = ref.watch(groupDetailsProvider(metadata));
        // The indexed Timeline owns its page stride. Opening a member will
        // start the continuous Single prefix using the applied order.
        final indexed =
            listing.pageMode == PageMode.paginated &&
            (entry.contentReference.engine == BooruType.danbooru ||
                entry.contentReference.engine == BooruType.szurubooru);
        final key = indexed && reading.layout == GroupLayout.memberGrid
            ? null
            : GroupLoadKey(
                reference: entry.contentReference,
                access: access.key,
                orderKey: reading.orderKey,
                requestedLimit: listing.postsPerPage,
              );
        final members = key == null
            ? null
            : ref.watch(groupMembersProvider(key));
        var snapshot = members?.asData?.value;
        List<Post>? indexedPosts;
        if (snapshot != null) {
          final policy = memberPolicy(ref.watch, access.key);
          if (policy.isLoading || policy.asData == null) {
            return MediaGroupState(access: access, failed: policy.hasError);
          }
          final raw = snapshot;
          if (indexed) {
            final known = ref
                .read(groupReadingProvider(entry).notifier)
                .indexedRules(
                  source.requireValue,
                  ref.read(groupRefreshRevisionProvider(metadata)),
                );
            known.observe(source.requireValue, raw.members, raw.resolved);
            indexedPosts = known.posts.toList(growable: false);
          }
          final config = access.config!;
          snapshot = projectGroupMembers(
            raw,
            config,
            displayRulesFor(ref.watch, config, policy.requireValue),
            selected: reading.layout == GroupLayout.mediaPager
                ? reading.checkpoint.memberKey
                : null,
          );
        }
        return MediaGroupState(
          access: access,
          loadKey: key,
          details: details.isLoading || details.hasError
              ? null
              : details.valueOrNull,
          members: snapshot,
          rawMembers: members?.asData?.value,
          indexedPosts: indexedPosts,
          failed: details.hasError || (members?.hasError ?? false),
        );
      },
      dependencies: [
        contentEffectiveBlacklistProvider,
        globalBlacklistedTagsProvider,
        blacklistTagEntriesProvider,
        contentProfileAccessProvider,
        contentAccessContextProvider,
        viewerSourceAccessProvider,
        groupReadingProvider,
        listingSettingsForAccessProvider,
        contentGroupSourceStateProvider,
        groupDetailsProvider,
        groupMembersProvider,
      ],
    );

class MediaGroupState {
  const MediaGroupState({
    this.access,
    this.loadKey,
    this.details,
    this.members,
    this.rawMembers,
    this.indexedPosts,
    this.failed = false,
  });
  final ContentAccessContext? access;
  final GroupLoadKey? loadKey;
  final ContentGroupDetails? details;
  final GroupMembersState? members;
  final GroupMembersState? rawMembers;
  final List<Post>? indexedPosts;
  List<Post> get rulePosts => incomplete && indexedPosts != null
      ? indexedPosts!
      : [
          for (final member in rawMembers?.members ?? const <GroupMember>[])
            if (member.availability == MemberAvailability.available)
              if (rawMembers?.resolved[member.reference.identity]
                  case PostContentEntry(:final post))
                if (isExactLookupPostVisible(post, access!.config!, const {}))
                  post,
        ];

  bool get incomplete {
    final raw = rawMembers;
    return failed ||
        raw == null ||
        !raw.firstPageLoaded ||
        raw.incompleteManifest ||
        raw.next != null ||
        raw.nextPageError != null ||
        raw.members.any(
          (m) =>
              m.availability == MemberAvailability.unknown ||
              m.availability == MemberAvailability.available &&
                  raw.resolved[m.reference.identity] is! PostContentEntry,
        ) ||
        (raw.sourceTotal ?? 0) > raw.members.length;
  }

  bool get filteredEmpty =>
      !failed &&
      !incomplete &&
      members != null &&
      members!.members.isEmpty &&
      rulePosts.isNotEmpty;
  final bool failed;

  Post? postAt(int index) {
    if (failed || details == null) return null;
    final member = members?.members.elementAtOrNull(index);
    if (member == null || member.availability != MemberAvailability.available) {
      return null;
    }
    return switch (members?.resolved[member.reference.identity]) {
      PostContentEntry(:final post) => post,
      _ => null,
    };
  }
}
