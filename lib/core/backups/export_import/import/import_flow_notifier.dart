import 'dart:async';
import 'dart:isolate';

import '../../../bookmarks/src/data/stored_bookmark_codec.dart';
import '../../sources/detached_bookmark_codec.dart';

import 'package:i18n/i18n.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/performance.dart';
import 'package:kurumi/material.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../../foundation/data_mutation_coordinator.dart';
import '../../../../foundation/filesystem.dart';
import '../../../../foundation/loggers.dart';
import '../../../../foundation/utils/file_utils.dart';
import '../../../configs/config/types.dart';
import '../../../configs/manage/providers.dart';
import '../../../bookmarks/providers.dart';
import '../../../bookmarks/src/data/hive/factory.dart';
import '../../../bookmarks/src/data/hive/repository.dart';
import '../../../bookmarks/types.dart';
import '../../../boorus/engine/providers.dart';
import '../../../content/providers.dart';
import '../../../local_media/local_media_library.dart';
import '../../../local_media/local_media_models.dart';
import '../../../local_media/local_media_providers.dart';
import '../../../posts/post/types.dart';
import '../../../search/following_topics/providers.dart';
import '../../preparation/version_checking.dart';
import '../../sources/bookmark_backup_data.dart';
import '../../sources/bookmark_backup_schema.dart';
import '../../utils/data_converter.dart';
import '../../sources/bookmark_import_planner.dart';
import '../../sources/bookmark_import_service.dart';
import '../../sources/bookmark_transfer_database.dart';
import '../../sources/bookmark_transfer_import.dart';
import '../../sources/topic_feed_backup_data.dart';
import '../../sources/topic_feed_import_service.dart';
import '../../sources/following_topic_backup_data.dart';
import '../../sources/following_topic_import_service.dart';
import '../../sources/json_source.dart';
import '../../sources/providers.dart';
import '../../sources/search_backup_profile.dart';
import '../../sources/sqlite_source.dart';
import '../../types/backup_data_source.dart';
import '../../utils/backup_utils.dart';
import '../models/export_selection.dart';
import '../models/import_action.dart';
import '../package/staged_export_package.dart';
import '../package/bookmark_transfer_format.dart';
import '../sources/profile_export_sanitizer.dart';
import '../sources/export_selection_ids.dart';
import 'import_coordinator.dart';
import 'collection_import_action.dart';
import 'import_item_labels.dart';
import 'import_planned_change_projector.dart';
import 'import_source_integrity_validator.dart';
import 'import_source_durability.dart';
import 'import_journal.dart';
import 'import_plan.dart';
import 'import_planner.dart';
import 'import_progress.dart';
import '../../../bookmarks/src/services/bookmark_library_service.dart';
import 'import_preflight.dart';
import 'import_recovery_gate.dart';
import 'import_transaction.dart';
import 'legacy_import_stager.dart';
import 'local_media_transaction_source.dart';
import 'profile_import_projection.dart';
import 'bookmark_profile_dependency.dart';
import 'bookmark_profile_mapping.dart';
import '../../sources/bookmark_backup_codec.dart';
import '../../../bookmarks/src/types/bookmark_record_fields.dart';
import 'profile_dependency_planner.dart';
import 'search_runtime_snapshot.dart';
import '../../../search/following_topics/src/compatibility/topic_storage_contract.dart';

enum ImportFlowStatus { idle, checking, review, importing, complete, error }

final class ImportFlowState {
  const ImportFlowState({
    required this.status,
    this.proposed,
    this.resolved,
    this.preflight,
    this.profileMappings = const [],
    this.profileNames = const {},
    this.itemLabels = const {},
    this.itemPresentations = const {},
    this.alreadyPresentSearches = 0,
    this.createdAt,
    this.exporterVersion,
    this.containsCredentials = false,
    this.bookmarkRefreshFailed = false,
    this.planRefreshed = false,
    this.previewPending = false,
    this.progress,
    this.error,
    this.localMediaItems,
    this.canCancelLocalMedia = false,
  });

  const ImportFlowState.initial() : this(status: ImportFlowStatus.idle);

  final ImportFlowStatus status;
  final ProposedImportPlan? proposed;
  final ResolvedImportPlan? resolved;
  final ImportPreflightResult? preflight;
  final List<ProfileDependencyMapping> profileMappings;
  final Map<String, String> profileNames;
  final Map<String, String> itemLabels;
  final Map<String, ImportItemPresentationResult> itemPresentations;
  final int alreadyPresentSearches;
  final DateTime? createdAt;
  final String? exporterVersion;
  final bool containsCredentials;
  final bool bookmarkRefreshFailed;
  final bool planRefreshed;
  final bool previewPending;
  final ImportProgressValue? progress;
  final Object? error;
  final int? localMediaItems;
  final bool canCancelLocalMedia;

  ImportFlowState copyWith({
    ImportFlowStatus? status,
    ProposedImportPlan? proposed,
    ResolvedImportPlan? resolved,
    ImportPreflightResult? preflight,
    List<ProfileDependencyMapping>? profileMappings,
    Map<String, String>? profileNames,
    Map<String, String>? itemLabels,
    Map<String, ImportItemPresentationResult>? itemPresentations,
    int? alreadyPresentSearches,
    DateTime? createdAt,
    String? exporterVersion,
    bool? containsCredentials,
    bool? bookmarkRefreshFailed,
    bool? planRefreshed,
    bool? previewPending,
    ImportProgressValue? progress,
    Object? error,
    int? localMediaItems,
    bool? canCancelLocalMedia,
  }) => ImportFlowState(
    status: status ?? this.status,
    proposed: proposed ?? this.proposed,
    resolved: resolved ?? this.resolved,
    preflight: preflight ?? this.preflight,
    profileMappings: profileMappings ?? this.profileMappings,
    profileNames: profileNames ?? this.profileNames,
    itemLabels: itemLabels ?? this.itemLabels,
    itemPresentations: itemPresentations ?? this.itemPresentations,
    alreadyPresentSearches:
        alreadyPresentSearches ?? this.alreadyPresentSearches,
    createdAt: createdAt ?? this.createdAt,
    exporterVersion: exporterVersion ?? this.exporterVersion,
    containsCredentials: containsCredentials ?? this.containsCredentials,
    bookmarkRefreshFailed: bookmarkRefreshFailed ?? this.bookmarkRefreshFailed,
    planRefreshed: planRefreshed ?? this.planRefreshed,
    previewPending: previewPending ?? this.previewPending,
    progress: progress ?? this.progress,
    error: error,
    localMediaItems: localMediaItems ?? this.localMediaItems,
    canCancelLocalMedia: canCancelLocalMedia ?? this.canCancelLocalMedia,
  );
}

final importPackageStagerProvider = Provider<LegacyImportStager>((ref) {
  return LegacyImportStager(
    fs: ref.watch(appFileSystemProvider),
    allowLocalMedia: ref.watch(localMediaAvailableProvider),
    sources: [
      for (final source in ref.watch(exportImportSourcesProvider))
        LegacyImportSourceDescriptor(
          id: source.id,
          schemaVersion: source.schemaVersion,
        ),
    ],
  );
});

final importFlowProvider =
    NotifierProvider.autoDispose<ImportFlowNotifier, ImportFlowState>(
      ImportFlowNotifier.new,
    );

final importCoordinatorProvider = Provider<ImportCoordinator>(
  (ref) => ImportCoordinator(),
);

class ImportFlowNotifier extends AutoDisposeNotifier<ImportFlowState> {
  StagedExportPackage? _package;
  Map<String, PackageTransactionSource> _sources = const {};
  LocalMediaPackagePreview? _localMedia;
  LocalMediaCancellation? _localMediaCancellation;
  var _warningsAcknowledged = false;
  var _availableBytes = 1 << 62;
  var _stagingBytes = 0;
  List<SourcePreflightSnapshot> _preflightSnapshots = const [];
  final Map<ProfileSiteKey, String> _profileChoices = {};
  final Map<String, String> _copyProfileIds = {};

  var _planningRevision = 0;
  var _disposed = false;
  Future<void>? _planningTail;
  ImportPreflightResult? _completedPreflight;
  Future<void> get previewComplete => _planningTail ?? Future.value();
  var dependencyPlanningRuns = 0;
  int get sourceProjectionRuns =>
      _sources.values.fold(0, (sum, source) => sum + source.projectionRuns);

  @override
  ImportFlowState build() {
    ref.onDispose(() {
      _disposed = true;
      _localMediaCancellation?.cancel();
      _planningRevision++;
      final package = _package;
      if (package != null) unawaited(package.dispose());
    });
    return const ImportFlowState.initial();
  }

  Future<void> load(String path) =>
      state.status == ImportFlowStatus.importing ? Future.value() : _load(path);

  Future<void> loadOwnedInput(
    String path,
    Future<void> Function() disposeInput,
  ) async {
    var retained = false;
    try {
      if (state.status != ImportFlowStatus.importing) {
        await load(path);
        final package = _package;
        if (package?.localMedia?.archive.path == path) {
          retained = package!.retainInput(disposeInput);
        }
      }
    } finally {
      if (!retained) await disposeInput();
    }
  }

  void cancelLocalMediaRestore() {
    if (state.canCancelLocalMedia) _localMediaCancellation?.cancel();
  }

  ImportProgress _progress(int revision) => ImportProgress(
    (value) {
      if (!_disposed && revision == _planningRevision) {
        state = state.copyWith(progress: value);
      }
    },
    cancelled: () => _disposed || revision != _planningRevision,
  );

