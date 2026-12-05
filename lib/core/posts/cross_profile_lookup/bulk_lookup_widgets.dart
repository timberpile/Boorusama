import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../bookmarks/src/providers/bookmark_provider.dart';
import '../../bookmarks/src/types/bookmark.dart';
import '../../local_media/local_media_enrichment_ui.dart';
import '../../navigation/navigation_controller.dart';
import '../../router.dart';
import '../listing/src/types/post_action_snapshot.dart';
import 'bulk_lookup_controller.dart';
import 'bulk_lookup_search.dart';
import 'iqdb_remote_image.dart';
import 'lookup_selector.dart';
import 'types.dart';

bool canStartBulkLookup(PostActionSnapshot snapshot) =>
    (!snapshot.accessRequired || snapshot.access != null) &&
    snapshot.posts
            .where((p) => BookmarkIdentity.tryFromPost(p) != null)
            .length >
        1;

Future<void> startBulkLookup(
  WidgetRef ref,
  PostActionSnapshot snapshot, {
  required VoidCallback onStarted,
}) async {
  final owner = ref.context;
  final ownerRoute = ModalRoute.of(owner);
  final context = Navigator.of(owner, rootNavigator: true).context;
  final container = ProviderScope.containerOf(context, listen: false);
  final navigation = container.read(navigationControllerProvider.notifier);
  final sourceDestination = navigation.binding?.currentDestination;
  final sourceRootRoute = navigation.binding?.rootObserver?.top;
  final router = container.read(routerProvider);
  final sourceLocation = router.routerDelegate.currentConfiguration.uri;
  if (!canStartBulkLookup(snapshot)) return;
  bool alreadyRunning() {
    if (!(container.read(bulkLookupControllerProvider)?.active ?? false)) {
      return false;
    }
    Kurumi.showErrorToast(
      context,
      context.t.post.cross_profile.bulk_already_running,
    );
    return true;
  }

  if (alreadyRunning()) return;
  final library = container.read(bookmarkProvider).valueOrNull;
  final sources = [
    for (final (:post, :config) in snapshot.targets)
      if (BookmarkIdentity.tryFromPost(post) != null)
        (
          post: post,
          config: config,
          access: bulkLocalReference(post) != null
              ? null
              : lookupSourceAccess(ref, post, accessOverride: snapshot.access),
          saved: library?.storedBookmarkForPost(post),
        ),
  ];
  final targets = await selectLookupTargets(
    context,
    container,
    available: (config) => {
      for (final source in sources) ...bulkLookupMethods(source, config),
    },
    bulkCount: sources.length,
    useSourceDefaults: sources.any(
      (source) =>
          source.post.md5.isEmpty && bulkLocalReference(source.post) == null,
    ),
  );
  if (targets == null || !context.mounted) return;
  final needsLocalConsent = sources.any(
    (source) =>
        bulkLocalReference(source.post) != null &&
        targets.any(
          (target) =>
              target.methods.contains(PostLookupMatchKind.exactFile) &&
              bulkLookupMethods(
                source,
                target.profile,
              ).contains(PostLookupMatchKind.exactFile),
        ),
  );
  if (needsLocalConsent &&
      !await authorizeLocalMediaLookup(context, container)) {
    return;
  }
  if (!context.mounted || alreadyRunning()) return;
  final t = context.t.post.cross_profile;
  final now = DateTime.now();
  final formats = MaterialLocalizations.of(context);
  final labels = (
    run: t.bulk_group_name(
      date: formats.formatShortDate(now),
      time: formats.formatTimeOfDay(
        TimeOfDay.fromDateTime(now),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      ),
    ),
    matches: t.bulk_matches,
    noMatches: t.bulk_no_matches,
    unresolved: t.bulk_unresolved,
    unprocessed: t.bulk_unprocessed,
    methods: {
      for (final method in PostLookupMatchKind.values)
        method: lookupMethodLabel(context, method),
    },
  );
  Kurumi.showSuccessToast(context, t.bulk_starting);
  final groupId = await container
      .read(bulkLookupControllerProvider.notifier)
      .start(
        sources: sources,
        targets: targets,
        labels: labels,
      );
  if (!context.mounted) return;
  if (groupId == null) {
    final progress = container.read(bulkLookupControllerProvider);
    if (progress != null) {
      Kurumi.showErrorToast(context, _status(context, progress));
    }
    return;
  }
  if (owner.mounted &&
      (ownerRoute?.isCurrent ?? true) &&
      navigation.binding?.currentDestination == sourceDestination &&
      identical(navigation.binding?.rootObserver?.top, sourceRootRoute) &&
      router.routerDelegate.currentConfiguration.uri == sourceLocation) {
    onStarted();
    await navigation.openBookmarkGroup(groupId);
  }
}

