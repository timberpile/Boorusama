import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart' show Either;
import 'package:uuid/uuid.dart';

import '../../blacklists/providers.dart';
import '../../bookmarks/src/providers/bookmark_provider.dart';
import '../../bookmarks/src/services/bookmark_library_service.dart';
import '../../bookmarks/src/types/bookmark.dart';
import '../../bookmarks/src/types/bookmark_group.dart';
import '../../bookmarks/src/types/bookmark_library_state.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../post/providers.dart';
import '../post/types.dart';
import 'bulk_lookup_search.dart';
import 'lookup_preferences.dart';
import 'types.dart';

enum BulkLookupPhase {
  starting,
  running,
  cancelling,
  completed,
  cancelled,
  destinationChanged,
  failed,
}

typedef BulkLookupLabels = ({
  String run,
  String matches,
  String noMatches,
  String unresolved,
  String unprocessed,
  Map<PostLookupMatchKind, String> methods,
});

typedef BulkLookupProgress = ({
  String title,
  String? groupId,
  BulkLookupPhase phase,
  int total,
  int matched,
  int unmatched,
  int unresolved,
  int partial,
});

extension BulkLookupProgressStatus on BulkLookupProgress {
  bool get active => switch (phase) {
    BulkLookupPhase.starting ||
    BulkLookupPhase.running ||
    BulkLookupPhase.cancelling => true,
    _ => false,
  };

  int get checked => matched + unmatched + unresolved;
}

final bulkLookupControllerProvider =
    NotifierProvider<BulkLookupController, BulkLookupProgress?>(
      BulkLookupController.new,
    );

typedef _CheckedPost = (BulkLookupSource, BulkLookupOutcome);
typedef _Member = Either<BookmarkGroupWriteMember, Post>;

class BulkLookupController extends Notifier<BulkLookupProgress?> {
  _LookupRun? _run;
  var _disposed = false;

  @override
  BulkLookupProgress? build() {
    ref.onDispose(() {
      _disposed = true;
      _run?.token.cancel();
    });
    return null;
  }

  Future<String?> start({
    required List<BulkLookupSource> sources,
    required List<LookupTarget> targets,
    required BulkLookupLabels labels,
  }) {
    if (_run != null || sources.length < 2 || targets.isEmpty) {
      return Future.value();
    }
    final run = _LookupRun(labels, sources.length);
    _run = run;
    _publish(run, BulkLookupPhase.starting);
    unawaited(_runLookup(run, sources, targets));
    return run.ready.future;
  }

  Future<void> _runLookup(
    _LookupRun run,
    List<BulkLookupSource> sources,
    List<LookupTarget> targets,
  ) async {
    final subscriptions = <ProviderSubscription<Object?>>[];
    try {
      final search = ref.read(bulkLookupSearchProvider);
      final preferences = ref.read(lookupPreferencesProvider);
      final configs = {
        for (final source in sources) ...[?source.config],
        for (final target in targets) target.profile,
      };
      subscriptions.addAll([
        ref.listen<List<BooruConfig>>(booruConfigProvider, (_, next) {
          run.revoked.addAll(
            configs.where((profile) => !next.contains(profile)),
          );
        }),
        ref.listen<LookupPreferences>(lookupPreferencesProvider, (_, next) {
          if (!next.allowIqdb) run.iqdbRevoked = true;
        }),
        ref.listen<AsyncValue<BookmarkLibraryState>>(bookmarkProvider, (
          _,
          next,
        ) {
          final library = next.asData?.value;
          if (library == null || run.failure != null) return;
          for (final entry in run.parents.entries) {
            final group = library.groupsById[entry.key];
            if (group == null &&
                run.pruningUnprocessed &&
                entry.key == run.unprocessed.id) {
              continue;
            }
            if (group != null &&
                (entry.value == null || group.parentGroupId == entry.value) &&
                !library.mirrors.isReceived(group.id)) {
              continue;
            }
            run.failure = BulkLookupPhase.destinationChanged;
            run.token.cancel();
            break;
          }
        }),
        for (final target in targets)
          ref.listen<AsyncValue<Set<String>>>(
            blacklistTagsProvider(target.profile.filter),
            (_, _) {},
          ),
      ]);
      final (:library, :createdIds) = await _write(
        run,
        newGroups: [run.root, run.hits, run.misses, run.unprocessed],
        members: {
          run.unprocessed.id: [
            for (final source in sources)
              if (source.saved case final saved?)
                Either.left((record: saved, isDraft: false))
              else
                Either.right(source.post),
          ],
        },
        guard: () {
          if (_disposed ||
              run.token.isCancelled ||
              sources.any(
                (source) =>
                    run.revoked.contains(source.config) ||
                    !search.sourceCurrent(source),
              )) {
            throw const _LookupPolicyChanged();
          }
        },
      );
      run.temporarySourceIds.addAll(createdIds);
      for (final source in sources) {
        run.sourceRecords[source.post] = library.storedBookmarkForPost(
          source.post,
        )!;
      }
      run.groupId = run.root.id;
      if (!run.token.isCancelled) _publish(run, BulkLookupPhase.running);
      run.ready.complete(run.root.id);

      for (final source in sources) {
        if (run.token.isCancelled || _disposed) break;
        final outcome = await search.find(
          source,
          targets,
          run.token,
          iqdbThreshold: preferences.threshold,
          profileCurrent: (profile) =>
              !_disposed &&
              !run.revoked.contains(profile) &&
              ref.read(booruConfigProvider).contains(profile),
          iqdbAllowed: () =>
              !_disposed &&
              !run.iqdbRevoked &&
              ref.read(lookupPreferencesProvider).allowIqdb,
        );
        if (run.token.isCancelled || _disposed) break;
        run.pending.add((source, outcome));
        if (run.pending.length >= 12) {
          await _flush(run, search);
        } else {
          run.timer ??= Timer(const Duration(milliseconds: 350), () {
            unawaited(_flush(run, search));
          });
        }
      }
      await _flush(run, search);
      _publish(
        run,
        run.failure ??
            (run.token.isCancelled
                ? BulkLookupPhase.cancelled
                : BulkLookupPhase.completed),
      );
    } on BookmarkWriteDestinationChanged {
      _publish(run, BulkLookupPhase.destinationChanged);
    } catch (_) {
      _publish(
        run,
        run.token.isCancelled
            ? BulkLookupPhase.cancelled
            : BulkLookupPhase.failed,
      );
    } finally {
      if (!run.ready.isCompleted) run.ready.complete(null);
      run.timer?.cancel();
      for (final subscription in subscriptions) {
        subscription.close();
      }
      _run = null;
    }
  }