  Future<void> _load(String? path) {
    final revision = ++_planningRevision;
    _completedPreflight = null;
    final previous = path == null ? state.resolved : null;
    state = const ImportFlowState(status: ImportFlowStatus.checking);
    return _progress(revision)
        .run(() => _loadPackage(path, previous, revision));
  }

  Future<void> _loadPackage(
    String? path,
    ResolvedImportPlan? previous,
    int revision,
  ) async {
    ImportProgress.current?.show(ImportProgressPhase.opening);
    try {
      final StagedExportPackage package;
      if (path == null) {
        package = _package ?? (throw StateError('No staged import to refresh'));
      } else {
        await _package?.dispose();
        if (_disposed || revision != _planningRevision) return;
        package = await ref.read(importPackageStagerProvider).stage(path);
      }
      if (_disposed || revision != _planningRevision) {
        if (path != null) await package.dispose();
        return;
      }
      _package = package;
      if ((path, _sources['bookmarks']?.streamedBookmarks) case (
        null,
        final stale?,
      )) {
        final fs = ref.read(appFileSystemProvider);
        await fs.deleteFileIfExists(stale.incoming.path);
        await fs.deleteFileIfExists(stale.previous.path);
      }
      _stagingBytes = package.manifest.sources.fold(
        0,
        (total, source) =>
            total + source.parts.fold(0, (sum, part) => sum + part.byteLength),
      );
      if (path != null) _profileChoices.clear();
      _copyProfileIds.clear();
      _warningsAcknowledged = false;
      final disk = await DiskSpaceInfo.fromTempDir(
        ref.read(appFileSystemProvider),
      );
      if (_disposed || revision != _planningRevision) return;
      _availableBytes = disk.freeSpace > 0 ? disk.freeSpace : 1 << 62;
      final registry = ref.read(backupRegistryProvider);
      final exportSources = ref.read(exportImportSourcesProvider);
      final sourcesById = {
        for (final source in exportSources) source.id: source,
      };
      final descriptors = {
        for (final descriptor in exportSources.map(
          (s) => s.selectionDescriptor,
        ))
          descriptor.id: descriptor,
      };
      LocalMediaPackagePreview? localMedia;
      final wrappers = <String, PackageTransactionSource>{};
      final planning = <ImportSourcePlanningInput>[];
      final preflightSnapshots = <SourcePreflightSnapshot>[];
      final itemLabels = <String, String>{};
      final itemPresentations = <String, ImportItemPresentationResult>{};
      var alreadyPresentSearches = 0;
      final unsupportedSourceIssues = <ImportPlanIssue>[];
      final full = package.manifest.preset == ExportSelectionMode.full;
      var containsCredentials = package.manifest.containsCredentials ?? false;
      for (final manifest in package.manifest.sources) {
        if (manifest.id == localMediaBackupSourceId) continue;
        final source = registry.getSource(manifest.id);
        if (source == null) {
          planning.add(
            ImportSourcePlanningInput(
              id: manifest.id,
              kind: ImportSourceKind.value,
              recommendedAction: ImportAction.skip,
              availableActions: const {ImportAction.skip},
              fallbackAction: ImportAction.skip,
            ),
          );
          unsupportedSourceIssues.add(
            ImportPlanIssue(
              code: 'unsupported_source',
              sourceId: manifest.id,
            ),
          );
          continue;
        }
        final streamedParts = bookmarkTransferParts(manifest);
        if (streamedParts == null && manifest.parts.length != 1) {
          throw FormatException(
            'Source ${manifest.id} has an unsupported part layout',
          );
        }
        final BookmarkTransferImport? streamed;
        if (streamedParts != null) {
          final serial = const Uuid().v4();
          final incoming = BookmarkTransferDatabase(
            p.join(package.directoryPath, 'bookmarks-$serial.sqlite'),
          );
          final codec =
              ((source as JsonBackupSource).handler as BookmarkBackupCodec)
                  .records;
          await incoming.stage(
            package: package,
            parts: streamedParts,
            codec: codec,
            cancelled: () => _disposed || revision != _planningRevision,
          );
          if (_disposed || revision != _planningRevision) return;
          final incomingBytes = await ref
              .read(appFileSystemProvider)
              .fileSize(incoming.path);
          if (_disposed || revision != _planningRevision) return;
          _stagingBytes += incomingBytes;
          streamed = BookmarkTransferImport(
            incoming: incoming,
            previous: BookmarkTransferDatabase(
              p.join(package.directoryPath, 'preimage-$serial.sqlite'),
            ),
            codec: codec,
          );
        } else {
          streamed = null;
        }
        final incomingPath = streamed == null
            ? package.pathFor(manifest.parts.single.path)
            : null;
        final wrapper = PackageTransactionSource(
          source: source,
          incomingPath: incomingPath,
          fs: ref.read(appFileSystemProvider),
          ref: ref,
          credentialsIncluded: package.manifest.containsCredentials ?? false,
          streamedBookmarks: streamed,
          preparationCancelled: () =>
              _disposed || revision != _planningRevision,
        );
        if (streamed == null) {
          await wrapper.prepare(null);
        } else {
          await package.read(() => wrapper.prepare(null));
        }
        if (_disposed || revision != _planningRevision) return;
        if (manifest.id == 'bookmarks' && streamed == null) {
          // Provider initialization can run in a different zone and acquire
          // this same coordinator. Finish cold storage/library startup before
          // holding the lock while snapshot getters await those providers.
          await ref.read(bookmarkProvider.future);
          if (_disposed || revision != _planningRevision) return;
        }
        final actualCredentials = switch (wrapper.preparedData) {
          final List<BooruConfig> profiles => profiles.any(
            profileContainsCredentials,
          ),
          _ => false,
        };
        containsCredentials = containsCredentials || actualCredentials;
        wrapper.credentialsIncluded =
            wrapper.credentialsIncluded || actualCredentials;
        Future<String> capture() => _withDataLock(() async {
          await wrapper.captureLocalSnapshot();
          await wrapper.measureRollback();
          return wrapper.revisionToken();
        }, bookmarks: manifest.id == 'bookmarks' && streamed == null);
        final capturedRevision = streamed == null
            ? await capture()
            : await package.read(capture);
        if (_disposed || revision != _planningRevision) return;
        final itemPresentation = importItemPresentation(
          manifest.id,
          wrapper.preparedData,
          bookmarkHasUngrouped: wrapper.streamedHasUngrouped,
        );
        itemLabels.addAll(itemPresentation.labels);
        itemPresentations[manifest.id] = itemPresentation;
        final selection =
            manifest.selection ?? ExportNodeSelection.all(manifest.id);
        final integrityIssues = [
          ...const ImportSourceIntegrityValidator().validate(
            sourceId: manifest.id,
            packageSchemaVersion: manifest.schemaVersion,
            // The export catalog omits legacy feeds when none exist locally.
            // The registered import decoder still accepts those packages.
            supportedSchemaVersion:
                sourcesById[manifest.id]?.schemaVersion ??
                switch (source) {
                  final JsonBackupSource json => json.version,
                  _ => throw StateError(
                    'No schema version registered for ${source.id}',
                  ),
                },
            selection: selection,
            itemRecommendations: manifest.itemRecommendedActions,
            data: wrapper.preparedData,
            bookmarkMembershipCounts: wrapper.streamedMembershipCounts,
            bookmarkHasUngrouped: wrapper.streamedHasUngrouped,
          ),
          if (actualCredentials &&
              package.manifest.containsCredentials == false)
            ImportPlanIssue(
              code: 'credential_flag_mismatch',
              sourceId: manifest.id,
            ),
        ];
        final descriptor = descriptors[manifest.id];
        final isCollection = switch (wrapper.preparedData) {
          BookmarkBackupData() || FollowingTopicBackupData() => true,
          TopicFeedBackupData() when descriptor == null => true,
          List<BooruConfig>() when full => true,
          _ => descriptor?.isCollection ?? false,
        };
        // Released full-package writers explicitly declare an all selection.
        // A full preset alone cannot prove that an individual source is complete.
        final selectionComplete =
            selection.kind == ExportNodeSelectionKind.all &&
            (!full || (manifest.selection != null && integrityIssues.isEmpty));
        final skipIncompleteValue = full && !selectionComplete && !isCollection;
        final localIds = switch (wrapper._localSnapshot) {
          final BookmarkImportLocalSnapshot local => {
            for (final group in local.groups) 'group:${group.id}',
          },
          final FollowingTopicImportLocalSnapshot local => {
            for (final search in local.searches) 'search:${search.id}',
            for (final folder in local.organization.folders)
              'folder:${folder.id}',
          },
          final TopicFeedImportLocalSnapshot local => {
            for (final feed in local.feeds) 'feed:${feed.id}',
          },
          _ => descriptor?.childIds ?? const <String>{},
        };
        final data = wrapper.preparedData;
        final partialBookmarkSelection =
            data is BookmarkBackupData &&
                selection.kind == ExportNodeSelectionKind.explicit &&
                data.groups.every((group) => group.id != null)
            ? ExportNodeSelection.explicit('bookmarks', {
                for (final key in selection.childIds)
                  if (data.legacyFolderGroupIds[ExportSelectionIds.bookmarkFolderId(
                        key,
                      )]
                      case final id?)
                    ExportSelectionIds.bookmarkGroup(id)
                  else
                    key,
              })
            : null;
        final incomingIds = streamed != null || partialBookmarkSelection != null
            ? importedItemIds(
                data,
                bookmarkHasUngrouped: wrapper.streamedHasUngrouped,
              )
            : _incomingItemIds(data, selection);
        final alreadyPresentSearchIds = <String>{};
        if ((wrapper.preparedData, wrapper._localSnapshot) case (
          final FollowingTopicBackupData data,
          final FollowingTopicImportLocalSnapshot local,
        )) {
          final profiles = ref.read(booruConfigProvider);
          final usedIds = <String>{};
          final ordered = data.records.indexed.toList()
            ..sort((a, b) {
              final position = a.$2.position.compareTo(b.$2.position);
              return position != 0 ? position : a.$1.compareTo(b.$1);
            });
          for (final (_, record) in ordered) {
            final match = findMatchingTopicForImport(
              record: record,
              data: data,
              profileId: resolveBackupProfile(record.profile, profiles)?.id,
              searches: local.searches,
              organization: local.organization,
              usedIds: usedIds,
              importFolderName: Translations().folders.imported_searches,
            );
            if (match != null) {
              usedIds.add(match.id);
              alreadyPresentSearchIds.add(record.id);
            }
          }
          alreadyPresentSearches += alreadyPresentSearchIds.length;
        }
        // A partial backup includes empty ancestor definitions for placement.
        // Only explicitly exported memberships may replace a local group's members.
        final selectionOnlyAncestors = partialBookmarkSelection == null
            ? const <String>{}
            : incomingIds.difference(
                partialBookmarkSelection.resolve(itemPresentation.descriptor),
              );
        final mergeOnly = {
          if (manifest.id == 'bookmarks') ...[
            'group:$defaultBookmarkGroupId',
            'ungrouped',
            ...selectionOnlyAncestors.where(localIds.contains),
          ],
        };
        final items = switch (wrapper.preparedData) {
          final List<BooruConfig> profiles => _profilePlanningItems(
            profiles,
            wrapper._localSnapshot! as List<BooruConfig>,
            manifest.itemRecommendedActions,
          ),
          _ => [
            for (final itemId in incomingIds)
              if (!(manifest.id == followingTopicsBackupSourceId &&
                  itemId.startsWith('search:') &&
                  alreadyPresentSearchIds.contains(itemId.substring(7))))
                ImportItemPlanningInput(
                  id: itemId,
                  matchingItemId: localIds.contains(itemId) ? itemId : null,
                  compatibleTargetIds: localIds.difference({itemId}),
                  recommendedAction: mergeOnly.contains(itemId)
                      ? ImportAction.merge
                      : manifest.itemRecommendedActions[itemId],
                  availableActions: mergeOnly.contains(itemId)
                      ? const {ImportAction.merge, ImportAction.skip}
                      : manifest.id == followingTopicsBackupSourceId &&
                            itemId.startsWith('search:')
                      ? const {ImportAction.copy, ImportAction.skip}
                      : null,
                  fallbackAction: mergeOnly.contains(itemId)
                      ? ImportAction.merge
                      : manifest.id == followingTopicsBackupSourceId &&
                            itemId.startsWith('search:')
                      ? ImportAction.copy
                      : null,
                ),
          ],
        };
        planning.add(
          ImportSourcePlanningInput(
            id: manifest.id,
            kind: isCollection
                ? ImportSourceKind.collection
                : ImportSourceKind.value,
            selectionComplete: selectionComplete,
            recommendedAction:
                manifest.recommendedAction ??
                (full && selectionComplete ? ImportAction.replace : null),
            availableActions: skipIncompleteValue
                ? const {ImportAction.skip}
                : null,
            fallbackAction: skipIncompleteValue ? ImportAction.skip : null,
            items: items,
          ),
        );
        wrappers[source.id] = wrapper;
        preflightSnapshots.add(
          SourcePreflightSnapshot(
            sourceId: source.id,
            revisionToken: capturedRevision,
            rollbackBytes: wrapper.preflightRollbackBytes,
            errors: integrityIssues,
            warnings: [
              if (wrapper.preparedData case final List<BooruConfig> profiles)
                for (final profile in profiles)
                  for (final code in profile.optionWarnings)
                    ImportPlanIssue(
                      code: code,
                      sourceId: 'profiles',
                      itemId: profile.id,
                    ),
            ],
          ),
        );
      }
      if (package.localMedia case final media?) {
        final library = await ref.read(localMediaLibraryProvider.future);
        if (_disposed || revision != _planningRevision) return;
        if (library == null) throw StateError('Local Media is unavailable');
        final revisionToken = library.backupRevision;
        final incomingDatabaseBytes = await media.database.length();
        final preview = await library.previewBackupRestore(media.inventory);
        if (_disposed || revision != _planningRevision) return;
        localMedia = LocalMediaPackagePreview(
          library: library,
          package: media,
          preview: preview,
          revision: revisionToken,
          localDatabaseBytes: library.backupDatabaseBytes,
          incomingDatabaseBytes: incomingDatabaseBytes,
        );
        planning.add(
          const ImportSourcePlanningInput(
            id: localMediaBackupSourceId,
            kind: ImportSourceKind.value,
            recommendedAction: ImportAction.merge,
            availableActions: {
              ImportAction.merge,
              ImportAction.replace,
              ImportAction.skip,
            },
          ),
        );
      }
      if (wrappers['profiles'] == null) {
        final source = registry.getSource('profiles');
        if (source == null) {
          throw StateError('Profile import source is unavailable');
        }
        final wrapper = PackageTransactionSource(
          source: source,
          incomingPath: null,
          fs: ref.read(appFileSystemProvider),
          ref: ref,
          credentialsIncluded: false,
        );
        final capturedRevision = await ref
            .read(dataMutationCoordinatorProvider)
            .runExclusive(() async {
              await wrapper.captureLocalSnapshot();
              await wrapper.measureRollback();
              return wrapper.revisionToken();
            });
        wrappers[source.id] = wrapper;
        preflightSnapshots.add(
          SourcePreflightSnapshot(
            sourceId: source.id,
            revisionToken: capturedRevision,
            rollbackBytes: wrapper.preflightRollbackBytes,
          ),
        );
      }
      if (_disposed || revision != _planningRevision) return;
      _localMedia = localMedia;
      _sources = wrappers;
      _preflightSnapshots = preflightSnapshots;
      final planned = const ImportPlanner().plan(planning);
      final proposed = containsCredentials
          ? ProposedImportPlan(
              sources: planned.sources,
              warnings: [
                ...planned.warnings,
                ...unsupportedSourceIssues,
                const ImportPlanIssue(
                  code: 'credentials_included',
                  sourceId: 'profiles',
                ),
              ],
              errors: planned.errors,
            )
          : ProposedImportPlan(
              sources: planned.sources,
              warnings: [...planned.warnings, ...unsupportedSourceIssues],
              errors: planned.errors,
            );
      final resolved = _retainImportChoices(proposed, previous);
      final dependencies = await _profileDependencies(resolved);
      if (_disposed || revision != _planningRevision) return;
      final completed = await _preflightWithDependencies(
        proposed,
        resolved,
        dependencies,
      );
      if (_disposed || revision != _planningRevision) return;
      _completedPreflight = completed;
      state = ImportFlowState(
        status: ImportFlowStatus.review,
        planRefreshed: path == null,
        proposed: proposed,
        resolved: resolved,
        preflight: _acknowledgementGate(completed),
        profileMappings: dependencies.mappings,
        profileNames: {
          for (final profile in dependencies.projectedProfiles)
            profile.id: profile.name,
        },
        itemLabels: Map.unmodifiable(itemLabels),
        itemPresentations: Map.unmodifiable(itemPresentations),
        alreadyPresentSearches: alreadyPresentSearches,
        createdAt: package.manifest.createdAt,
        exporterVersion: package.manifest.appVersion,
        containsCredentials: containsCredentials,
        localMediaItems: _localMedia?.package.inventory.entries.length,
      );
    } catch (error, stackTrace) {
      if (_disposed || revision != _planningRevision) return;
      final failedPackage = _package;
      _package = null;
      await failedPackage?.dispose();
      if (_disposed || revision != _planningRevision) return;
      ref
          .read(loggerProvider)
          .handledError(
            'Import',
            'preflight',
            error: error,
            stackTrace: stackTrace,
            outcome: 'import_not_started',
          );
      state = ImportFlowState(status: ImportFlowStatus.error, error: error);
    }
  }

