import '../configs/config/types.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../content/content_access.dart';
import '../content/content_access_provider.dart';
import '../posts/post/types.dart';
import 'providers.dart';

/// The access key includes the installation, reader, auth and policy epochs.
/// Instances live only in the application container, never in the rule store.
final blacklistSessionProvider =
    NotifierProvider<
      BlacklistSession,
      Map<ContentAccessKey, DisplayExceptions>
    >(BlacklistSession.new);

class DisplayExceptions {
  const DisplayExceptions({this.paused = const {}, this.posts = const {}});
  final Set<String> paused;
  final Map<int, Set<String>> posts;

  static bool belongsTo(ContentAccessKey key, Post post) =>
      post.origin.booruType == key.engine &&
      post.origin.sourceHost == key.siteNamespace;

  bool reveals(ContentAccessKey key, Post post) =>
      belongsTo(key, post) && posts.containsKey(post.id);

  Set<String> forPost(ContentAccessKey key, Post post) {
    if (!belongsTo(key, post)) return const {};
    final individual = posts[post.id];
    if (individual == null) return paused;
    if (paused.isEmpty || individual.containsAll(paused)) return individual;
    return {...paused, ...individual};
  }
}

class BlacklistSession
    extends Notifier<Map<ContentAccessKey, DisplayExceptions>> {
  final _subscriptions =
      <ContentAccessKey, List<ProviderSubscription<Object?>>>{};

  @override
  Map<ContentAccessKey, DisplayExceptions> build() {
    ref.onDispose(() {
      for (final subscriptions in _subscriptions.values) {
        for (final sub in subscriptions) {
          sub.close();
        }
      }
    });
    return const {};
  }

  var resetGeneration = 0;

  void reset() {
    resetGeneration++;
    _subscriptions.keys.toList().forEach(_forget);
    state = const {};
  }

  void _forget(ContentAccessKey key) {
    for (final sub
        in _subscriptions.remove(key) ??
            const <ProviderSubscription<Object?>>[]) {
      sub.close();
    }
  }

  void _revoke(ContentAccessKey key) {
    _forget(key);
    state = {...state}..remove(key);
  }

  void _save(ContentAccessKey key, DisplayExceptions next) {
    if (next.posts.isEmpty && next.paused.isEmpty) {
      _revoke(key);
      return;
    }
    final access = contentAccessContextProvider(key);
    final config = ref.read(access)?.config;
    if (config == null) return;
    final rules = {
      ...next.paused,
      for (final tags in next.posts.values) ...tags,
    };
    if (key.profileId != null) {
      final entries = ref.read(blacklistTagEntriesProvider(config.filter));
      final tags = ref.read(contentEffectiveBlacklistProvider(config.id));
      if (entries.isLoading ||
          tags.isLoading ||
          entries.asData == null ||
          tags.asData == null ||
          !tags.requireValue.map(blacklistRuleKey).toSet().containsAll(rules) ||
          effectiveBlacklistTags(
            rules,
            entries.requireValue,
            rules,
          ).isNotEmpty) {
        return;
      }
    } else {
      final rows = ref.read(globalBlacklistedTagsProvider);
      if (rows.isLoading ||
          rows.asData == null ||
          !rows.requireValue
              .map((row) => blacklistRuleKey(row.name))
              .toSet()
              .containsAll(rules)) {
        return;
      }
    }
    _subscriptions.putIfAbsent(
      key,
      () => [
        ref.container.listen(access, (_, value) {
          if (value == null) _revoke(key);
        }),
        // Promotion to mandatory may leave the effective rule text unchanged.
        if (key.profileId != null)
          ref.container.listen<AsyncValue<Set<BlacklistedTagEntry>>>(
            blacklistTagEntriesProvider(config.filter),
            (_, value) {
              final current = state[key];
              if (current == null) return;
              final entries = value.asData?.value;
              if (value.isLoading || entries == null) return;
              final rules = {
                ...current.paused,
                for (final tags in current.posts.values) ...tags,
              };
              if (effectiveBlacklistTags(rules, entries, rules).isNotEmpty) {
                _revoke(key);
              }
            },
          ),
      ],
    );
    state = {...state, key: next};
  }

  void pause(ContentAccessKey key, Iterable<String> rules, bool paused) {
    final current = state[key] ?? const DisplayExceptions();
    final selected = Set.of(current.paused);
    if (paused) {
      selected.addAll(rules);
    } else {
      selected.removeAll(rules);
    }
    _save(key, DisplayExceptions(paused: selected, posts: current.posts));
  }

  void show(ContentAccessKey key, Post post, Set<String> matches) {
    if (!DisplayExceptions.belongsTo(key, post)) return;
    final current = state[key] ?? const DisplayExceptions();
    final posts = Map.of(current.posts);
    if (matches.isEmpty) {
      posts.remove(post.id);
    } else {
      posts[post.id] = Set.unmodifiable(matches);
    }
    _save(key, DisplayExceptions(paused: current.paused, posts: posts));
  }
}

/// Project retained facts for a single reader. Missing facts or classifications
/// never grant an exception. Source queries and saved cover choices stay strict.
Set<String> Function(int?) displayRulesFor(
  T Function<T>(ProviderListenable<T>) watch,
  BooruConfig config,
  Set<String> rules,
) {
  final session = watch(blacklistSessionProvider);
  if (session.isEmpty || rules.isEmpty) return (_) => rules;
  final key =
      config.anonymousReadScope?.key ??
      watch(contentProfileAccessProvider(config.id))?.key;
  final selection = session[key];
  if (key == null ||
      selection == null ||
      watch(contentAccessContextProvider(key))?.config?.auth != config.auth ||
      !(config.anonymousReadScope?.isCurrent ?? true)) {
    return (_) => rules;
  }
  final entries = key.profileId == null
      ? null
      : watch(blacklistTagEntriesProvider(config.filter));
  if (entries != null && (entries.isLoading || entries.hasError)) {
    return (_) => rules;
  }
  Set<String> apply(Set<String> disabled) => key.profileId == null
      ? rules
            .where((rule) => !disabled.contains(blacklistRuleKey(rule)))
            .toSet()
      : effectiveBlacklistTags(
          rules,
          entries?.asData?.value ?? const {},
          disabled,
        );
  final paused = apply(selection.paused);
  return (id) {
    final post = selection.posts[id];
    return post == null ? paused : apply({...selection.paused, ...post});
  };
}
