import '../posts/details/src/types/viewer_entry.dart';
import '../content/content_media_access.dart';
import '../posts/details/src/providers/viewer_source_access_provider.dart';
import '../posts/details_pageview/src/viewer_overlay_icon_button.dart';
import '../boorus/booru/types.dart';
import '../configs/config/types.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../content/content_access.dart';
import '../content/content_access_provider.dart';
import '../content/media_access_placeholder.dart';
import '../posts/cross_profile_lookup/src/data/post_lookup_visibility.dart';
import '../posts/filter/types.dart';
import '../posts/listing/src/widgets/blacklist_controls.dart';
import '../posts/post/types.dart';
import 'providers.dart';
import 'session.dart';

class ViewerRules {
  ViewerRules(
    this.counts,
    this.locked,
    this.exceptions,
    this.matches,
    this.hiddenCount,
    this.hasPersonalHidden,
  );
  final Set<String> matches;
  final int hiddenCount;
  final bool hasPersonalHidden;
  final Map<String, int> counts;
  final Set<String> locked;
  final DisplayExceptions exceptions;

  // The list includes siblings, but disclosure applies only to this post.
  bool get canReveal =>
      !matches.any(locked.contains) &&
      matches.any((rule) => !exceptions.paused.contains(rule));

  static ViewerRules? read(
    T Function<T>(ProviderListenable<T>) watch,
    ContentAccessKey key,
    Iterable<Post> posts, {
    Post? selected,
  }) {
    final config = watch(contentAccessContextProvider(key))?.config;
    if (config == null || !(config.anonymousReadScope?.isCurrent ?? true)) {
      return null;
    }
    final entries = key.profileId == null
        ? watch(globalBlacklistedTagsProvider).whenData(
            (rows) => {
              for (final row in rows)
                BlacklistedTagEntry(
                  tag: row.name,
                  source: BlacklistSource.global,
                ),
            },
          )
        : watch(blacklistTagEntriesProvider(config.filter));
    if (entries.isLoading || entries.asData == null) return null;
    final rules = key.profileId == null
        ? entries.requireValue.map((e) => e.tag).toSet()
        : watch(contentEffectiveBlacklistProvider(config.id)).asData?.value;
    if (rules == null) return null;
    final exceptions =
        watch(blacklistSessionProvider)[key] ?? const DisplayExceptions();
    final counts = <String, int>{};
    final locked = <String>{};
    final keys = rules.map(blacklistRuleKey).toSet();
    final mandatory = effectiveBlacklistTags(keys, entries.requireValue, keys);
    final matches = <String>{};
    final patterns = {
      for (final rule in keys)
        rule: rule.split(' ').map(TagExpression.parse).toList(),
    };
    final hits = <String, Set<int>>{};
    if (keys.isNotEmpty) {
      for (final post in posts) {
        if (!DisplayExceptions.belongsTo(key, post) ||
            !isExactLookupPostVisible(post, config, const {})) {
          continue;
        }
        final data = post.extractTagFilterData();
        for (final rule in keys) {
          final pattern = key.engine == BooruType.rule34video
              ? rule34VideoPattern(rule, data.tags)
              : patterns[rule]!;
          if (!checkIfTagsContainsTagExpression(data, pattern)) continue;
          (hits[rule] ??= {}).add(post.id);
          if (selected == null || post.id == selected.id) matches.add(rule);
        }
      }
    }
    for (final rule in keys) {
      final count = hits[rule]?.length ?? 0;
      if (count == 0 && !exceptions.paused.contains(rule)) continue;
      counts[rule] = count;
      if (mandatory.contains(rule)) locked.add(rule);
    }
    final hidden = <int>{
      for (final rule in counts.keys)
        for (final id in hits[rule] ?? const <int>{})
          if (locked.contains(rule) ||
              (!exceptions.paused.contains(rule) &&
                  !(exceptions.posts[id]?.contains(rule) ?? false)))
            id,
    };
    final denied = {for (final rule in locked) ...?hits[rule]};
    return ViewerRules(
      counts,
      locked,
      exceptions,
      matches,
      hidden.length,
      hidden.any((id) => !denied.contains(id)),
    );
  }
}