  void replaceSource(ResolvedImportSource source) {
    if (state.status != ImportFlowStatus.review) return;
    final resolved = state.resolved?.replaceSource(source);
    if (state.proposed == null ||
        resolved == null ||
        resolved == state.resolved) {
      return;
    }
    _schedulePreview(resolved);
  }

  void chooseProfileMapping(ProfileSiteKey key, String profileId) {
    if (state.status != ImportFlowStatus.review) return;
    if (_profileChoices[key] == profileId) return;
    _profileChoices[key] = profileId;
    final resolved = state.resolved;
    if (state.proposed == null || resolved == null) return;
    _schedulePreview(resolved);
  }

  void _schedulePreview(ResolvedImportPlan resolved) {
    final revision = ++_planningRevision;
    _warningsAcknowledged = false;
    _completedPreflight = null;
    state = state.copyWith(resolved: resolved, previewPending: true);
    final previous = _planningTail;
    final next = previous == null
        ? _replan(resolved, revision)
        : previous.then((_) => _replan(resolved, revision));
    _planningTail = next;
    unawaited(next);
  }

  Future<void> _replan(ResolvedImportPlan resolved, int revision) async {
    if (_disposed || revision != _planningRevision) return;
    final package = _package!;
    await package.read(
      () => _progress(revision).run(() => _refreshPreview(resolved, revision)),
    );
  }