  void cancel() {
    final run = _run;
    if (run == null || run.token.isCancelled) return;
    run.token.cancel();
    _publish(run, BulkLookupPhase.cancelling);
  }

  Future<void> _flush(_LookupRun run, BulkLookupSearch search) {
    run.timer?.cancel();
    run.timer = null;
    if (run.pending.isEmpty || _disposed || run.failure != null) {
      return run.writer;
    }
    final checked = List<_CheckedPost>.of(run.pending);
    run.pending.clear();
    return run.writer = run.writer.then((_) async {
      if (_disposed || run.failure != null) return;
      try {
        await _save(run, search, checked);
        _publish(
          run,
          run.token.isCancelled
              ? BulkLookupPhase.cancelling
              : BulkLookupPhase.running,
        );
      } on BookmarkWriteDestinationChanged {
        run.failure = BulkLookupPhase.destinationChanged;
        run.token.cancel();
      } catch (_) {
        run.failure = BulkLookupPhase.failed;
        run.token.cancel();
      }
    });
  }

  Future<void> _save(
    _LookupRun run,
    BulkLookupSearch search,
    List<_CheckedPost> checked,
  ) async {
    bool sourceCurrent(BulkLookupSource source) =>
        !_disposed &&
        !run.revoked.contains(source.config) &&
        search.sourceCurrent(source);
    bool matchCurrent(BulkLookupMatch match) =>
        !_disposed &&
        !run.revoked.contains(match.profile) &&
        (match.method != PostLookupMatchKind.similarImage ||
            !run.iqdbRevoked) &&
        search.matchCurrent(match);
    final processed = (
      groupId: run.unprocessed.id,
      ids: {
        for (final (source, _) in checked) run.sourceRecords[source.post]!.id,
      },
      temporaryIds: run.temporarySourceIds,
      pruneWhenEmpty:
          run.matched + run.unmatched + run.unresolved + checked.length ==
          run.total,
    );
    while (!_disposed) {
      final newGroups = <BookmarkGroup>[];
      final profiles = {...run.profileGroups};
      final methods = {...run.methodGroups};
      final members = <String, List<_Member>>{};
      final guards = <bool Function()>[];
      var matched = 0;
      var unmatched = 0;
      var unresolved = 0;
      var partial = 0;
      for (final (source, outcome) in checked) {
        final allowed = sourceCurrent(source);
        final hits = allowed
            ? outcome.matches.where(matchCurrent).toList()
            : const <BulkLookupMatch>[];
        final incomplete =
            !allowed ||
            outcome.incomplete ||
            hits.length != outcome.matches.length;
        if (hits.isNotEmpty) {
          matched++;
          if (incomplete) partial++;
          guards.add(() => sourceCurrent(source));
          for (final hit in hits) {
            final profile = profiles.putIfAbsent(hit.profile.id, () {
              final name = hit.profile.name.trim();
              final group = _group(
                name.isEmpty
                    ? postOriginFromConfig(hit.profile).sourceHost
                    : name,
                run.hits.id,
              );
              newGroups.add(group);
              return group;
            });
            final method = methods.putIfAbsent(
              (hit.profile.id, hit.method),
              () {
                final group = _group(
                  run.labels.methods[hit.method]!,
                  profile.id,
                );
                newGroups.add(group);
                return group;
              },
            );
            (members[method.id] ??= []).add(search.memberForMatch(hit));
            guards.add(() => matchCurrent(hit));
          }
          continue;
        }
        final destination = incomplete ? run.unresolvedGroup : run.misses;
        if (incomplete) {
          unresolved++;
        } else {
          unmatched++;
        }
        if (!run.parents.containsKey(destination.id) &&
            !newGroups.contains(destination)) {
          newGroups.add(destination);
        }
        (members[destination.id] ??= []).add(
          Either.left((
            record: run.sourceRecords[source.post]!,
            isDraft: false,
          )),
        );
      }
      run.pruningUnprocessed = processed.pruneWhenEmpty;
      try {
        final (:library, createdIds: _) = await _write(
          run,
          newGroups: newGroups,
          members: members,
          processed: processed,
          guard: () {
            if (_disposed || !guards.every((check) => check())) {
              throw const _LookupPolicyChanged();
            }
          },
        );
        if (!library.groupsById.containsKey(run.unprocessed.id)) {
          run.parents.remove(run.unprocessed.id);
        }
      } on _LookupPolicyChanged {
        // Reclassify results if a policy changed while the write queued.
        continue;
      } finally {
        run.pruningUnprocessed = false;
      }
      run.profileGroups = profiles;
      run.methodGroups = methods;
      for (final (source, _) in checked) {
        final saved = run.sourceRecords.remove(source.post)!;
        run.temporarySourceIds.remove(saved.id);
      }
      run.matched += matched;
      run.unmatched += unmatched;
      run.unresolved += unresolved;
      run.partial += partial;
      return;
    }
  }

