import '../../../configs/config/providers.dart';

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';
import 'package:path/path.dart' as p;

import '../../../../foundation/filesystem.dart';
import '../../../../foundation/loggers.dart';
import '../../../../foundation/info/package_info.dart';
import '../../../bookmarks/providers.dart';
import '../../../bookmarks/types.dart';
import '../../../local_media/local_media_library.dart';
import '../../../local_media/local_media_models.dart';
import '../../../local_media/local_media_providers.dart';
import '../../../local_media/local_media_reference.dart';

import 'package:i18n/i18n.dart';

import '../../../search/following_topics/providers.dart';
import '../../sources/providers.dart';
import '../models/export_selection.dart';
import '../sources/export_selection_ids.dart';
import '../models/export_item_presentation.dart';
import '../models/export_template.dart';
import '../models/import_action.dart';
import '../package/export_package_writer.dart';
import '../package/local_media_export_package.dart';
import '../template_repository.dart';
import 'export_filename.dart';
import 'export_service.dart';
import 'export_save_service.dart';

final class ExportSelectionLabels {
  const ExportSelectionLabels({required this.children});

  final Map<String, String> children;
}

final exportSelectionPresentationProvider =
    Provider<ExportSelectionPresentation>((ref) {
      final items = <String, ExportItemPresentation>{};
      final profileNames = {
        for (final profile in ref.watch(orderedProfileConfigsProvider))
          profile.id: profile.name,
      };
      for (final profile in ref.watch(orderedProfileConfigsProvider)) {
        items['profile:${profile.id}'] = ExportItemPresentation(
          label: profile.name,
        );
      }
      for (final group
          in ref.watch(bookmarkProvider).valueOrNull?.groups ?? const []) {
        items['group:${group.id}'] = ExportItemPresentation(
          label: group.isDefault
              ? Translations().bookmark.groups.default_group
              : group.name,
        );
      }
      for (final folder
          in ref.watch(bookmarkProvider).valueOrNull?.folders ?? const []) {
        items['group-folder:${folder.id}'] = ExportItemPresentation(
          label: folder.name,
        );
      }
      final searches = ref.watch(followingTopicsProvider).valueOrNull;
      for (final folder in searches?.organization.folders ?? const []) {
        items['folder:${folder.id}'] = ExportItemPresentation(
          label: folder.name,
        );
      }
      for (final search in searches?.topics ?? const []) {
        items['search:${search.id}'] = ExportItemPresentation(
          label: search.displayName,
          trailingLabel: profileNames[search.profileId],
        );
      }
      for (final feed in searches?.feeds ?? const []) {
        items['feed:${feed.id}'] = ExportItemPresentation(
          label: feed.name,
          trailingLabel: profileNames[feed.profileId],
        );
      }
      return ExportSelectionPresentation(items: Map.unmodifiable(items));
    });

final exportSelectionLabelsProvider = Provider<ExportSelectionLabels>((ref) {
  final presentation = ref.watch(exportSelectionPresentationProvider);
  return ExportSelectionLabels(
    children: Map.unmodifiable({
      for (final entry in presentation.items.entries)
        entry.key: entry.value.label,
    }),
  );
});

enum ExportFlowStatus { choosing, creating, ready, saved, error }

enum ManualExportType { full, custom, localMedia }

enum MediaExportPhase { preparing, writing, finalizing }

final class ExportFlowState {
  const ExportFlowState({
    required this.isFull,
    required this.nodes,
    required this.includeCredentials,
    required this.status,
    this.fileNamePattern = '',
    this.recommendedActions = const {},
    this.itemRecommendedActions = const {},
    this.loadedTemplateId,
    this.packagePath,
    this.packageContainsCredentials,
    this.error,
    this.localMediaOnly = false,
    this.fullIncludesLocalMedia = false,
    this.progress,
    this.mediaPhase = MediaExportPhase.preparing,
    this.packageBytes,
    this.savedExport,
  });