  Future<void> _refreshPreview(
    ResolvedImportPlan resolved,
    int revision,
  ) async {
    ImportProgress.current?.show(ImportProgressPhase.preparing);
    try {
      final dependencies = await _profileDependencies(resolved);
      if (_disposed || revision != _planningRevision) return;
      final completed = await _preflightWithDependencies(
        state.proposed!,
        resolved,
        dependencies,
      );
      if (_disposed || revision != _planningRevision) return;
      _completedPreflight = completed;
      state = state.copyWith(
        previewPending: false,
        preflight: _acknowledgementGate(completed),
        profileMappings: dependencies.mappings,
        profileNames: {
          for (final profile in dependencies.projectedProfiles)
            profile.id: profile.name,
        },
      );
    } catch (error, stack) {
      if (_disposed || revision != _planningRevision) return;
      ref
          .read(loggerProvider)
          .handledError(
            'Import',
            'preview',
            error: error,
            stackTrace: stack,
            outcome: 'apply_disabled',
          );
      state = state.copyWith(
        previewPending: false,
        preflight: ImportPreflightResult(
          warnings: const [],
          errors: const [
            ImportPlanIssue(code: 'preview_failed', sourceId: 'package'),
          ],
          summary: state.preflight?.summary ?? const PlannedChangeSummary(),
        ),
      );
    }
  }

  ImportPreflightResult _acknowledgementGate(ImportPreflightResult completed) {
    final errors = [
      ...completed.errors,
      if (completed.requiresWarningAcknowledgement && !_warningsAcknowledged)
        const ImportPlanIssue(
          code: 'warnings_not_acknowledged',
          sourceId: 'package',
        ),
    ];
    return ImportPreflightResult(
      warnings: completed.warnings,
      errors: errors,
      summary: completed.summary,
      sourceSummaries: completed.sourceSummaries,
      validatedPlan: errors.isEmpty ? completed.validatedPlan : null,
    );
  }

  void acknowledgeWarnings(bool value) {
    if (state.previewPending || _completedPreflight == null) return;
    _warningsAcknowledged = value;
    state = state.copyWith(
      preflight: _acknowledgementGate(_completedPreflight!),
    );
  }

  Future<T> _withDataLock<T>(
    Future<T> Function() operation, {
    required bool bookmarks,
  }) => bookmarks
      ? ref.read(bookmarkProvider.notifier).runWithLibrary(operation)
      : ref.read(dataMutationCoordinatorProvider).runExclusive(operation);

  Future<void> apply(
    BuildContext? context, {
    ValidatedImportPlan? confirmedLocalMediaReplace,
  }) => _progress(_planningRevision).run(
    () => _apply(context, confirmedLocalMediaReplace),
  );

  Future<void> _apply(
    BuildContext? context,
    ValidatedImportPlan? confirmedLocalMediaReplace,
  ) async {
    if (state.status != ImportFlowStatus.review || state.previewPending) return;
    final validated = state.preflight?.validatedPlan;
    if (validated == null) return;
    final streamed = _sources['bookmarks']?.streamedBookmarks != null;
    final appliesBookmarks = validated.plan.sources.any(
      (source) =>
          source.id == 'bookmarks' && source.action != ImportAction.skip,
    );
    final mediaChoice = validated.plan.sources
        .where(
          (source) => source.id == localMediaBackupSourceId,
        )
        .firstOrNull
        ?.action;
    if (mediaChoice == ImportAction.replace &&
        validated != confirmedLocalMediaReplace) {
      return;
    }
    final keepAlive = ref.keepAlive();
    final appliesMedia =
        mediaChoice == ImportAction.merge ||
        mediaChoice == ImportAction.replace;
    final media = appliesMedia ? _localMedia! : null;
    final cancellation = appliesMedia ? LocalMediaCancellation() : null;
    _localMediaCancellation = cancellation;
    state = state.copyWith(
      status: ImportFlowStatus.importing,
      canCancelLocalMedia: appliesMedia,
    );
    ImportProgress.current?.show(ImportProgressPhase.checkpoint);
    try {
      await _withDataLock(
        () async {
          for (final sourcePlan in validated.plan.sources) {
            if (sourcePlan.action != ImportAction.skip) {
              await _sources[sourcePlan.id]?.prepare(context);
            }
          }
          final fs = ref.read(appFileSystemProvider);
          final root = await fs.getAppStoragePath();
          final transactions = <String, ImportTransactionSource>{..._sources};
          if (media != null) {
            transactions[localMediaBackupSourceId] =
                LocalMediaTransactionSource(
                  library: media.library,
                  package: media.package,
                  mode: mediaChoice == ImportAction.replace
                      ? LocalMediaRestoreMode.replace
                      : LocalMediaRestoreMode.merge,
                  cancellation: cancellation!,
                  onPrepared: () {
                    state = state.copyWith(canCancelLocalMedia: false);
                  },
                );
          }
          Future<void> commit() => ref
              .read(importCoordinatorProvider)
              .apply(
                plan: validated,
                transaction: ImportTransaction(
                  store: ImportJournalStore(
                    fs: fs,
                    rootPath: '$root/import_transactions',
                  ),
                  fs: fs,
                ),
                sources: Map.unmodifiable(transactions),
              );
          Future<void> applyPackage() async {
            if (media == null) {
              await commit();
              return;
            }
            await media.library.withBackupLock(() async {
              if (media.library.backupRevision != media.revision) {
                throw const StaleImportPlanException({
                  localMediaBackupSourceId,
                });
              }
              await commit();
              media.library.notifyBackupRestore(
                replaced: mediaChoice == ImportAction.replace,
              );
            });
          }

          if (streamed && appliesBookmarks) {
            await performanceRecorder.measureAsync(
              PerfOperation.bookmarkTransferApply,
              applyPackage,
            );
          } else {
            await applyPackage();
          }
          for (final sourcePlan in validated.plan.sources) {
            if (sourcePlan.action != ImportAction.skip &&
                !(streamed && sourcePlan.id == 'bookmarks')) {
              await _sources[sourcePlan.id]?.restart();
            }
          }
        },
        bookmarks: appliesBookmarks && !streamed,
      );
      if (appliesBookmarks && streamed) {
        await performanceRecorder.measureAsync(
          PerfOperation.bookmarkTransferRefresh,
          _sources['bookmarks']!.restart,
        );
      }
      if (streamed || _package?.localMedia != null) {
        await _package?.dispose();
        _package = null;
      }
      state = state.copyWith(
        status: ImportFlowStatus.complete,
        bookmarkRefreshFailed:
            _sources['bookmarks']?.bookmarkRefreshFailed ?? false,
      );
    } on StaleImportPlanException {
      // The original clipboard/received file may be gone; keep using verified staged parts.
      await _load(null);
    } catch (error, stackTrace) {
      final logger = ref.read(loggerProvider);
      logger.handledError(
        'Import',
        'apply_transaction',
        error: error is ImportRollbackException ? error.importError : error,
        stackTrace: stackTrace,
        outcome: error is ImportRollbackException
            ? 'rollback_failed'
            : 'import_not_completed',
      );
      if (error is ImportRollbackException) {
        // Keep recovery failures distinct without exposing source IDs or paths.
        for (final failure in error.rollbackErrors.take(3)) {
          logger.handledError(
            'Import',
            'rollback',
            error: failure,
            outcome: 'recovery_required',
          );
        }
      }
      if (error is LocalMediaCancelled) {
        state = state.copyWith(
          status: ImportFlowStatus.review,
          canCancelLocalMedia: false,
        );
        await _load(null);
        return;
      }
      state = state.copyWith(
        status: ImportFlowStatus.error,
        error: error,
        canCancelLocalMedia: false,
      );
      if (streamed || _package?.localMedia != null) {
        await _package?.dispose();
        _package = null;
        if (error is ImportRollbackException) {
          ref.invalidate(importRecoveryProvider);
        }
      }
    } finally {
      _localMediaCancellation = null;
      keepAlive.close();
    }
  }

  Future<ImportPreflightResult> _preflightWithDependencies(
    ProposedImportPlan proposed,
    ResolvedImportPlan resolved,
    ProfileDependencyPlan dependencies,
  ) async {
    final resolvedMappings = <ProfileReferenceKey, String>{};
    for (final mapping in dependencies.mappings) {
      final id = mapping.profileId;
      if (id != null) {
        for (final reference in mapping.references) {
          resolvedMappings[ProfileReferenceKey.fromReference(reference)] = id;
        }
      }
    }
    for (final source in _sources.values) {
      source.profileMappings = resolvedMappings;
      source.explicitBookmarkProfileMappings = {
        for (final mapping in dependencies.mappings)
          if (_profileChoices.containsKey(mapping.siteKey))
            for (final reference in mapping.references)
              ProfileReferenceKey.fromReference(reference),
      };
      if (source.id == 'profiles') {
        source.copyProfileIds = Map.unmodifiable(_copyProfileIds);
      }
    }
    final resolvedById = {
      for (final source in resolved.sources) source.id: source,
    };
    final sources = _sources;
    final package = _package!;
    Future<PlannedChangeSummary?> project(ResolvedImportSource resolution) {
      final source = sources[resolution.id]!;
      return source.streamedBookmarks == null
          ? source.plannedChanges(resolution)
          : package.read(() => source.plannedChanges(resolution));
    }

    final snapshots = [
      for (final snapshot in _preflightSnapshots)
        SourcePreflightSnapshot(
          sourceId: snapshot.sourceId,
          revisionToken: snapshot.revisionToken,
          summary: switch (resolvedById[snapshot.sourceId]) {
            final resolution? => await project(resolution),
            null => snapshot.summary,
          },
          warnings: snapshot.warnings,
          errors: snapshot.errors,
          rollbackBytes: snapshot.rollbackBytes,
        ),
    ];
    return const ImportPreflight().validate(
      proposed: proposed,
      resolved: resolved,
      sources: [
        ...snapshots,
        if (_localMedia case final media?)
          media.project(resolvedById[localMediaBackupSourceId]!.action),
        if (dependencies.errors.isNotEmpty)
          SourcePreflightSnapshot(
            sourceId: 'profile_dependencies',
            revisionToken: 'profile_dependencies',
            errors: dependencies.errors,
          ),
      ],
      availableBytes: _availableBytes,
      stagingBytes: _stagingBytes,
      warningsAcknowledged: true,
    );
  }

