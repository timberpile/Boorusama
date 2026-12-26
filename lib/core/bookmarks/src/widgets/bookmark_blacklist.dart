import '../../../blacklists/session.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:async';

import 'package:kurumi/material.dart';

import '../../../boorus/booru/types.dart';
import '../../../configs/config/types.dart';
import '../../../blacklists/providers.dart';
import '../../../content/content_access.dart';
import '../../../content/content_access_provider.dart';
import '../../../posts/filter/types.dart';
import '../../../posts/listing/src/widgets/blacklist_controls.dart';
import '../../../posts/post/types.dart';
import '../providers/bookmark_read_access.dart';

typedef BookmarkRule = ({
  BookmarkReaderRequest reader,
  String tag,
});

/// Compute matches against saved facts only. A Group card is not a Post and
/// its reported member total cannot establish a blacklist match.
class BookmarkBlacklist {
  final _keys = <BookmarkReaderRequest, ContentAccessKey>{};
  final _pending = <BookmarkReaderRequest>{};

  bool readerMounted(BookmarkReaderRequest target) => _pending.remove(target);

  var _operation = 0;
  late BlacklistSession _store;
  late Map<ContentAccessKey, DisplayExceptions> _session;
  final _counted = <(BookmarkRule, int)>{};
  final _hidden = <(BookmarkReaderRequest, int)>{};
  bool _paused(BookmarkRule rule) =>
      _session[_keys[rule.reader]]?.paused.contains(rule.tag) ?? false;

  final _matches = Map<Post, Set<BookmarkRule>>.identity();
  final _locked = <(BookmarkReaderRequest, String)>{};
  final _restricted = Set<Post>.identity();
  final counts = <BookmarkRule, int>{};
  var hidden = 0;

  void watch(WidgetRef ref, Iterable<Post> posts) {
    _session = ref.watch(blacklistSessionProvider);
    _store = ref.read(blacklistSessionProvider.notifier);
    _pending.clear();
    _matches.clear();
    final profiles = ref.watch(bookmarkReadProfilesProvider);
    _restricted.clear();
    _locked.clear();
    final rules = <BookmarkReaderRequest, Iterable<BlacklistedTagEntry>>{};
    final patterns = <String, List<TagExpression>>{};
    for (final post in posts) {
      final target = BookmarkReaderRequest(post.origin);
      final entries = rules.putIfAbsent(target, () {
        final selected = selectBookmarkReadProfile(target, profiles);
        // Do not start a current-user request just to count an offscreen site.
        // Its local/profile rules already apply. A mounted cell resolves its
        // reader through the normal path before displaying any media.
        final cold =
            selected != null &&
            !ref.exists(contentProfileAccessProvider(selected.id)) &&
            !ref.exists(blacklistedTagsNotifierProvider(selected.filter));
        if (cold) _pending.add(target);
        final reader = cold
            ? null
            : ref.watch(bookmarkReadAccessProvider(target));
        _keys.remove(target);
        if (reader != null) _keys[target] = reader.key;
        final profile = reader?.key.profileId;
        if (profile == null) {
          final rows = ref.watch(globalBlacklistedTagsProvider).asData?.value;
          return combineBlacklistEntries({
            if (rows != null)
              for (final row in rows)
                BlacklistedTagEntry(
                  tag: row.name,
                  source: BlacklistSource.global,
                ),
          }, selected?.filter.blacklistConfigs);
        }
        final tags = ref
            .watch(contentEffectiveBlacklistProvider(profile))
            .asData
            ?.value;
        if (tags == null || tags.isEmpty) return [];
        final origins = ref
            .watch(blacklistTagEntriesProvider(reader!.config!.filter))
            .asData
            ?.value;
        final unknown = Set.of(tags);
        final entries = <BlacklistedTagEntry>[];
        if (origins != null) {
          for (final entry in origins) {
            if (tags.contains(entry.tag)) {
              entries.add(entry);
              unknown.remove(entry.tag);
            }
          }
        }
        // Never label an unclassified restriction as a personal exception.
        for (final tag in unknown) {
          entries.add(
            BlacklistedTagEntry(tag: tag, source: BlacklistSource.mandatory),
          );
        }
        return entries;
      });
      if (entries.isEmpty) continue;
      final data = post.extractTagFilterData();
      for (final entry in entries) {
        final matches = post.origin.booruType == BooruType.rule34video
            ? filterTags([post], {entry.tag}).isEmpty
            : checkIfTagsContainsTagExpression(
                data,
                patterns.putIfAbsent(
                  entry.tag,
                  () => entry.tag.split(' ').map(TagExpression.parse).toList(),
                ),
              );
        if (!matches) continue;
        if (entry.source == BlacklistSource.mandatory) {
          _restricted.add(post);
          _locked.add((target, blacklistRuleKey(entry.tag)));
        }
        (_matches[post] ??= {}).add((
          reader: target,
          tag: blacklistRuleKey(entry.tag),
        ));
      }
    }
    _keys.removeWhere((target, _) => !rules.containsKey(target));
  }