  const ExportFlowState.initial()
    : isFull = true,
      nodes = const {},
      includeCredentials = true,
      status = ExportFlowStatus.choosing,
      fileNamePattern = '',
      recommendedActions = const {},
      itemRecommendedActions = const {},
      loadedTemplateId = null,
      packagePath = null,
      packageContainsCredentials = null,
      error = null,
      localMediaOnly = false,
      fullIncludesLocalMedia = false,
      progress = null,
      mediaPhase = MediaExportPhase.preparing,
      packageBytes = null,
      savedExport = null;

  final bool isFull;
  final Map<String, ExportNodeSelection> nodes;
  final bool includeCredentials;
  final ExportFlowStatus status;
  final String fileNamePattern;
  final Map<String, ImportAction> recommendedActions;
  final Map<String, Map<String, ImportAction>> itemRecommendedActions;
  final String? loadedTemplateId;
  final String? packagePath;
  final bool? packageContainsCredentials;
  final Object? error;
  final bool localMediaOnly;
  final bool fullIncludesLocalMedia;
  final double? progress;
  final MediaExportPhase mediaPhase;
  final int? packageBytes;
  final SavedStreamExport? savedExport;

  ManualExportType get type => isFull
      ? ManualExportType.full
      : localMediaOnly
      ? ManualExportType.localMedia
      : ManualExportType.custom;

  bool get includesLocalMedia => switch (type) {
    ManualExportType.full => fullIncludesLocalMedia,
    ManualExportType.custom => nodes.containsKey(localMediaBackupSourceId),
    ManualExportType.localMedia => true,
  };

  bool get isMediaOnly =>
      localMediaOnly || (!isFull && includesLocalMedia && nodes.length == 1);

  ExportFlowState copyWith({
    bool? isFull,
    Map<String, ExportNodeSelection>? nodes,
    bool? includeCredentials,
    ExportFlowStatus? status,
    String? fileNamePattern,
    Map<String, ImportAction>? recommendedActions,
    Map<String, Map<String, ImportAction>>? itemRecommendedActions,
    String? loadedTemplateId,
    bool clearLoadedTemplate = false,
    String? packagePath,
    bool? packageContainsCredentials,
    Object? error,
    bool? localMediaOnly,
    bool? fullIncludesLocalMedia,
    double? progress,
    MediaExportPhase? mediaPhase,
    int? packageBytes,
    SavedStreamExport? savedExport,
    bool clearResult = false,
  }) => ExportFlowState(
    isFull: isFull ?? this.isFull,
    nodes: Map.unmodifiable(nodes ?? this.nodes),
    includeCredentials: includeCredentials ?? this.includeCredentials,
    status: status ?? this.status,
    fileNamePattern: fileNamePattern ?? this.fileNamePattern,
    recommendedActions: Map.unmodifiable(
      recommendedActions ?? this.recommendedActions,
    ),
    itemRecommendedActions: Map.unmodifiable(
      itemRecommendedActions ?? this.itemRecommendedActions,
    ),
    loadedTemplateId: clearLoadedTemplate
        ? null
        : loadedTemplateId ?? this.loadedTemplateId,
    packagePath: clearResult ? null : packagePath ?? this.packagePath,
    packageContainsCredentials: clearResult
        ? null
        : packageContainsCredentials ?? this.packageContainsCredentials,
    error: clearResult ? null : error ?? this.error,
    localMediaOnly: localMediaOnly ?? this.localMediaOnly,
    fullIncludesLocalMedia:
        fullIncludesLocalMedia ?? this.fullIncludesLocalMedia,
    progress: clearResult ? null : progress ?? this.progress,
    mediaPhase: clearResult
        ? MediaExportPhase.preparing
        : mediaPhase ?? this.mediaPhase,
    packageBytes: clearResult ? null : packageBytes ?? this.packageBytes,
    savedExport: clearResult ? null : savedExport ?? this.savedExport,
  );
}