  Future<ProfileDependencyPlan> _profileDependencies(
    ResolvedImportPlan resolved,
  ) async {
    ImportProgress.current?.show(ImportProgressPhase.preparing);
    dependencyPlanningRuns++;
    final resolvedById = {
      for (final source in resolved.sources) source.id: source,
    };
    final importedProfiles = switch (_sources['profiles']?.preparedData) {
      final List<BooruConfig> profiles => profiles,
      _ => const <BooruConfig>[],
    };
    final references = <BackupProfileReference>[];
    final optionalReferences = <BackupProfileReference>[];
    final dependentSources = <ProfileReferenceKey, Set<String>>{};
    void addReference(BackupProfileReference reference, String sourceId) {
      references.add(reference);
      dependentSources
          .putIfAbsent(ProfileReferenceKey.fromReference(reference), () => {})
          .add(sourceId);
    }

    if ((_sources['bookmarks']?.streamedBookmarks, resolvedById['bookmarks'])
        case (final streamed?, final resolution?)) {
      optionalReferences.addAll(
        await _package!.read(() => streamed.profileReferences(resolution)),
      );
      if (ImportProgress.current?.cancelled ?? false) {
        throw const FormatException('Import preview was superseded');
      }
    } else if ((_sources['bookmarks']?.preparedData, resolvedById['bookmarks'])
        case (
          final BookmarkBackupData data,
          final resolution?,
        )) {
      for (final record in selectedProfileRecords(data, resolution)) {
        optionalReferences.add(bookmarkRecordProfileReference(record));
      }
    }
    if (resolvedById[followingTopicsBackupSourceId]?.action !=
        ImportAction.skip) {
      switch (_sources[followingTopicsBackupSourceId]?.preparedData) {
        case final FollowingTopicBackupData data:
          final resolution = resolvedById[followingTopicsBackupSourceId]!;
          final actions = {
            for (final item in resolution.items) item.id: item.action,
          };
          final folders = {
            for (final item in resolution.items)
              if (item.id.startsWith('folder:'))
                item.id.substring(7): CollectionImportAction(
                  itemId: item.id.substring(7),
                  action: item.action,
                ),
          };
          final selected = data.records
              .where(
                (record) =>
                    resolution.action == ImportAction.replace ||
                    (actions['search:${record.id}'] != ImportAction.skip &&
                        !followingTopicFolderSkipped(data, record.id, folders)),
              )
              .map((record) => record.profile);
          for (final reference in selected) {
            addReference(reference, followingTopicsBackupSourceId);
          }
      }
    }
    if (resolvedById[topicFeedsBackupSourceId]?.action != ImportAction.skip) {
      switch (_sources[topicFeedsBackupSourceId]?.preparedData) {
        case final TopicFeedBackupData data:
          final resolution = resolvedById[topicFeedsBackupSourceId]!;
          final selected = data.feeds
              .where(
                (feed) => _includesDependencyItem(
                  resolution,
                  'feed:${feed.id}',
                ),
              )
              .map((feed) => feed.profile);
          for (final reference in selected) {
            addReference(reference, topicFeedsBackupSourceId);
          }
      }
    }
    final profileResolution = resolvedById['profiles'];
    if (profileResolution != null) {
      for (final item in profileResolution.items) {
        if (item.action != ImportAction.copy ||
            !item.id.startsWith('profile:')) {
          continue;
        }
        final exportedId = item.id.substring('profile:'.length);
        _copyProfileIds.putIfAbsent(exportedId, createProfileId);
      }
    }
    return const ProfileDependencyPlanner().plan(
      references: references,
      optionalReferences: optionalReferences,
      dependentSources: dependentSources,
      localProfiles:
          _sources['profiles']?._localSnapshot as List<BooruConfig>? ??
          ref.read(booruConfigProvider),
      importedProfiles: importedProfiles,
      profileResolution: profileResolution,
      copyIds: _copyProfileIds,
      credentialsIncluded: _sources['profiles']?.credentialsIncluded ?? false,
      choices: _profileChoices,
    );
  }

  bool _includesDependencyItem(
    ResolvedImportSource source,
    String itemId,
  ) {
    if (source.action == ImportAction.replace) return true;
    for (final item in source.items) {
      if (item.id == itemId) return item.action != ImportAction.skip;
    }
    return false;
  }
}

Set<String> _incomingItemIds(
  Object? data,
  ExportNodeSelection selection,
) => switch (selection.kind) {
  ExportNodeSelectionKind.explicit => selection.childIds,
  ExportNodeSelectionKind.all => importedItemIds(data),
};

List<ImportItemPlanningInput> _profilePlanningItems(
  List<BooruConfig> imported,
  List<BooruConfig> local,
  Map<String, ImportAction> recommendations,
) => [
  for (final profile in imported)
    _profilePlanningItem(profile, local, recommendations),
];

ImportItemPlanningInput _profilePlanningItem(
  BooruConfig imported,
  List<BooruConfig> local,
  Map<String, ImportAction> recommendations,
) {
  final id = 'profile:${imported.id}';
  final candidates = portableProfileMatches(imported, local);
  final sameId = candidates.where((profile) => profile.id == imported.id);
  final match = sameId.length == 1
      ? sameId.single
      : candidates.length == 1
      ? candidates.single
      : null;
  if (match != null) {
    final targetId = 'profile:${match.id}';
    return ImportItemPlanningInput(
      id: id,
      matchingItemId: targetId,
      compatibleTargetIds: {targetId},
      availableActions: const {
        ImportAction.update,
        ImportAction.copy,
        ImportAction.skip,
      },
      defaultTargetId: targetId,
      recommendedAction: recommendations[id],
    );
  }
  if (candidates.length > 1) {
    return ImportItemPlanningInput(
      id: id,
      compatibleTargetIds: {
        for (final candidate in candidates) 'profile:${candidate.id}',
      },
      availableActions: const {
        ImportAction.update,
        ImportAction.copy,
        ImportAction.skip,
      },
      targetRequiredActions: const {ImportAction.update},
      fallbackAction: ImportAction.update,
      recommendedAction: recommendations[id],
    );
  }
  return ImportItemPlanningInput(
    id: id,
    availableActions: const {ImportAction.copy, ImportAction.skip},
    fallbackAction: ImportAction.copy,
    recommendedAction: recommendations[id],
  );
}

ResolvedImportPlan _retainImportChoices(
  ProposedImportPlan proposed,
  ResolvedImportPlan? previous,
) {
  if (previous == null) return proposed.resolveDefaults();
  final oldSources = {for (final source in previous.sources) source.id: source};
  final defaults = proposed.resolveDefaults();
  return ResolvedImportPlan(
    sources: [
      for (final (index, source) in proposed.sources.indexed)
        ResolvedImportSource(
          id: source.id,
          action:
              source.availableActions.contains(oldSources[source.id]?.action)
              ? oldSources[source.id]!.action
              : source.defaultAction,
          items: [
            for (final (itemIndex, item) in source.items.indexed)
              (() {
                final old = oldSources[source.id]?.items
                    .where((old) => old.id == item.id)
                    .firstOrNull;
                if (old == null ||
                    !item.availableActions.contains(old.action)) {
                  return defaults.sources[index].items[itemIndex];
                }
                final targetRequired =
                    old.action == ImportAction.mergeIntoTarget ||
                    item.targetRequiredActions.contains(old.action);
                if (targetRequired &&
                    !item.compatibleTargetIds.contains(old.targetId)) {
                  return defaults.sources[index].items[itemIndex];
                }
                return old;
              })(),
          ],
        ),
    ],
  );
}

final class PackageTransactionSource implements ImportTransactionSource {
  PackageTransactionSource({
    required this.source,
    required this.incomingPath,
    required this.fs,
    required this.ref,
    required this.credentialsIncluded,
    this.recoverReleasedBookmarks,
    this.streamedBookmarks,
    this.preparationCancelled,
  });

  final BackupDataSource source;
  final String? incomingPath;
  final AppFileSystem fs;
  final Ref ref;
  final Future<bool> Function(BookmarkBackupData)? recoverReleasedBookmarks;
  final BookmarkTransferImport? streamedBookmarks;
  final bool Function()? preparationCancelled;
  var _restoredBeforeBookmarkActivation = false;
  var _streamedRollbackSynced = false;
  bool credentialsIncluded;
  Map<ProfileReferenceKey, String> profileMappings = const {};
  Set<ProfileReferenceKey> explicitBookmarkProfileMappings = const {};
  Map<String, String> copyProfileIds = const {};
  ImportPreparation? _preparation;
  Object? _localSnapshot;
  Object? _incomingComparable;
  SearchRuntimeSnapshot? _searchRuntimeSnapshot;
  var preflightRollbackBytes = 0;
  var bookmarkRefreshFailed = false;
  BookmarkBackupData? _streamedMetadata;
  bool? streamedHasUngrouped;
  Map<String, int>? streamedMembershipCounts;

  Object? get preparedData => _streamedMetadata ?? _preparation?.preparedData;

  Future<BookmarkHiveRepository> _transferStore() async {
    final repository = await ref.read(bookmarkRepoProvider.future);
    if (repository is! BookmarkHiveRepository) {
      throw StateError('Streamed Bookmark imports require the Hive repository');
    }
    return repository;
  }