  Future<({BookmarkLibraryState library, List<int> createdIds})> _write(
    _LookupRun run, {
    required List<BookmarkGroup> newGroups,
    Map<String, List<_Member>> members = const {},
    ProcessedLookupBookmarks? processed,
    void Function()? guard,
  }) async {
    final result = await ref
        .read(bookmarkProvider.notifier)
        .writeLookupGroups(
          newGroups: newGroups,
          existingParents: run.parents,
          members: members,
          processed: processed,
          beforeCommit: guard,
        );
    run.parents.addEntries(
      newGroups.map((group) => MapEntry(group.id, group.parentGroupId)),
    );
    return result;
  }

  void _publish(_LookupRun run, BulkLookupPhase phase) {
    if (_disposed) return;
    state = (
      title: run.labels.run,
      groupId: run.groupId,
      phase: phase,
      total: run.total,
      matched: run.matched,
      unmatched: run.unmatched,
      unresolved: run.unresolved,
      partial: run.partial,
    );
  }
}

BookmarkGroup _group(String name, [String? parentId]) => BookmarkGroup(
  id: const Uuid().v4(),
  name: name,
  bookmarkIds: const {},
  parentGroupId: parentId,
);

class _LookupRun {
  _LookupRun(this.labels, this.total) : root = _group(labels.run);

  final BulkLookupLabels labels;
  final int total;
  final BookmarkGroup root;
  late final hits = _group(labels.matches, root.id);
  late final misses = _group(labels.noMatches, root.id);
  late final unresolvedGroup = _group(labels.unresolved, root.id);
  late final unprocessed = _group(labels.unprocessed, root.id);
  final ready = Completer<String?>();
  final sourceRecords = Map<Post, PostBookmark>.identity();
  final temporarySourceIds = <int>{};
  final token = CancelToken();
  final parents = <String, String?>{};
  final revoked = <BooruConfig>{};
  final pending = <_CheckedPost>[];
  var profileGroups = <String, BookmarkGroup>{};
  var methodGroups = <(String, PostLookupMatchKind), BookmarkGroup>{};
  var writer = Future<void>.value();
  Timer? timer;
  String? groupId;
  BulkLookupPhase? failure;
  var iqdbRevoked = false;
  var pruningUnprocessed = false;
  var matched = 0;
  var unmatched = 0;
  var unresolved = 0;
  var partial = 0;
}

class _LookupPolicyChanged implements Exception {
  const _LookupPolicyChanged();
}