final localMediaArchiveSizeProvider = FutureProvider.autoDispose<int?>((
  ref,
) async {
  final importing = ref.watch(
    localMediaImportProvider.select((s) => s.running),
  );
  final clearing = ref.watch(localMediaClearingProvider);
  if (importing || clearing) return null;

  final version = ref.watch(appVersionProvider)?.toString() ?? 'unknown';
  var disposed = false;
  StreamSubscription<LocalMediaReference?>? changes;
  ref.onDispose(() {
    disposed = true;
    unawaited(changes?.cancel());
  });
  final library = await ref.watch(localMediaLibraryProvider.future);
  if (disposed || library == null) return null;
  changes = library.changes.listen((_) {
    if (!disposed) ref.invalidateSelf();
  });
  return estimateMediaOnlyExportBytes(
    library: library,
    appVersion: version,
    createdAt: DateTime.now(),
  );
});

final exportServiceProvider = Provider<ExportService>((ref) {
  final fs = ref.watch(appFileSystemProvider);
  return ExportService(
    sources: () => ref.read(exportImportSourcesProvider),
    writer: ExportPackageWriter(fs: fs),
    appVersion: ref.watch(appVersionProvider)?.toString() ?? 'unknown',
  );
});

final exportFlowProvider =
    NotifierProvider.autoDispose<ExportFlowNotifier, ExportFlowState>(
      ExportFlowNotifier.new,
    );

class ExportFlowNotifier extends AutoDisposeNotifier<ExportFlowState> {
  ExportFlowState? _savedTemplateDraft;
  ExportFlowState? _customDraft;

  @override
  // Descriptors are read when used; catalog refreshes must preserve the user's
  // selection, export mode, and credential choice.
  ExportFlowState build() {
    _savedTemplateDraft = null;
    _customDraft = null;
    ref.onDispose(() {
      _disposed = true;
      _cancellation?.cancel();
    });
    return const ExportFlowState.initial();
  }

  LocalMediaCancellation? _cancellation;
  var _disposed = false;

  List<ExportSelectionDescriptor> get descriptors => [
    ...ref.read(exportSourceCatalogProvider).selectionDescriptors,
    if (ref.read(localMediaAvailableProvider))
      const ExportSelectionDescriptor.leaf(id: localMediaBackupSourceId),
  ];

  void useType(ManualExportType type) => switch (type) {
    ManualExportType.full => useFullExport(),
    ManualExportType.custom => useCustomExport(),
    ManualExportType.localMedia => _useLocalMediaExport(),
  };

  void includeLocalMediaInFull(bool value) =>
      state = state.copyWith(fullIncludesLocalMedia: value, clearResult: true);

  void cancelMediaExport() {
    if (state.mediaPhase != MediaExportPhase.finalizing) {
      _cancellation?.cancel();
    }
  }

  void useFullExport() {
    if (state.isFull) return;
    if (state.type == ManualExportType.custom) _customDraft = state;
    state = state.copyWith(
      isFull: true,
      localMediaOnly: false,
      includeCredentials: true,
      recommendedActions: const {},
      itemRecommendedActions: const {},
      clearResult: true,
      status: ExportFlowStatus.choosing,
    );
  }

  void useCustomExport() {
    if (state.type == ManualExportType.custom) return;
    final draft = _customDraft;
    _customDraft = null;
    state =
        (draft ??
                state.copyWith(
                  isFull: false,
                  localMediaOnly: false,
                  includeCredentials: false,
                ))
            .copyWith(
              fullIncludesLocalMedia: state.fullIncludesLocalMedia,
              clearResult: true,
              status: ExportFlowStatus.choosing,
            );
  }

  void _useLocalMediaExport() {
    if (state.localMediaOnly) return;
    if (state.type == ManualExportType.custom) _customDraft = state;
    state = state.copyWith(
      isFull: false,
      localMediaOnly: true,
      includeCredentials: false,
      clearResult: true,
      status: ExportFlowStatus.choosing,
    );
  }

  void toggleSource(ExportSelectionDescriptor descriptor) {
    final nodes = {...state.nodes};
    if (nodes.remove(descriptor.id) == null) {
      nodes[descriptor.id] = descriptor.isCollection
          ? ExportNodeSelection.all(descriptor.id)
          : ExportNodeSelection.leaf(descriptor.id);
    }
    state = state.copyWith(nodes: nodes, clearResult: true);
  }