  @override
  String get id => source.id;

  Future<void> prepare(BuildContext? context) async {
    if (streamedBookmarks case final streamed?) {
      if (_streamedMetadata != null) return;
      // Initialize in this zone before the source-wide coordinator is taken.
      await _transferStore();
      final metadata = await runImportWorker(
        streamed.incoming.readReviewMetadata,
      );
      _streamedMetadata = metadata.groups;
      streamedHasUngrouped = metadata.hasUngrouped;
      streamedMembershipCounts = metadata.counts;
      return;
    }
    final capability = source.capabilities.file;
    if (capability == null) {
      throw StateError('Source $id cannot import files');
    }
    final path = incomingPath;
    if (path == null && id == 'profiles') return;
    if (path == null) throw StateError('Source $id has no incoming payload');
    _preparation = await capability.prepareImport(path, context);
    _projectionKey = null;
    _projection = null;
  }

  Future<void> captureLocalSnapshot() async {
    _projectionKey = null;
    _projection = null;
    if (streamedBookmarks case final streamed?) {
      final store = await _transferStore();
      await streamed.previous.capture(
        store,
        streamed.codec,
        cancelled: preparationCancelled ?? () => false,
      );
      final db = streamed.previous.open(preimage: true);
      try {
        _localSnapshot = BookmarkImportLocalSnapshot(
          groups: BookmarkTransferDatabase.groupDefinitions(db),
        );
      } finally {
        db.close();
      }
      return;
    }
    switch (id) {
      case 'profiles':
        _localSnapshot = (await ref.read(booruConfigRepoProvider).getAll())
            .toList();
      case 'bookmarks':
        final library = ref.read(bookmarkProvider.notifier);
        final bookmarkRepository = await library.bookmarkRepository;
        final groupRepository = await library.bookmarkGroupRepository;
        ImageUrlResolver resolver(int? booruId) =>
            ref.read(bookmarkUrlResolverProvider(booruId));
        final records = groupRepository is UnifiedBookmarkOrganization
            ? await unifiedBookmarkStorage(bookmarkRepository)?.readAll()
            : null;
        _localSnapshot = BookmarkImportLocalSnapshot(
          records: records,
          pools: await groupRepository.getPoolBookmarks(),
          bookmarks:
              records?.whereType<PostBookmark>() ??
              await bookmarkRepository.getAllBookmarksOrThrow(
                imageUrlResolver: resolver,
              ),
          groups: await groupRepository.getGroups(),
          folders: await groupRepository.getFolders(),
        );
      case followingTopicsBackupSourceId:
        final snapshot = await _captureSearchRuntimeSnapshot();
        _localSnapshot = FollowingTopicImportLocalSnapshot(
          searches: snapshot.searches,
          organization: snapshot.organization,
          feeds: snapshot.feeds,
        );
      case topicFeedsBackupSourceId:
        final snapshot = await _captureSearchRuntimeSnapshot();
        _localSnapshot = TopicFeedImportLocalSnapshot(
          searches: snapshot.searches,
          feeds: snapshot.feeds,
        );
      default:
        switch (source) {
          case final JsonBackupSource jsonSource:
            _localSnapshot = jsonSource.handler.encode(
              await jsonSource.dataGetter(),
            );
            _incomingComparable = jsonSource.handler.encode(preparedData);
          case final SqliteBackupSource sqliteSource:
            _localSnapshot = (await _fileDigest(
              await sqliteSource.dbPathGetter(),
            )).toString();
            _incomingComparable = (await _fileDigest(incomingPath!)).toString();
          default:
            throw StateError('Unsupported import source: $id');
        }
    }
  }

  Future<SearchRuntimeSnapshot> _captureSearchRuntimeSnapshot() async {
    final existing = _searchRuntimeSnapshot;
    if (existing != null) return existing;
    final repository = await ref.read(
      followingTopicRepositoryProvider.future,
    );
    return _searchRuntimeSnapshot = await SearchRuntimeSnapshotService(
      repository,
    ).capture();
  }

  Object? _projectionKey;
  Future<PlannedChangeSummary?>? _projection;
  var projectionRuns = 0;

  Future<PlannedChangeSummary?> plannedChanges(
    ResolvedImportSource resolution,
  ) {
    final mappings = Map<ProfileReferenceKey, String>.unmodifiable(
      profileMappings,
    );
    final explicit = Set<ProfileReferenceKey>.unmodifiable(
      explicitBookmarkProfileMappings,
    );
    final copies = Map<String, String>.unmodifiable(copyProfileIds);
    final key = [resolution, mappings, explicit, copies];
    if (const DeepCollectionEquality().equals(_projectionKey, key) &&
        _projection != null) {
      return _projection!;
    }
    _projectionKey = key;
    _projection = null;
    projectionRuns++;
    if (streamedBookmarks case final streamed?) {
      return _projection = () async {
        final store = await _transferStore();
        return streamed.plan(
          resolution: resolution,
          mappings: mappings,
          explicitMappings: explicit,
          receivedGroupIds: (await store.readMirrorState()).owners.keys.toSet(),
        );
      }();
    }
    final task = _ImportProjectionTask(
      id: id,
      local: _localSnapshot,
      incoming: preparedData,
      comparable: _incomingComparable,
      resolution: resolution,
      credentialsIncluded: credentialsIncluded,
      mappings: mappings,
      explicitMappings: explicit,
      copies: copies,
      codec: id == 'bookmarks'
          ? detachBookmarkRecordCodec(
              ((source as JsonBackupSource).handler as BookmarkBackupCodec)
                  .records,
            )
          : const StoredBookmarkCodec(),
    );
    return _projection = Isolate.run(task.project);
  }

  @override
  Future<String> revisionToken() async {
    if (streamedBookmarks != null) {
      return (await (await _transferStore()).readRevision()).toString();
    }
    final digest = switch (source) {
      final JsonBackupSource jsonSource => sha256.convert(
        utf8.encode(await jsonSource.encodeRevisionSnapshot()),
      ),
      final SqliteBackupSource sqliteSource => await _fileDigest(
        await sqliteSource.dbPathGetter(),
      ),
      _ => throw StateError('Unsupported import source: $id'),
    };
    return digest.toString();
  }

  Future<Digest> _fileDigest(String path) async {
    if (!await fs.fileExists(path)) return sha256.convert(const []);
    return sha256.bind(fs.openRead(path)).first;
  }

  Future<void> measureRollback() async {
    if (streamedBookmarks case final streamed?) {
      preflightRollbackBytes = await fs.fileSize(streamed.previous.path);
      return;
    }
    if (_isSearchRuntimeSource) {
      final snapshot = await _captureSearchRuntimeSnapshot();
      preflightRollbackBytes = utf8
          .encode(const SearchRuntimeSnapshotCodec().encode(snapshot))
          .length;
      return;
    }
    preflightRollbackBytes = switch (source) {
      final JsonBackupSource jsonSource => await () async {
        final encoded = await jsonSource.encodeRollbackSnapshot();
        await jsonSource.prepareRollback(encoded);
        return utf8.encode(encoded).length;
      }(),
      final SqliteBackupSource sqliteSource => await () async {
        final path = await sqliteSource.dbPathGetter();
        return await fs.fileExists(path) ? await fs.fileSize(path) : 0;
      }(),
      _ => 0,
    };
  }

  @override
  Future<void> captureRollback(String outputPath) async {
    if (streamedBookmarks case final streamed?) {
      final progress = ImportProgress.current;
      final input = streamed.previous.path;
      if (progress == null) {
        await fs.copyFile(input, outputPath);
        return;
      }
      final total = await fs.fileSize(input);
      var copied = 0;
      progress.show(ImportProgressPhase.checkpoint, total: total);
      final sink = await fs.openWrite(outputPath);
      try {
        await sink.addStream(
          fs.openRead(input).map((bytes) {
            copied += bytes.length;
            progress.show(
              ImportProgressPhase.checkpoint,
              completed: copied,
              total: total,
            );
            return bytes;
          }),
        );
      } finally {
        await sink.close();
      }
      return;
    }
    if (_isSearchRuntimeSource) {
      final repository = await ref.read(
        followingTopicRepositoryProvider.future,
      );
      final snapshot = await SearchRuntimeSnapshotService(
        repository,
      ).capture();
      await fs.writeString(
        outputPath,
        const SearchRuntimeSnapshotCodec().encode(snapshot),
      );
      return;
    }
    switch (source) {
      case final JsonBackupSource jsonSource:
        final encoded = await jsonSource.encodeRollbackSnapshot();
        await jsonSource.prepareRollback(encoded);
        await fs.writeString(outputPath, encoded);
      case final SqliteBackupSource sqliteSource:
        final dbPath = await sqliteSource.dbPathGetter();
        if (await fs.fileExists(dbPath)) {
          await fs.copyFile(dbPath, outputPath);
        } else {
          await fs.writeBytes(outputPath, Uint8List(0));
        }
      default:
        throw StateError('Unsupported import source: $id');
    }
  }

  @override
  Future<void> durableSync() async {
    if (_streamedRollbackSynced) return;
    if (streamedBookmarks != null) {
      await (await _transferStore()).durableSync();
      return;
    }
    if (id == 'bookmarks' && !_restoredBeforeBookmarkActivation) {
      await unifiedBookmarkStorage(
        await ref.read(bookmarkProvider.notifier).bookmarkRepository,
      )?.durableSync();
    }
    final durability = ImportSourceDurability(fs);
    switch (source) {
      case final JsonBackupSource _:
        await durability.syncHiveSource(id);
      case final SqliteBackupSource sqliteSource:
        await durability.syncSqliteSource(await sqliteSource.dbPathGetter());
      default:
        throw StateError('Unsupported import source: $id');
    }
  }