class ViewerBlacklist extends ConsumerWidget {
  const ViewerBlacklist({
    required this.access,
    required this.posts,
    this.selected,
    this.hidden = false,
    super.key,
  });
  final ContentAccessKey access;
  final List<Post> posts;
  final Post? selected;
  final bool hidden;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ViewerRules.read(
      ref.watch,
      access,
      posts,
      selected: selected,
    );
    final post = selected;
    final labels = context.t.blacklisted_tags;
    if (!hidden) {
      if (rules == null || rules.counts.isEmpty) return const SizedBox.shrink();
      final n = rules.hiddenCount;
      final label = n == 0
          ? '${labels.post_rules}, ${labels.temporary_exceptions}'
          : '${labels.blacklisted_header_title}: $n';
      return Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: ViewerOverlayIconButton(
          key: const ValueKey('viewer-blacklist-button'),
          semanticLabel: label,
          onPressed: () => showViewerRules(context, ref, access, posts),
          icon: ExcludeSemantics(
            child: Badge(
              // Use the same Material badge metrics as the rule chips.
              padding: n == 0 ? EdgeInsets.zero : null,
              backgroundColor: Theme.of(context).colorScheme.primary,
              textColor: Theme.of(context).colorScheme.onPrimary,
              label: n == 0
                  ? Icon(
                      Icons.pause,
                      size: BadgeTheme.of(context).largeSize ?? 16,
                      color: Theme.of(context).colorScheme.onPrimary,
                      shadows: const [],
                    )
                  : Text(
                      '$n',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
              child: const Icon(Symbols.visibility_off),
            ),
          ),
        ),
      );
    }
    final count = rules?.matches.length ?? 0;
    if (rules == null ||
        count == 0 ||
        (post == null && !rules.hasPersonalHidden)) {
      return const MediaAccessPlaceholder();
    }
    final session = ref.read(blacklistSessionProvider.notifier);
    final actions = <Widget>[
      if (rules.counts.isNotEmpty &&
          (rules.locked.length < rules.counts.length || post == null))
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onSurface,
          ),
          onPressed: () => showViewerRules(context, ref, access, posts),
          child: Text(count == 0 ? labels.rules : '${labels.rules} ($count)'),
        ),
      if (post != null && rules.canReveal)
        FilledButton(
          onPressed: () => session.show(access, post, rules.matches),
          child: Text(labels.show_post),
        ),
    ];
    final buttons = Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      children: actions,
    );
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Symbols.visibility_off, size: 44),
            const SizedBox(height: 12),
            Text(
              post == null ? labels.all_hidden : labels.media_hidden,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (actions.isNotEmpty) ...[const SizedBox(height: 20), buttons],
          ],
        ),
      ),
    );
  }
}

Future<void> showViewerRules(
  BuildContext context,
  WidgetRef ref,
  ContentAccessKey access,
  List<Post> posts,
) {
  final session = ref.read(blacklistSessionProvider.notifier);
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        final current = ViewerRules.read(ref.watch, access, posts);
        if (current == null) return const SizedBox.shrink();
        final paused = current.exceptions.paused;
        return SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: BlacklistControls(
                axis: Axis.horizontal,
                lockedTags: current.locked,
                canReset: ref.watch(blacklistSessionProvider).isNotEmpty,
                hiddenTags: [
                  for (final e in current.counts.entries)
                    (
                      name: e.key,
                      count: e.value,
                      active: !paused.contains(e.key),
                    ),
                ],
                onChanged: (rule, active) =>
                    session.pause(access, [rule], !active),
                onDisableAll: () => session.pause(
                  access,
                  current.counts.keys.where(
                    (tag) => !current.locked.contains(tag),
                  ),
                  true,
                ),
                onEnableAll: session.reset,
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Only readers with live exceptions need a control on a visible standalone post.
ContentAccessKey? viewerPostAccess(
  WidgetRef ref,
  Post post, {
  ViewerSourceBinding? source,
}) {
  final session = ref.watch(blacklistSessionProvider);
  if (session.isEmpty) return null;
  var key = source == null
      ? ref.watch(currentContentAccessKeyProvider)
      : ref.watch(viewerSourceAccessProvider(source))?.key;
  if (source == null &&
      key == null &&
      !ref.watch(contentAccessRequiredProvider)) {
    final binding = bindViewerOrigin(ref, post.origin);
    if (binding != null) {
      key = ref.watch(viewerSourceAccessProvider(binding))?.key;
    }
  }
  if (key == null ||
      !session.containsKey(key) ||
      !DisplayExceptions.belongsTo(key, post)) {
    return null;
  }
  return key;
}