  void toggleChild(ExportSelectionDescriptor descriptor, String childId) {
    final node = descriptor.findNode(childId);
    if (node != null) toggleNode(descriptor, node);
  }

  void toggleNode(
    ExportSelectionDescriptor descriptor,
    ExportSelectionNode node,
  ) {
    final current = state.nodes[descriptor.id];
    final selected = switch (current?.kind) {
      ExportNodeSelectionKind.all => {
        for (final root in descriptor.rootNodes) root.id,
      },
      ExportNodeSelectionKind.explicit => current!.childIds.toSet(),
      null => <String>{},
    };
    final effective = current?.resolve(descriptor) ?? const <String>{};
    if (effective.intersection(node.allIds).isNotEmpty) {
      final roots = switch (current?.kind) {
        ExportNodeSelectionKind.all => descriptor.rootNodes,
        _ => [
          for (final id in selected) ?descriptor.findNode(id),
        ],
      };
      selected
        ..clear()
        ..addAll(_excludingNode(roots, node.id));
    } else {
      selected
        ..removeAll(node.descendantIds)
        ..add(node.id);
    }
    final nodes = {...state.nodes};
    if (selected.isEmpty) {
      nodes.remove(descriptor.id);
    } else {
      nodes[descriptor.id] = ExportNodeSelection.explicit(
        descriptor.id,
        selected,
      );
    }
    state = state.copyWith(nodes: nodes, clearResult: true);
  }

  Set<String> _excludingNode(
    Iterable<ExportSelectionNode> selectedRoots,
    String excludedId,
  ) => {
    for (final root in selectedRoots)
      ..._selectedRootsWithout(root, excludedId),
  };

  Iterable<String> _selectedRootsWithout(
    ExportSelectionNode node,
    String excludedId,
  ) sync* {
    if (node.id == excludedId) return;
    if (!node.contains(excludedId)) {
      yield node.id;
      return;
    }
    if (node.directSelectionId case final direct?) yield direct;
    for (final child in node.children) {
      yield* _selectedRootsWithout(child, excludedId);
    }
  }

  void setFileNamePattern(String value) => state = state.copyWith(
    fileNamePattern: value,
    clearResult: true,
    status: ExportFlowStatus.choosing,
  );

  void setIncludeCredentials(bool value) {
    if (state.isFull || !state.nodes.containsKey('profiles')) return;
    state = state.copyWith(includeCredentials: value, clearResult: true);
  }

  void setItemRecommendedAction(
    String sourceId,
    String itemId,
    ImportAction? action,
  ) {
    final sourceActions = {...?state.itemRecommendedActions[sourceId]};
    if (action == null) {
      sourceActions.remove(itemId);
    } else {
      sourceActions[itemId] = action;
    }
    final actions = {...state.itemRecommendedActions};
    if (sourceActions.isEmpty) {
      actions.remove(sourceId);
    } else {
      actions[sourceId] = Map.unmodifiable(sourceActions);
    }
    state = state.copyWith(itemRecommendedActions: actions, clearResult: true);
  }

