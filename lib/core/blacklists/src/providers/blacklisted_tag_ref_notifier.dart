// Dart imports:
import 'dart:async';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../boorus/engine/providers.dart';
import '../../../configs/config/types.dart';
import '../../../configs/search/types.dart';
import '../../../posts/filter/types.dart';
import '../types/blacklisted_tag_repository.dart';
import 'global_blacklisted_tag_notifier.dart';

final blacklistTagsRefRepoProvider =
    Provider.family<BlacklistTagRefRepository, BooruConfigAuth>(
      (ref, config) {
        if (config.anonymousReadScope != null) {
          return const EmptyBooruSpecificBlacklistTagRefRepository();
        }
        final repo = ref
            .watch(booruEngineRegistryProvider)
            .getRepository(config.booruType);

        final blacklistTagRefRepo = repo?.blacklistTagRef(config);

        if (blacklistTagRefRepo != null) {
          return blacklistTagRefRepo;
        }

        return const EmptyBooruSpecificBlacklistTagRefRepository();
      },
    );

class BlacklistedTagsState extends Equatable {
  const BlacklistedTagsState({
    required this.tags,
  });

  const BlacklistedTagsState.empty() : tags = const {};

  final Set<BlacklistedTagEntry> tags;

  @override
  List<Object?> get props => [tags];
}

class BlacklistedTagsNotifier
    extends FamilyAsyncNotifier<BlacklistedTagsState, BooruConfigFilter> {
  @override
  FutureOr<BlacklistedTagsState> build(BooruConfigFilter arg) async {
    final repo = ref.watch(blacklistTagsRefRepoProvider(arg.auth));
    final booruSpecificBlacklistedTags = repo.getBlacklistedTags(
      ref,
      arg.auth,
    );

    final tags = await ref.watch(globalBlacklistedTagsProvider.future);
    final globalBlacklistedTags = tags.map((e) => e.name).toSet();

    return BlacklistedTagsState(
      tags: {
        for (final tag in booruSpecificBlacklistedTags.mandatory)
          BlacklistedTagEntry(tag: tag, source: BlacklistSource.mandatory),
        ...combineBlacklistEntries(
          {
            ...globalBlacklistedTags.map(
              (e) => BlacklistedTagEntry(
                tag: e,
                source: BlacklistSource.global,
              ),
            ),
            ...booruSpecificBlacklistedTags.personal.map(
              (e) => BlacklistedTagEntry(
                tag: e,
                source: BlacklistSource.booruSpecific,
              ),
            ),
          },
          arg.blacklistConfigs,
        ),
      },
    );
  }
}

Set<BlacklistedTagEntry> combineBlacklistEntries(
  Set<BlacklistedTagEntry> currentTags,
  BlacklistConfigs? configs,
) {
  if (configs == null) return currentTags;

  if (!configs.enable) return currentTags;

  final mode = BlacklistCombinationMode.fromString(configs.combinationMode);
  final blacklistTags = queryAsList(configs.blacklistedTags).toList();

  if (mode == BlacklistCombinationMode.replace) {
    return blacklistTags
        .map(
          (e) => BlacklistedTagEntry(
            tag: e,
            source: BlacklistSource.config,
          ),
        )
        .toSet();
  } else {
    return {
      ...currentTags,
      ...blacklistTags.map(
        (e) => BlacklistedTagEntry(
          tag: e,
          source: BlacklistSource.config,
        ),
      ),
    };
  }
}

final blacklistedTagsNotifierProvider =
    AsyncNotifierProvider.family<
      BlacklistedTagsNotifier,
      BlacklistedTagsState,
      BooruConfigFilter
    >(
      BlacklistedTagsNotifier.new,
    );

final blacklistTagEntriesProvider = FutureProvider.autoDispose
    .family<Set<BlacklistedTagEntry>, BooruConfigFilter>((ref, config) {
      return ref
          .watch(blacklistedTagsNotifierProvider(config).future)
          .then((value) => value.tags);
    });

final blacklistTagsProvider = FutureProvider.autoDispose
    .family<Set<String>, BooruConfigFilter>((ref, config) {
      return ref
          .watch(blacklistedTagsNotifierProvider(config).future)
          .then((value) => value.tags.map((e) => e.tag).toSet());
    });

class EmptyBooruSpecificBlacklistTagRefRepository
    implements BlacklistTagRefRepository {
  const EmptyBooruSpecificBlacklistTagRefRepository();

  @override
  ({Set<String> personal, Set<String> mandatory}) getBlacklistedTags(
    Ref ref,
    BooruConfigAuth config,
  ) {
    return (personal: <String>{}, mandatory: <String>{});
  }
}

enum BlacklistSource {
  mandatory('Mandatory'),
  global('Global Blacklist'),
  booruSpecific('Site Blacklist'),
  config('Profile Blacklist');

  const BlacklistSource(this.displayString);

  final String displayString;
}

class BlacklistedTagEntry extends Equatable {
  const BlacklistedTagEntry({
    required this.tag,
    required this.source,
  });

  final String tag;
  final BlacklistSource source;

  @override
  List<Object?> get props => [tag, source];
}

/// Same key used by the Timeline controller for a multi-term rule.
String blacklistRuleKey(String tag) => tag
    .trim()
    .split(RegExp(r'\s+'))
    .where((part) => part.isNotEmpty)
    .map(TagExpression.parse)
    .rawString;

/// Only known personal rules can be suspended. A mandatory match wins even
/// when the profile or account supplies another spelling of the same rule.
Set<String> effectiveBlacklistTags(
  Set<String> tags,
  Iterable<BlacklistedTagEntry> entries,
  Set<String> disabled,
) {
  if (disabled.isEmpty) return tags;
  final personal = <String>{};
  final mandatory = <String>{};
  for (final entry in entries) {
    final key = blacklistRuleKey(entry.tag);
    if (entry.source == BlacklistSource.mandatory) {
      mandatory.add(key);
    } else if (disabled.contains(key)) {
      personal.add(key);
    }
  }
  personal.removeAll(mandatory);
  return tags.where((tag) => !personal.contains(blacklistRuleKey(tag))).toSet();
}