  void beginProjection() {
    _counted.clear();
    _hidden.clear();
    counts.clear();
    for (final entry in _keys.entries) {
      for (final tag in _session[entry.value]?.paused ?? const <String>{}) {
        counts[(reader: entry.key, tag: tag)] = 0;
      }
    }
    hidden = 0;
  }

  bool include(Post post) {
    final matches = _matches[post];
    final target = BookmarkReaderRequest(post.origin);
    if (matches != null) {
      for (final rule in matches) {
        if (!_counted.add((rule, post.id))) continue;
        counts.update(rule, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final disabled = _session[_keys[target]]?.forPost(_keys[target]!, post);
    if (_restricted.contains(post) ||
        (matches != null &&
            matches.any((rule) => !(disabled?.contains(rule.tag) ?? false)))) {
      if (_hidden.add((target, post.id))) hidden++;
      return false;
    }
    return true;
  }

  Widget? controls(BuildContext context, VoidCallback changed) {
    if (counts.isEmpty && _session.isEmpty) return null;
    final rules = counts.keys.toList();
    final cold = Set.of(_pending);
    final keys = Map.of(_keys);
    final personal = rules
        .where(
          (rule) =>
              (keys.containsKey(rule.reader) || cold.contains(rule.reader)) &&
              !_locked.contains((rule.reader, rule.tag)),
        )
        .toSet();
    // Match Timeline unless separate controls would have the same label.
    // A single tag like red_hair can also collide with the rule red hair.
    final spellings = <String, Set<String>>{};
    final readers = <String, Set<BookmarkReaderRequest>>{};
    for (final rule in rules) {
      final text = rule.tag.replaceAll('_', ' ');
      (spellings[text] ??= {}).add(rule.tag);
      (readers[rule.tag] ??= {}).add(rule.reader);
    }

    String label(BookmarkRule rule) {
      final text = rule.tag.replaceAll('_', ' ');
      final sites = readers[rule.tag]!;
      final host = rule.reader.origin.sourceHost;
      return [
        spellings[text]!.length > 1 ? rule.tag : text,
        if (sites.length > 1) ...[
          host,
          if (sites.any((r) => r != rule.reader && r.origin.sourceHost == host))
            rule.reader.origin.booruType.name,
        ],
      ].join('\n');
    }

    return Builder(
      builder: (panel) {
        final container = ProviderScope.containerOf(context, listen: false);
        Future<void> change(Iterable<BookmarkRule> targets, bool pause) async {
          final operation = ++_operation;
          final reset = _store.resetGeneration;
          final profiles = container.read(bookmarkReadProfilesProvider);
          bool current() =>
              panel.mounted &&
              context.mounted &&
              operation == _operation &&
              _store.resetGeneration == reset &&
              identical(profiles, container.read(bookmarkReadProfilesProvider));
          for (final rule in targets) {
            if (!personal.contains(rule)) continue;
            var key = keys[rule.reader];
            if (key == null && cold.contains(rule.reader)) {
              final profile = selectBookmarkReadProfile(rule.reader, profiles);
              if (profile == null) continue;
              try {
                await Future.wait([
                  container.read(blacklistTagsProvider(profile.filter).future),
                  container.read(
                    blacklistTagEntriesProvider(profile.filter).future,
                  ),
                ]);
              } on Object {
                continue;
              }
              if (!current()) return;
              key = container
                  .read(bookmarkReadAccessProvider(rule.reader))
                  ?.key;
            }
            if (!current()) return;
            if (key != null &&
                container.read(bookmarkReadAccessProvider(rule.reader))?.key ==
                    key) {
              _store.pause(key, [rule.tag], pause);
            }
          }
          if (current()) changed();
        }

        return BlacklistControls(
          axis: Axis.horizontal,
          canReset: _session.isNotEmpty,
          lockedTags: {
            for (final (index, rule) in rules.indexed)
              if (!personal.contains(rule)) '$index',
          },
          hiddenTags: [
            for (final (index, rule) in rules.indexed)
              (
                name: '$index',
                count: counts[rule]!,
                active: !_paused(rule),
              ),
          ],
          labelFor: (id) => label(rules[int.parse(id)]),
          onChanged: (id, enabled) =>
              unawaited(change([rules[int.parse(id)]], !enabled)),
          onDisableAll: () => unawaited(change(personal, true)),
          onEnableAll: () {
            _store.reset();
            changed();
          },
        );
      },
    );
  }
}