  void applyTemplate(ExportTemplate template) {
    final aliases =
        ref.read(bookmarkProvider).valueOrNull?.legacyFolderGroupIds ??
        const <String, String>{};
    String bookmarkKey(String key) {
      if (key == 'ungrouped') return 'group:$defaultBookmarkGroupId';
      final folder = ExportSelectionIds.bookmarkFolderId(key);
      return folder == null ? key : 'group:${aliases[folder] ?? folder}';
    }

    final draft = state.copyWith(
      isFull: false,
      loadedTemplateId: template.id,
      localMediaOnly: false,
      nodes: {
        for (final entry in template.selection.nodes.entries)
          entry.key:
              entry.key == 'bookmarks' &&
                  entry.value.kind == ExportNodeSelectionKind.explicit
              ? ExportNodeSelection.explicit('bookmarks', {
                  for (final id in entry.value.childIds) bookmarkKey(id),
                })
              : entry.value,
      },
      includeCredentials: template.includeCredentials,
      fileNamePattern: template.fileNamePattern,
      recommendedActions: template.recommendedActions,
      itemRecommendedActions: {
        for (final entry in template.itemRecommendedActions.entries)
          entry.key: entry.key == 'bookmarks'
              ? {
                  for (final action in entry.value.entries)
                    if (action.key == 'ungrouped')
                      'group:$defaultBookmarkGroupId': ImportAction.merge
                    else
                      bookmarkKey(action.key): action.value,
                }
              : entry.value,
      },
      status: ExportFlowStatus.choosing,
      clearResult: true,
    );
    _customDraft = null;
    _savedTemplateDraft = draft;
    state = draft;
  }

  bool get hasUnsavedTemplateEdits {
    final draft = _customDraft ?? state;
    final saved = _savedTemplateDraft;
    const equality = DeepCollectionEquality();
    return draft.fileNamePattern != (saved?.fileNamePattern ?? '') ||
        draft.includeCredentials != (saved?.includeCredentials ?? false) ||
        !equality.equals(draft.nodes, saved?.nodes ?? const {}) ||
        !equality.equals(
          draft.recommendedActions,
          saved?.recommendedActions ?? const {},
        ) ||
        !equality.equals(
          draft.itemRecommendedActions,
          saved?.itemRecommendedActions ?? const {},
        );
  }

  void markTemplateSaved(String id, ExportFlowState savedDraft) {
    _savedTemplateDraft = savedDraft;
    state = state.copyWith(loadedTemplateId: id);
  }

  void clearLoadedTemplate() {
    _savedTemplateDraft = null;
    _customDraft = _customDraft?.copyWith(clearLoadedTemplate: true);
    state = state.copyWith(clearLoadedTemplate: true);
  }

  void editSelection() => state = state.copyWith(
    status: ExportFlowStatus.choosing,
    clearResult: true,
  );

  ExportSelection selection() => state.isFull
      ? ExportSelection.full(ref.read(exportSourceCatalogProvider))
      : ExportSelection.custom(state.nodes);

  Future<void> createMediaExport() async {
    if (_cancellation != null || state.status == ExportFlowStatus.creating) {
      return;
    }
    final options = state;
    final cancellation = _cancellation = LocalMediaCancellation();
    state = state.copyWith(
      status: ExportFlowStatus.creating,
      clearResult: true,
    );
    try {
      final fs = ref.read(appFileSystemProvider);
      final export = ref.read(exportServiceProvider);
      final save = ref.read(androidExportSaveServiceProvider);
      final library = await ref.read(localMediaLibraryProvider.future);
      if (library == null) throw StateError('Local Media is unavailable');
      cancellation.check();
      if (options.isFull) await ref.read(followingTopicsProvider.future);
      cancellation.check();
      final data = options.isFull
          ? selection()
          : ExportSelection.custom({
              if (!options.localMediaOnly)
                for (final entry in options.nodes.entries)
                  if (entry.key != localMediaBackupSourceId)
                    entry.key: entry.value,
            });
      final fileName = resolveExportFileNamePattern(
        options.fileNamePattern,
        DateTime.now(),
      );
      final receipt = await save.saveStream(
        fileName: fileName,
        checkCancelled: cancellation.check,
        onFinalizing: () {
          if (!_disposed) {
            state = state.copyWith(mediaPhase: MediaExportPhase.finalizing);
          }
        },
        produce: (write) async {
          cancellation.check();
          final build = await export.buildPackage(
            ExportRequest(
              selection: data,
              outputPath: fileName,
              includeCredentials: options.includeCredentials,
              recommendedActions: options.recommendedActions,
              itemRecommendedActions: options.itemRecommendedActions,
            ),
          );
          var displayedPercent = -1;
          await writeLocalMediaExportPackage(
            fs: fs,
            build: build,
            library: library,
            write: write,
            checkCancelled: cancellation.check,
            onProgress: (completed, total) {
              final percent = completed * 100 ~/ total;
              if (!_disposed && percent != displayedPercent) {
                displayedPercent = percent;
                state = state.copyWith(
                  mediaPhase: MediaExportPhase.writing,
                  progress: completed / total,
                );
              }
            },
          );
        },
      );
      if (!_disposed) {
        state = receipt == null
            ? state.copyWith(
                status: ExportFlowStatus.choosing,
                clearResult: true,
              )
            : state.copyWith(
                status: ExportFlowStatus.saved,
                savedExport: receipt,
              );
      }
    } on LocalMediaCancelled {
      if (!_disposed) {
        state = state.copyWith(
          status: ExportFlowStatus.choosing,
          clearResult: true,
        );
      }
    } catch (error) {
      if (!_disposed) {
        state = state.copyWith(status: ExportFlowStatus.error, error: error);
      }
    } finally {
      _cancellation = null;
    }
  }

