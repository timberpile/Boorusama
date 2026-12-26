import '../../../../blacklists/session.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../blacklists/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../configs/manage/providers.dart';
import '../../../../content/anonymous_access_provider.dart';
import '../../../../content/content_access.dart';
import '../../../../content/content_access_provider.dart';
import '../../../post/types.dart';
import '../types/viewer_entry.dart';

/// A binding selects an actor, not the globally selected Browse profile.
final viewerSourceAccessProvider = Provider.autoDispose
    .family<ContentAccessContext?, ViewerSourceBinding>(
      (ref, binding) {
        if (binding.publicOrigin case final origin?) {
          final source = ref
              .watch(anonymousSourcePolicyProvider)
              .forNamespace(
                origin.booruType,
                origin.sourceHost,
              );
          return source == null
              ? null
              : ref.watch(anonymousContentAccessProvider(source));
        }
        final profile = binding.resolve(ref.watch(booruConfigProvider));
        if (profile == null) return null;
        final access = ref.watch(contentProfileAccessProvider(profile.id));
        return access?.config?.auth == profile.auth ? access : null;
      },
      dependencies: [
        booruConfigProvider,
        contentProfileAccessProvider,
        anonymousSourcePolicyProvider,
        anonymousContentAccessProvider,
      ],
    );

ViewerSourceBinding? bindViewerOrigin(
  WidgetRef ref,
  PostOrigin origin, {
  int? bookmarkId,
}) {
  final profiles = ref.read(booruConfigProvider);
  final resolution = const PostOriginResolver().resolve(
    origin,
    profiles,
  );
  return switch (resolution) {
    ResolvedPostOrigin(:final config) => ViewerSourceBinding(
      config,
      bookmarkId: bookmarkId,
    ),
    AmbiguousPostOrigin() => null,
    MissingPostOrigin() =>
      ref
                  .read(anonymousSourcePolicyProvider)
                  .forNamespace(origin.booruType, origin.sourceHost) ==
              null
          ? null
          : ViewerSourceBinding.publicRead(origin, bookmarkId: bookmarkId),
  };
}

/// A saved Post can become hidden while its route snapshot is still open.
/// Evaluate the exact occurrence's display choice, never a sibling Group's.
final savedViewerPostVisibleProvider = Provider.autoDispose
    .family<bool?, PostViewerEntry>(
      (ref, entry) {
        final binding = entry.source;
        if (binding == null || !binding.requiresPostVisibility) return true;
        final access = ref.watch(viewerSourceAccessProvider(binding));
        if (access == null) {
          // A reader loses its access key during a policy refresh. Keep the
          // occurrence selected, without publishing any content until ready.
          if (binding.publicOrigin case final origin?) {
            final source = ref
                .watch(anonymousSourcePolicyProvider)
                .forNamespace(
                  origin.booruType,
                  origin.sourceHost,
                );
            return source != null &&
                    ref.watch(globalBlacklistedTagsProvider).isLoading
                ? null
                : false;
          }
          final profile = binding.resolve(ref.watch(booruConfigProvider));
          return profile != null &&
                  ref
                      .watch(contentEffectivePolicyProvider(profile.id))
                      .isLoading
              ? null
              : false;
        }
        if (!(binding.occurrenceCurrent?.call(access.key) ?? true)) {
          return false;
        }
        final post = entry.post;
        final session = ref.watch(blacklistSessionProvider);
        final disabled =
            binding.displayExceptions?.call(access.key, post) ??
            session[access.key]?.forPost(access.key, post) ??
            const <String>{};
        if (binding.displayChanges != null) {
          final changes = binding.displayChanges!;
          changes.addListener(ref.invalidateSelf);
          ref.onDispose(() => changes.removeListener(ref.invalidateSelf));
        }
        return ref
            .watch(
              contentDisplayVisibilityProvider((
                access: access.key,
                post: post,
                disabled: disabled,
              )),
            )
            .asData
            ?.value;
      },
      dependencies: [
        viewerSourceAccessProvider,
        booruConfigProvider,
        contentEffectivePolicyProvider,
        anonymousSourcePolicyProvider,
        globalBlacklistedTagsProvider,
        contentDisplayVisibilityProvider,
      ],
    );