  @override
  Future<void> apply(ResolvedImportSource plan) async {
    if (streamedBookmarks case final streamed?) {
      final store = await _transferStore();
      await streamed.plan(
        resolution: plan,
        mappings: profileMappings,
        explicitMappings: explicitBookmarkProfileMappings,
        receivedGroupIds: (await store.readMirrorState()).owners.keys.toSet(),
        applyTo: store,
      );
      return;
    }
    final preparedData = _preparation?.preparedData;
    if (id == 'profiles' && preparedData is List<BooruConfig>) {
      await _applyProfiles(preparedData, plan);
      return;
    }
    if (id == 'bookmarks' && preparedData is BookmarkBackupData) {
      await _applyBookmarks(preparedData, plan);
      return;
    }
    if (id == followingTopicsBackupSourceId &&
        preparedData is FollowingTopicBackupData) {
      await _applyFollowingTopics(preparedData, plan);
      return;
    }
    if (id == topicFeedsBackupSourceId && preparedData is TopicFeedBackupData) {
      await _applyTopicFeeds(preparedData, plan);
      return;
    }
    await _preparation!.executeImport(deferRestart: true);
  }

  Future<void> _applyProfiles(
    List<BooruConfig> imported,
    ResolvedImportSource resolution,
  ) async {
    if (resolution.action == ImportAction.skip) return;
    final repository = ref.read(booruConfigRepoProvider);
    for (final item in resolution.items) {
      if (item.action == ImportAction.copy &&
          !copyProfileIds.containsKey(item.id.substring('profile:'.length))) {
        throw StateError('Profile copy ID missing from approved preflight');
      }
    }
    final projection = const ProfileImportProjector().project(
      imported: imported,
      local: (await repository.getAll()).toList(),
      resolution: resolution,
      credentialsIncluded: credentialsIncluded,
      copyIds: copyProfileIds,
    );
    final projected = projection.profiles.toList();
    await repository.clear();
    await repository.addAll(projected);
    await ref.read(booruConfigProvider.notifier).fetch();
  }

  Future<void> _applyFollowingTopics(
    FollowingTopicBackupData data,
    ResolvedImportSource resolution, {
    BackupProfileIdResolver? profileIdResolver,
  }) async {
    if (resolution.action == ImportAction.replace) {
      await ref.read(followingTopicsProvider.notifier).runSerializedMutation((
        repository,
      ) async {
        await FollowingTopicImportService(
          repository: repository,
          importFolderName: Translations().folders.imported_searches,
        ).replace(
          data,
          profiles: ref.read(booruConfigProvider),
          profileIdResolver: profileIdResolver ?? _profileId,
        );
      });
      return;
    }
    if (resolution.action == ImportAction.skip) return;
    final repository = await ref.read(
      followingTopicRepositoryProvider.future,
    );
    final currentFolderIds = {
      for (final folder in (await repository.getOrganization()).folders)
        folder.id,
    };
    final actions = <String, CollectionImportAction>{};
    final recordActions = <String, ImportAction>{};
    for (final item in resolution.items) {
      if (item.id.startsWith('search:')) {
        recordActions[item.id.substring(7)] = item.action;
        continue;
      }
      if (!item.id.startsWith('folder:')) continue;
      final id = item.id.substring(7);
      actions[id] = CollectionImportAction(
        itemId: id,
        action: item.action,
        targetId: _withoutPrefix(item.targetId, 'folder:'),
        destinationId:
            item.action == ImportAction.copy && currentFolderIds.contains(id)
            ? const Uuid().v4().toLowerCase()
            : null,
      );
    }
    await ref
        .read(followingTopicsProvider.notifier)
        .runSerializedMutation(
          (repository) =>
              FollowingTopicImportService(
                importFolderName: Translations().folders.imported_searches,
                repository: repository,
              ).apply(
                data,
                profiles: ref.read(booruConfigProvider),
                folderActions: actions,
                recordActions: recordActions,
                profileIdResolver: profileIdResolver ?? _profileId,
              ),
        );
  }

  Future<void> _applyTopicFeeds(
    TopicFeedBackupData data,
    ResolvedImportSource resolution, {
    BackupProfileIdResolver? profileIdResolver,
  }) async {
    if (resolution.action == ImportAction.replace) {
      await ref.read(followingTopicsProvider.notifier).runSerializedMutation((
        repository,
      ) async {
        await TopicFeedImportService(repository: repository).replace(
          data,
          profiles: ref.read(booruConfigProvider),
          profileIdResolver: profileIdResolver ?? _profileId,
        );
      });
      return;
    }
    if (resolution.action == ImportAction.skip) return;
    final repository = await ref.read(
      followingTopicRepositoryProvider.future,
    );
    final currentFeedIds = {
      for (final feed in await repository.getFeeds()) feed.id,
    };
    final actions = <String, CollectionImportAction>{};
    for (final item in resolution.items) {
      if (!item.id.startsWith('feed:')) continue;
      final id = item.id.substring(5);
      actions[id] = CollectionImportAction(
        itemId: id,
        action: item.action,
        targetId: _withoutPrefix(item.targetId, 'feed:'),
        destinationId:
            item.action == ImportAction.copy && currentFeedIds.contains(id)
            ? const Uuid().v4().toLowerCase()
            : null,
      );
    }
    await ref
        .read(followingTopicsProvider.notifier)
        .runSerializedMutation(
          (repository) =>
              TopicFeedImportService(
                repository: repository,
              ).apply(
                data,
                profiles: ref.read(booruConfigProvider),
                feedActions: actions,
                profileIdResolver: profileIdResolver ?? _profileId,
              ),
        );
  }

  String? _withoutPrefix(String? value, String prefix) => switch (value) {
    final String id when id.startsWith(prefix) => id.substring(prefix.length),
    final id => id,
  };

  String? _profileId(BackupProfileReference profile) =>
      profileMappings[ProfileReferenceKey.fromReference(profile)];

  Future<void> _applyBookmarks(
    BookmarkBackupData incoming,
    ResolvedImportSource resolution, {
    int? rollbackBookmarkVersion,
  }) async {
    final library = ref.read(bookmarkProvider.notifier);
    final bookmarkRepository = await library.bookmarkRepository;
    final groupRepository = await library.bookmarkGroupRepository;
    final localStore = groupRepository is UnifiedBookmarkOrganization
        ? unifiedBookmarkStorage(bookmarkRepository)
        : null;
    final local = localStore == null
        ? await bookmarkRepository.getAllBookmarksOrThrow(
            imageUrlResolver: (booruId) =>
                ref.read(bookmarkUrlResolverProvider(booruId)),
          )
        : await localStore.readAll();
    final mapped = rollbackBookmarkVersion != null
        ? const <int, Bookmark>{}
        : mapBookmarkImportProfiles(
            incoming: selectedProfileRecords(incoming, resolution),
            local: local,
            mappings: profileMappings,
            explicitMappings: explicitBookmarkProfileMappings,
            replace: resolution.action == ImportAction.replace,
            incomingGroups: incoming.groups,
            localGroups: resolution.action == ImportAction.replace
                ? await groupRepository.getGroups()
                : null,
            codec: ((source as JsonBackupSource).handler as BookmarkBackupCodec)
                .records,
          );
    final data = BookmarkBackupData.unified(
      records: [for (final r in incoming.records) mapped[r.id] ?? r],
      groups: incoming.groups,
      folders: incoming.folders,
    );
    ImageUrlResolver resolver(int? booruId) =>
        ref.read(bookmarkUrlResolverProvider(booruId));
    if (resolution.action == ImportAction.replace) {
      final service = BookmarkImportService(
        bookmarkRepository: bookmarkRepository,
        groupRepository: groupRepository,
        imageUrlResolver: resolver,
      );
      if (isNestedBookmarkBackup(rollbackBookmarkVersion)) {
        await service.restoreLocalSnapshot(data);
      } else {
        await service.replace(data);
      }
      return;
    }
    if (resolution.action == ImportAction.skip) return;

    final actions = {for (final item in resolution.items) item.id: item};
    final allGroupedIds = {
      for (final group in data.groups) ...group.bookmarkIds,
    };
    final ungroupedAction = actions['ungrouped']?.action;
    final chosenGroups = [
      for (final group in data.groups)
        if (actions['group:${group.id}']?.action != ImportAction.skip) group,
    ];
    final chosenBookmarkIds = {
      for (final group in chosenGroups) ...group.bookmarkIds,
      if (ungroupedAction != null && ungroupedAction != ImportAction.skip)
        for (final bookmark in data.records)
          if (!allGroupedIds.contains(bookmark.id)) bookmark.id,
    };
    final selected = BookmarkBackupData.unified(
      records: data.records.where(
        (r) => allGroupedIds.contains(r.id) || chosenBookmarkIds.contains(r.id),
      ),
      groups: data.groups,
      folders: data.folders,
    );
    final store = unifiedBookmarkStorage(bookmarkRepository);
    final currentBookmarks =
        await store?.readAll() ??
        await bookmarkRepository.getAllBookmarksOrThrow(
          imageUrlResolver: resolver,
        );
    final removeUngroupedIds = <int>{};
    if (ungroupedAction == ImportAction.update) {
      final groupedLocal = {
        for (final g in await groupRepository.getGroups()) ...g.bookmarkIds,
      };
      final incoming = {
        for (final r in selected.records)
          if (!allGroupedIds.contains(r.id)) ?bookmarkContentIdentity(r),
      };
      removeUngroupedIds.addAll(
        currentBookmarks
            .where(
              (r) =>
                  !groupedLocal.contains(r.id) &&
                  !incoming.contains(bookmarkContentIdentity(r)),
            )
            .map((r) => r.id),
      );
    }
    final planned = const BookmarkImportPlanner().plan(
      data: selected,
      currentBookmarks: currentBookmarks,
      currentGroups: await groupRepository.getGroups(),
    );
    final resolvedGroups = {
      for (final group in planned.groups)
        group.id: group.resolveAction(
          actions['group:${group.id}']?.action ??
              (group.conflicts ? ImportAction.update : ImportAction.copy),
          targetId: _groupId(actions['group:${group.id}']?.targetId),
          destinationId:
              actions['group:${group.id}']?.action == ImportAction.copy &&
                  group.conflicts
              ? const Uuid().v4().toLowerCase()
              : group.id,
        ),
    };
    await BookmarkImportService(
      importFolderName: Translations().folders.imported_groups,
      bookmarkRepository: bookmarkRepository,
      groupRepository: groupRepository,
      imageUrlResolver: resolver,
    ).apply(
      planned.resolveActions(resolvedGroups),
      removeIds: removeUngroupedIds,
    );
    if (store != null && groupRepository is UnifiedBookmarkOrganization) return;
    final mappedByIdentity = {
      for (final bookmark in selected.bookmarks)
        bookmark.transferIdentity: ?bookmark.post.origin.profileIdHint,
    };
    for (final bookmark in await bookmarkRepository.getAllBookmarksOrThrow(
      imageUrlResolver: resolver,
    )) {
      final hint = mappedByIdentity[bookmark.transferIdentity];
      if (hint != null && hint != bookmark.post.origin.profileIdHint) {
        await bookmarkRepository.updateBookmark(
          bookmarkWithProfileHint(bookmark, hint),
        );
      }
    }
    final poolHints = {
      for (final pool in selected.pools)
        pool.identity: pool.origin.profileIdHint,
    };
    final storedPools = await groupRepository.getPoolBookmarks();
    if (storedPools.any(
      (p) =>
          poolHints[p.identity] != null &&
          poolHints[p.identity] != p.origin.profileIdHint,
    )) {
      await groupRepository.replacePoolBookmarks([
        for (final pool in storedPools)
          if (poolHints[pool.identity] case final hint?
              when hint != pool.origin.profileIdHint)
            poolBookmarkWithProfileHint(pool, hint)
          else
            pool,
      ]);
    }
  }