  Future<String> createExport() async {
    if (!state.isFull && state.nodes.isEmpty) {
      throw StateError('No data selected');
    }
    state = state.copyWith(
      status: ExportFlowStatus.creating,
      clearResult: true,
    );
    try {
      if (state.isFull) {
        await ref.read(followingTopicsProvider.future);
      }
      final fileName = resolveExportFileNamePattern(
        state.fileNamePattern,
        DateTime.now(),
      );
      final fs = ref.read(appFileSystemProvider);
      final directory = await fs.createTempDirectory('boorusama_export_');
      final outputPath = p.join(directory, fileName);
      // Following can reload or fail while the filesystem prepares the output.
      // Resolve that generation immediately before selecting the full catalog.
      if (state.isFull) await ref.read(followingTopicsProvider.future);
      final request = ExportRequest(
        selection: selection(),
        outputPath: outputPath,
        includeCredentials: state.includeCredentials,
        recommendedActions: state.recommendedActions,
        itemRecommendedActions: state.itemRecommendedActions,
      );
      final path = await ref.read(exportServiceProvider).createPackage(request);
      int? packageBytes;
      try {
        packageBytes = await fs.fileSize(path);
      } on Exception {
        // The package can still be saved or shared if size metadata is unavailable.
      }
      if (!_disposed) {
        state = state.copyWith(
          status: ExportFlowStatus.ready,
          packagePath: path,
          packageContainsCredentials: request.containsCredentials,
          packageBytes: packageBytes,
        );
      }
      return path;
    } catch (error, stackTrace) {
      ref
          .read(loggerProvider)
          .handledError(
            'Export',
            'create_package',
            error: error,
            stackTrace: stackTrace,
            outcome: 'export_not_ready',
          );
      state = state.copyWith(status: ExportFlowStatus.error, error: error);
      rethrow;
    }
  }
}

final exportTemplatesProvider =
    AsyncNotifierProvider<ExportTemplatesNotifier, List<ExportTemplate>>(
      ExportTemplatesNotifier.new,
    );

class ExportTemplatesNotifier extends AsyncNotifier<List<ExportTemplate>> {
  late ExportTemplateRepository _repository;
  Future<void> _writeTail = Future.value();

  @override
  Future<List<ExportTemplate>> build() async {
    final box = await Hive.openBox<dynamic>('export_import_v1');
    _repository = ExportTemplateRepository(box);
    return _repository.load();
  }

  Future<void> save(ExportTemplate template) =>
      _write((repository) => repository.save(template));

  Future<void> replace(ExportTemplate template) =>
      _write((repository) => repository.replace(template));

  Future<void> delete(String id) =>
      _write((repository) => repository.delete(id));

  Future<void> _write(
    Future<void> Function(ExportTemplateRepository) mutate,
  ) {
    final write = _writeTail.then((_) async {
      await future;
      await mutate(_repository);
      state = AsyncData(_repository.load());
    });
    _writeTail = write.then<void>((_) {}, onError: (_, _) {});
    return write;
  }
}