class BulkLookupNavigationEntry extends ConsumerWidget {
  const BulkLookupNavigationEntry({
    required this.enabled,
    required this.onOpen,
    super.key,
  });

  final bool enabled;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(bulkLookupControllerProvider);
    if (progress == null) return const SizedBox.shrink();
    return ListTile(
      key: const Key('bulk-lookup-navigation'),
      leading: const Icon(Icons.travel_explore),
      title: Text(context.t.post.cross_profile.bulk_title),
      subtitle: Text(_status(context, progress)),
      enabled: enabled,
      onTap: () {
        final navigator = Navigator.of(context, rootNavigator: true);
        final container = ProviderScope.containerOf(
          navigator.context,
          listen: false,
        );
        onOpen();
        unawaited(
          showDialog<String>(
            context: navigator.context,
            builder: (_) => const _BulkLookupDialog(),
          ).then((groupId) async {
            if (groupId == null || !navigator.mounted) return;
            await container
                .read(navigationControllerProvider.notifier)
                .openBookmarkGroup(groupId);
          }),
        );
      },
    );
  }
}

class _BulkLookupDialog extends ConsumerWidget {
  const _BulkLookupDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(bulkLookupControllerProvider);
    if (progress == null) return const SizedBox.shrink();
    final groupId = progress.groupId;
    final hasGroup =
        groupId != null &&
        ref.watch(
          bookmarkProvider.select(
            (state) =>
                state.valueOrNull?.groupsById.containsKey(groupId) ?? false,
          ),
        );
    return KurumiDialog(
      width: 480,
      screenInset: 16,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(progress.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            _BulkProgress(progress: progress),
            if (hasGroup)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => Navigator.pop(context, groupId),
                  child: Text(context.t.post.cross_profile.bulk_open_results),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class BulkLookupGroupProgress extends ConsumerWidget {
  const BulkLookupGroupProgress({required this.groupId, super.key});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(
      bulkLookupControllerProvider.select(
        (progress) => progress?.groupId == groupId ? progress : null,
      ),
    );
    if (progress == null) return const SizedBox.shrink();
    return Padding(
      key: const Key('bulk-lookup-group-progress'),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
      child: _BulkProgress(progress: progress),
    );
  }
}

class _BulkProgress extends ConsumerWidget {
  const _BulkProgress({required this.progress});

  final BulkLookupProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.post.cross_profile;
    final checked = t.bulk_progress(
      checked: progress.checked,
      total: progress.total,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (progress.active)
          LinearProgressIndicator(
            value: progress.phase == BulkLookupPhase.starting
                ? null
                : progress.checked / progress.total,
            semanticsLabel: checked,
          ),
        Text(_status(context, progress)),
        if (progress.phase != BulkLookupPhase.running) Text(checked),
        Text(
          t.bulk_counts(
            matched: progress.matched,
            unmatched: progress.unmatched,
            unresolved: progress.unresolved,
          ),
        ),
        if (progress.partial != 0)
          Text(t.bulk_partial(count: progress.partial)),
        if (progress.phase == BulkLookupPhase.running ||
            progress.phase == BulkLookupPhase.starting)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: ref.read(bulkLookupControllerProvider.notifier).cancel,
              child: Text(context.t.generic.action.cancel),
            ),
          ),
      ],
    );
  }
}

String _status(BuildContext context, BulkLookupProgress progress) {
  final t = context.t.post.cross_profile;
  return switch (progress.phase) {
    BulkLookupPhase.starting => t.bulk_starting,
    BulkLookupPhase.running => t.bulk_progress(
      checked: progress.checked,
      total: progress.total,
    ),
    BulkLookupPhase.cancelling => t.bulk_cancelling,
    BulkLookupPhase.completed => t.bulk_completed,
    BulkLookupPhase.cancelled => t.bulk_cancelled,
    BulkLookupPhase.destinationChanged => t.bulk_destination_changed,
    BulkLookupPhase.failed => t.bulk_failed,
  };
}