  String? _groupId(String? id) => switch (id) {
    final String id when id.startsWith('group:') => id.substring(6),
    final id => id,
  };

  @override
  Future<void> restore(String rollbackPath) async {
    if (id == 'bookmarks' && await _isStreamedRollback(rollbackPath)) {
      final previous = BookmarkTransferDatabase(rollbackPath);
      final codec =
          ((source as JsonBackupSource).handler as BookmarkBackupCodec).records;
      if (streamedBookmarks != null) {
        await BookmarkTransferImport.restore(
          previous,
          codec,
          await _transferStore(),
        );
      } else {
        final factory = ref.read(bookmarkRepositoryFactoryProvider);
        if (factory is! HiveBookmarkRepositoryFactory) {
          throw StateError('Streamed Bookmark recovery requires Hive');
        }
        final registry = ref.read(booruEngineRegistryProvider);
        await factory.recoverTransfer(
          postDataCodec: (type) => registry.getPostCapability(type)?.codec,
          storage: BookmarkStorageContext(
            coordinator: ref.read(dataMutationCoordinatorProvider),
            groupMetadataCodec: ref.read(groupMetadataCodecProvider),
          ),
          restore: (store) =>
              BookmarkTransferImport.restore(previous, codec, store),
        );
        _streamedRollbackSynced = true;
      }
      return;
    }
    if (_isSearchRuntimeSource) {
      final snapshot = const SearchRuntimeSnapshotCodec().decode(
        await fs.readString(rollbackPath),
      );
      await ref
          .read(followingTopicsProvider.notifier)
          .runSerializedMutation(
            (repository) =>
                SearchRuntimeSnapshotService(repository).restore(snapshot),
          );
      return;
    }
    switch (source) {
      case final JsonBackupSource jsonSource:
        final encoded = await fs.readString(rollbackPath);
        final preparation = await jsonSource.prepareRollback(encoded);
        final replace = ResolvedImportSource(
          id: id,
          action: ImportAction.replace,
          items: const [],
        );
        switch (preparation.preparedData) {
          case final BookmarkBackupData data:
            // Released rollback exports predate the local ID authority and
            // can reference rows already deleted by a partially applied import.
            final version = decodeData(data: encoded).version;
            final recover = recoverReleasedBookmarks;
            if ((version == 4 || version == 5) && recover != null) {
              _restoredBeforeBookmarkActivation = await recover(data);
              if (_restoredBeforeBookmarkActivation) return;
            }
            await _applyBookmarks(
              data,
              replace,
              rollbackBookmarkVersion: version,
            );
          case final FollowingTopicBackupData data:
            await _applyFollowingTopics(
              data,
              replace,
              profileIdResolver: (profile) => profile.id,
            );
          case final TopicFeedBackupData data:
            await _applyTopicFeeds(
              data,
              replace,
              profileIdResolver: (profile) => profile.id,
            );
          default:
            await preparation.executeImport(deferRestart: true);
            if (id == 'profiles') {
              await ref.read(booruConfigProvider.notifier).fetch();
            }
        }
      case final SqliteBackupSource sqliteSource:
        final dbPath = await sqliteSource.dbPathGetter();
        if (await fs.fileSize(rollbackPath) == 0) {
          if (await fs.fileExists(dbPath)) await fs.deleteFile(dbPath);
        } else {
          await BackupUtils.replaceFile(fs, rollbackPath, dbPath);
        }
        sqliteSource.onImportComplete();
      default:
        throw StateError('Unsupported import source: $id');
    }
  }

  bool get _isSearchRuntimeSource =>
      id == followingTopicsBackupSourceId || id == topicFeedsBackupSourceId;

  Future<bool> _isStreamedRollback(String path) async {
    final header = await fs
        .openRead(path, end: 16)
        .expand((bytes) => bytes)
        .toList();
    return ascii.decode(header, allowInvalid: true) == 'SQLite format 3\x00';
  }

  Future<void> restart() async {
    await _preparation?.restartApp?.call();
    if (id != 'bookmarks') return;
    bookmarkRefreshFailed = false;
    try {
      final progress = ImportProgress.current;
      final notifier = ref.read(bookmarkProvider.notifier);
      if (progress != null) {
        await notifier.refreshWithProgress((phase, completed, total) {
          progress.show(
            switch (phase) {
              BookmarkLibraryLoadPhase.reading =>
                ImportProgressPhase.loadingLibrary,
              BookmarkLibraryLoadPhase.preparing =>
                ImportProgressPhase.preparingLibrary,
              BookmarkLibraryLoadPhase.indexing =>
                ImportProgressPhase.indexingLibrary,
              BookmarkLibraryLoadPhase.publishing =>
                ImportProgressPhase.publishingLibrary,
            },
            completed: completed,
            total: total,
          );
        });
      } else if (streamedBookmarks != null) {
        await notifier.refreshWithProgress();
      } else {
        await notifier.refresh();
      }
    } catch (_) {
      bookmarkRefreshFailed = true;
    }
  }
}

final class _ImportProjectionTask {
  const _ImportProjectionTask({
    required this.id,
    required this.local,
    required this.incoming,
    required this.comparable,
    required this.resolution,
    required this.credentialsIncluded,
    required this.copies,
    required this.mappings,
    required this.explicitMappings,
    required this.codec,
  });
  final String id;
  final Object? local;
  final Object? incoming;
  final Object? comparable;
  final ResolvedImportSource resolution;
  final bool credentialsIncluded;
  final Map<String, String> copies;
  final Map<ProfileReferenceKey, String> mappings;
  final Set<ProfileReferenceKey> explicitMappings;
  final StoredBookmarkCodec codec;
  PlannedChangeSummary? project() {
    const projector = ImportPlannedChangeProjector();
    return switch ((id, local, incoming)) {
      (
        'profiles',
        final List<BooruConfig> local,
        final List<BooruConfig> data,
      ) =>
        projector.profiles(
          local: local,
          imported: data,
          resolution: resolution,
          credentialsIncluded: credentialsIncluded,
          copyIds: copies,
        ),
      ('profiles', final List<BooruConfig> local, null) => projector.profiles(
        local: local,
        imported: const [],
        resolution: resolution,
        credentialsIncluded: credentialsIncluded,
        copyIds: copies,
      ),
      (
        'bookmarks',
        final BookmarkImportLocalSnapshot local,
        final BookmarkBackupData data,
      ) =>
        projector.bookmarks(
          local: local,
          incoming: data,
          resolution: resolution,
          profileMappings: mappings,
          explicitProfileMappings: explicitMappings,
          recordCodec: codec,
        ),
      (
        followingTopicsBackupSourceId,
        final FollowingTopicImportLocalSnapshot local,
        final FollowingTopicBackupData data,
      ) =>
        projector.followingTopics(
          local: local,
          incoming: data,
          resolution: resolution,
          profileMappings: mappings,
        ),
      (
        topicFeedsBackupSourceId,
        final TopicFeedImportLocalSnapshot local,
        final TopicFeedBackupData data,
      ) =>
        projector.topicFeeds(
          local: local,
          incoming: data,
          resolution: resolution,
          profileMappings: mappings,
        ),
      _ => projector.jsonPreview(
        sourceId: id,
        local: local,
        incoming: comparable,
        resolution: resolution,
      ),
    };
  }
}
