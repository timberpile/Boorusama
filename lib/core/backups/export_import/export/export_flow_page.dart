import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../../../foundation/filesystem.dart';
import '../../../../foundation/picker.dart';
import '../../../../foundation/platform.dart';
import '../../../local_media/local_media_library.dart';
import '../../../local_media/local_media_providers.dart';
import '../clipboard/export_clipboard_service.dart';
import '../models/export_selection.dart';
import '../models/export_item_presentation.dart';
import '../models/export_template.dart';
import '../models/import_action.dart';
import '../models/package_manifest.dart';
import '../widgets/import_action_editor.dart';
import '../widgets/import_recommendation_tree.dart';
import '../widgets/selection_tree.dart';
import '../widgets/private_export_confirmation.dart';
import 'export_filename.dart';
import 'export_save_service.dart';
import 'export_flow_notifier.dart';
import '../../../search/following_topics/src/compatibility/topic_storage_contract.dart';

final exportClipboardServiceProvider = Provider<ExportClipboardService>((ref) {
  return ExportClipboardService(
    fs: ref.watch(appFileSystemProvider),
    clipboard: const AppExportClipboardPort(),
  );
});

final _canCopyExportProvider = FutureProvider.autoDispose.family<bool, String>(
  (ref, path) => ref.watch(exportClipboardServiceProvider).canCopy(path),
);

class ExportFlowPage extends ConsumerStatefulWidget {
  const ExportFlowPage({super.key});

  @override
  ConsumerState<ExportFlowPage> createState() => _ExportFlowPageState();
}

class _ExportFlowPageState extends ConsumerState<ExportFlowPage> {
  var _templateActionPending = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(exportFlowProvider);
    final notifier = ref.read(exportFlowProvider.notifier);
    final editingTemplate =
        state.type == ManualExportType.custom &&
        (state.status == ExportFlowStatus.choosing ||
            state.status == ExportFlowStatus.error);
    final observeTemplates = editingTemplate || state.loadedTemplateId != null;
    final templates = observeTemplates
        ? ref.watch(exportTemplatesProvider)
        : const AsyncData<List<ExportTemplate>>([]);
    if (observeTemplates) {
      ref.listen(exportTemplatesProvider, (_, next) {
        final activeId = ref.read(exportFlowProvider).loadedTemplateId;
        if (activeId != null &&
            next is AsyncData<List<ExportTemplate>> &&
            !next.value.any((template) => template.id == activeId)) {
          notifier.clearLoadedTemplate();
        }
      });
    }
    final activeTemplate = _findTemplate(templates, state.loadedTemplateId);
    final strings = context.t.settings.backup_and_restore.export_import;
    final localMediaAvailable = ref.watch(localMediaAvailableProvider);
    final sizeEstimate =
        localMediaAvailable &&
            !state.isFull &&
            state.includesLocalMedia &&
            (state.status == ExportFlowStatus.choosing ||
                state.status == ExportFlowStatus.error)
        ? ref.watch(localMediaArchiveSizeProvider)
        : null;
    final validFileNamePattern = isValidExportFileNamePattern(
      state.fileNamePattern,
    );
    final presentation = _localizedPresentation(
      context,
      ref.watch(exportSelectionPresentationProvider),
    );
    return Scaffold(
      appBar: KurumiAppBar(
        title: Text(
          context.t.settings.backup_and_restore.export_import.create_export,
        ),
      ),
      body: SafeArea(
        child: switch (state.status) {
          ExportFlowStatus.ready => _ExportReady(state: state),
          ExportFlowStatus.saved => _ExportSaved(receipt: state.savedExport!),
          ExportFlowStatus.creating => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(
                  value: state.mediaPhase == MediaExportPhase.writing
                      ? state.progress
                      : null,
                ),
                if (state.includesLocalMedia) ...[
                  const SizedBox(height: 12),
                  Text(
                    switch (state.mediaPhase) {
                      MediaExportPhase.preparing =>
                        strings.preparing_media_export,
                      MediaExportPhase.writing => strings.writing_media_export,
                      MediaExportPhase.finalizing =>
                        strings.finalizing_media_export,
                    },
                  ),
                  if (state.mediaPhase != MediaExportPhase.finalizing)
                    TextButton(
                      onPressed: notifier.cancelMediaExport,
                      child: Text(context.t.generic.action.cancel),
                    ),
                ],
              ],
            ),
          ),
          _ => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                context
                    .t
                    .settings
                    .backup_and_restore
                    .export_import
                    .select_export_type,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              RadioGroup<ManualExportType>(
                groupValue: state.type,
                onChanged: (value) {
                  if (_templateActionPending) return;
                  if (value != null) notifier.useType(value);
                },
                child: Column(
                  children: [
                    RadioListTile<ManualExportType>(
                      value: ManualExportType.full,
                      enabled: !_templateActionPending,
                      title: Text(
                        context
                            .t
                            .settings
                            .backup_and_restore
                            .export_import
                            .full_export,
                      ),
                      subtitle: Text(
                        context
                            .t
                            .settings
                            .backup_and_restore
                            .export_import
                            .full_export_description,
                      ),
                    ),
                    RadioListTile<ManualExportType>(
                      value: ManualExportType.custom,
                      enabled: !_templateActionPending,
                      title: Text(
                        context
                            .t
                            .settings
                            .backup_and_restore
                            .export_import
                            .custom_export,
                      ),
                      subtitle: Text(
                        context
                            .t
                            .settings
                            .backup_and_restore
                            .export_import
                            .custom_export_description,
                      ),
                    ),
                    if (localMediaAvailable)
                      RadioListTile<ManualExportType>(
                        value: ManualExportType.localMedia,
                        enabled: !_templateActionPending,
                        title: Text(context.t.local_media.title),
                        subtitle: Text(strings.local_media_export_description),
                      ),
                  ],
                ),
              ),
              if (state.isFull && localMediaAvailable)
                SwitchListTile(
                  value: state.fullIncludesLocalMedia,
                  onChanged: notifier.includeLocalMediaInFull,
                  title: Text(strings.include_local_media),
                  subtitle: Text(strings.local_media_export_description),
                ),
              if (state.type == ManualExportType.custom) ...[
                const SizedBox(height: 12),
                _TemplatePicker(
                  templates: templates,
                  activeId: activeTemplate?.id,
                  onLoad: _templateActionPending ? null : _loadTemplate,
                  onDelete: _templateActionPending ? null : _deleteTemplate,
                ),
                const Divider(),
                ExportSelectionTree(
                  descriptors: notifier.descriptors,
                  selections: state.nodes,
                  onToggleSource: notifier.toggleSource,
                  onToggleNode: notifier.toggleNode,
                  sourceLabel: (id) => _sourceLabel(context, id),
                  presentation: presentation,
                ),
                _ImportDefaults(
                  descriptors: notifier.descriptors,
                  state: state,
                  presentation: presentation,
                  onChanged: notifier.setItemRecommendedAction,
                ),
                SwitchListTile(
                  value: state.includeCredentials,
                  onChanged: state.nodes.containsKey('profiles')
                      ? notifier.setIncludeCredentials
                      : null,
                  title: Text(
                    context
                        .t
                        .settings
                        .backup_and_restore
                        .export_import
                        .include_credentials,
                  ),
                  subtitle: Text(
                    context
                        .t
                        .settings
                        .backup_and_restore
                        .export_import
                        .include_credentials_description,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _ExportFileNamePatternField(
                value: state.fileNamePattern,
                onChanged: notifier.setFileNamePattern,
              ),
              if (state.error != null) ...[
                const SizedBox(height: 8),
                Text(
                  state.includesLocalMedia
                      ? switch (state.error) {
                          PlatformException(
                            code: 'export_rename_unavailable',
                          ) =>
                            strings.local_media_export_folder_failed,
                          PlatformException(code: 'export_cleanup_failed') =>
                            strings.local_media_export_cleanup_failed,
                          _ => strings.local_media_export_failed,
                        }
                      : strings.export_failed.replaceAll(
                          '{error}',
                          state.error.toString(),
                        ),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 20),
              if (sizeEstimate case AsyncData(
                value: final bytes?,
                isLoading: false,
              )) ...[
                Text(
                  (state.isMediaOnly
                          ? strings.estimated_export_size
                          : strings.estimated_local_media_size)
                      .replaceAll('{size}', Filesize.parse(bytes, round: 1)),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
              ],
              if (state.type == ManualExportType.custom)
                _buildCustomActions(
                  activeTemplate,
                  enabled:
                      !_templateActionPending &&
                      state.nodes.isNotEmpty &&
                      validFileNamePattern,
                )
              else
                FilledButton.icon(
                  key: const ValueKey('create-full-export'),
                  onPressed: validFileNamePattern ? _createExport : null,
                  icon: const Icon(Icons.archive_outlined),
                  label: Text(
                    context
                        .t
                        .settings
                        .backup_and_restore
                        .export_import
                        .create_export,
                  ),
                ),
            ],
          ),
        },
      ),
    );
  }

  Widget _buildCustomActions(
    ExportTemplate? activeTemplate, {
    required bool enabled,
  }) {
    final strings = context.t.settings.backup_and_restore.export_import;
    final save = OutlinedButton(
      onPressed: enabled
          ? () => _saveNewTemplate(
              activeTemplate == null
                  ? strings.name_template
                  : strings.new_template,
            )
          : null,
      child: Text(
        activeTemplate == null ? strings.save_template : strings.new_template,
      ),
    );
    final create = FilledButton(
      key: const ValueKey('create-custom-export'),
      onPressed: enabled ? _createExport : null,
      child: Text(strings.create_export),
    );
    if (activeTemplate == null) {
      return Row(
        children: [
          Expanded(child: save),
          const SizedBox(width: 12),
          Expanded(child: create),
        ],
      );
    }
    return OverflowBar(
      alignment: MainAxisAlignment.end,
      spacing: 12,
      overflowSpacing: 8,
      children: [
        OutlinedButton(
          onPressed: enabled ? () => _updateTemplate(activeTemplate) : null,
          child: Text(strings.update_template),
        ),
        save,
        create,
      ],
    );
  }

  Future<void> _createExport() async {
    if (_templateActionPending) return;
    final state = ref.read(exportFlowProvider);
    if (state.isFull) {
      final confirmed = await confirmPrivateExport(context);
      if (!confirmed || !mounted) return;
    }
    try {
      final notifier = ref.read(exportFlowProvider.notifier);
      if (state.includesLocalMedia) {
        await notifier.createMediaExport();
      } else {
        await notifier.createExport();
      }
    } catch (_) {}
  }

  Future<void> _runTemplateAction(Future<void> Function() action) async {
    if (_templateActionPending) return;
    setState(() => _templateActionPending = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _templateActionPending = false);
    }
  }

  Future<void> _loadTemplate(ExportTemplate template) =>
      _runTemplateAction(() async {
        if (template.id == ref.read(exportFlowProvider).loadedTemplateId) {
          return;
        }
        final strings = context.t.settings.backup_and_restore.export_import;
        final notifier = ref.read(exportFlowProvider.notifier);
        if (notifier.hasUnsavedTemplateEdits) {
          final confirmed = await _confirmTemplateAction(
            title: strings.switch_template,
            message: strings.switch_template_message.replaceAll(
              '{name}',
              template.name,
            ),
            confirmLabel: strings.switch_template,
          );
          if (!mounted || !confirmed) return;
        }
        final current = _findTemplate(
          ref.read(exportTemplatesProvider),
          template.id,
        );
        if (current == null) {
          Kurumi.showErrorToast(context, strings.template_unavailable);
          return;
        }
        notifier.applyTemplate(current);
      });

  Future<void> _saveNewTemplate(String title) => _runTemplateAction(() async {
    final strings = context.t.settings.backup_and_restore.export_import;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _TemplateSaveDialog(title: title, onSave: _persistTemplate),
    );
    if (mounted && (saved ?? false)) {
      Kurumi.showSuccessToast(context, strings.saved_template);
    }
  });

  Future<void> _updateTemplate(ExportTemplate target) =>
      _runTemplateAction(() async {
        final strings = context.t.settings.backup_and_restore.export_import;
        final confirmed = await _confirmTemplateAction(
          title: strings.update_template,
          message: strings.update_template_message.replaceAll(
            '{name}',
            target.name,
          ),
          confirmLabel: strings.update,
        );
        if (!mounted || !confirmed) return;
        final current = _findTemplate(
          ref.read(exportTemplatesProvider),
          target.id,
        );
        if (current == null ||
            ref.read(exportFlowProvider).loadedTemplateId != target.id) {
          Kurumi.showErrorToast(context, strings.template_unavailable);
          return;
        }
        try {
          await _persistTemplate(current.name, replaceId: current.id);
          if (mounted) Kurumi.showSuccessToast(context, strings.saved_template);
        } catch (_) {
          if (mounted) {
            Kurumi.showErrorToast(context, strings.save_template_failed);
          }
        }
      });

  Future<void> _persistTemplate(String name, {String? replaceId}) async {
    if (!mounted) return;
    final draft = ref.read(exportFlowProvider);
    final template = ExportTemplate(
      id: replaceId ?? const Uuid().v4(),
      name: name,
      selection: ExportSelection.custom(draft.nodes),
      includeCredentials: draft.includeCredentials,
      fileNamePattern: draft.fileNamePattern,
      recommendedActions: draft.recommendedActions,
      itemRecommendedActions: draft.itemRecommendedActions,
    );
    final templates = ref.read(exportTemplatesProvider.notifier);
    if (replaceId == null) {
      await templates.save(template);
    } else {
      await templates.replace(template);
    }
    if (mounted &&
        _findTemplate(ref.read(exportTemplatesProvider), template.id) != null) {
      ref
          .read(exportFlowProvider.notifier)
          .markTemplateSaved(template.id, draft);
    }
  }

  Future<void> _deleteTemplate(ExportTemplate template) =>
      _runTemplateAction(() async {
        final strings = context.t.settings.backup_and_restore.export_import;
        final confirmed = await _confirmTemplateAction(
          title: strings.delete_template,
          message: strings.delete_template_message.replaceAll(
            '{name}',
            template.name,
          ),
          confirmLabel: context.t.generic.action.delete,
          destructive: true,
        );
        if (!mounted || !confirmed) return;
        try {
          await ref.read(exportTemplatesProvider.notifier).delete(template.id);
        } catch (_) {
          if (mounted) {
            Kurumi.showErrorToast(context, strings.delete_template_failed);
          }
        }
      });

  Future<bool> _confirmTemplateAction({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => KurumiDialog(
          semanticLabel: title,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                Text(message),
                const SizedBox(height: 16),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(context.t.generic.action.cancel),
                    ),
                    FilledButton(
                      style: destructive
                          ? FilledButton.styleFrom(
                              backgroundColor: Theme.of(context)
                                  .colorScheme
                                  .error,
                              foregroundColor: Theme.of(context)
                                  .colorScheme
                                  .onError,
                            )
                          : null,
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(confirmLabel),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ) ??
      false;
}

ExportTemplate? _findTemplate(
  AsyncValue<List<ExportTemplate>> templates,
  String? id,
) => id == null
    ? null
    : templates.valueOrNull?.firstWhereOrNull((template) => template.id == id);

class _TemplateSaveDialog extends StatefulWidget {
  const _TemplateSaveDialog({required this.title, required this.onSave});

  final String title;
  final Future<void> Function(String) onSave;

  @override
  State<_TemplateSaveDialog> createState() => _TemplateSaveDialogState();
}

class _TemplateSaveDialogState extends State<_TemplateSaveDialog> {
  final _controller = TextEditingController();
  var _saving = false;
  var _failed = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.t.settings.backup_and_restore.export_import;
    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: KurumiDialog(
          semanticLabel: widget.title,
          dismissible: !_saving,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                KurumiTextField(
                  controller: _controller,
                  autofocus: true,
                  enabled: !_saving,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: strings.template_name,
                    errorText: _failed ? strings.save_template_failed : null,
                  ),
                  onChanged: (_) => setState(() => _failed = false),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 16),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: Text(strings.cancel),
                    ),
                    FilledButton(
                      onPressed: _saving || _controller.text.trim().isEmpty
                          ? null
                          : _submit,
                      child: Text(strings.save),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final name = _controller.text.trim();
    if (_saving || name.isEmpty) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.onSave(name);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }
}

class _ExportFileNamePatternField extends StatefulWidget {
  const _ExportFileNamePatternField({
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<_ExportFileNamePatternField> createState() =>
      _ExportFileNamePatternFieldState();
}

class _ExportFileNamePatternFieldState
    extends State<_ExportFileNamePatternField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(covariant _ExportFileNamePatternField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.text != widget.value) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.t.settings.backup_and_restore.export_import;
    final valid = isValidExportFileNamePattern(widget.value);
    final preview = valid
        ? resolveExportFileNamePattern(widget.value, DateTime.now())
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KurumiTextField(
          key: const ValueKey('export-file-name-pattern'),
          controller: _controller,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: strings.file_name_pattern,
            hintText: defaultExportFileNamePattern,
            suffixText: kExportPackageExtension,
            errorText: valid ? null : strings.invalid_file_name_pattern,
          ),
          onChanged: widget.onChanged,
        ),
        const SizedBox(height: 6),
        Text(
          strings.file_name_pattern_help,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (preview != null) ...[
          const SizedBox(height: 4),
          Text(
            strings.file_name_pattern_preview.replaceAll('{name}', preview),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _ImportDefaults extends StatelessWidget {
  const _ImportDefaults({
    required this.descriptors,
    required this.state,
    required this.presentation,
    required this.onChanged,
  });

  final List<ExportSelectionDescriptor> descriptors;
  final ExportFlowState state;
  final ExportSelectionPresentation presentation;
  final void Function(String, String, ImportAction?) onChanged;

  @override
  Widget build(BuildContext context) {
    if (!descriptors.any(
      (descriptor) =>
          descriptor.isCollection && state.nodes.containsKey(descriptor.id),
    )) {
      return const SizedBox.shrink();
    }
    return ExpansionTile(
      title: Text(
        context.t.settings.backup_and_restore.export_import.import_defaults,
      ),
      subtitle: Text(
        context
            .t
            .settings
            .backup_and_restore
            .export_import
            .import_defaults_description,
      ),
      children: [
        ImportRecommendationTree(
          descriptors: descriptors,
          selections: state.nodes,
          presentation: presentation,
          sourceLabel: (id) => _sourceLabel(context, id),
          itemBuilder: (context, sourceId, itemId, item) =>
              KurumiSettingsTile<_ImportDefaultChoice>(
                title: ImportItemLabel(item: item),
                selectedOption: _ImportDefaultChoice.fromAction(
                  state.itemRecommendedActions[sourceId]?[itemId],
                ),
                items: _ImportDefaultChoice.values,
                onChanged: (choice) =>
                    onChanged(sourceId, itemId, choice.action),
                optionBuilder: (choice) => Text(
                  switch (choice.action) {
                    final action? => importActionLabel(context, action),
                    null =>
                      context
                          .t
                          .settings
                          .backup_and_restore
                          .export_import
                          .no_preference,
                  },
                ),
              ),
        ),
      ],
    );
  }
}

enum _ImportDefaultChoice {
  automatic(null),
  update(ImportAction.update),
  merge(ImportAction.merge),
  copy(ImportAction.copy),
  skip(ImportAction.skip);

  const _ImportDefaultChoice(this.action);

  factory _ImportDefaultChoice.fromAction(ImportAction? action) =>
      switch (action) {
        ImportAction.update => update,
        ImportAction.merge => merge,
        ImportAction.copy => copy,
        ImportAction.skip => skip,
        _ => automatic,
      };

  final ImportAction? action;
}

class _TemplatePicker extends StatelessWidget {
  const _TemplatePicker({
    required this.templates,
    required this.activeId,
    required this.onLoad,
    required this.onDelete,
  });

  final AsyncValue<List<ExportTemplate>> templates;
  final String? activeId;
  final ValueChanged<ExportTemplate>? onLoad;
  final ValueChanged<ExportTemplate>? onDelete;

  @override
  Widget build(BuildContext context) {
    return templates.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, _) => const SizedBox.shrink(),
      data: (items) => items.isEmpty
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context
                      .t
                      .settings
                      .backup_and_restore
                      .export_import
                      .saved_templates,
                ),
                Text(
                  context
                      .t
                      .settings
                      .backup_and_restore
                      .export_import
                      .templates_local_only,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final template in items)
                      InputChip(
                        key: ValueKey(template.id),
                        label: Text(template.name),
                        selected: template.id == activeId,
                        onPressed: switch (onLoad) {
                          final load? => () => load(template),
                          null => null,
                        },
                        onDeleted: switch (onDelete) {
                          final delete? => () => delete(template),
                          null => null,
                        },
                        deleteButtonTooltipMessage: context
                            .t
                            .settings
                            .backup_and_restore
                            .export_import
                            .delete_template,
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _ExportSaved extends StatelessWidget {
  const _ExportSaved({required this.receipt});

  final SavedStreamExport receipt;

  @override
  Widget build(BuildContext context) {
    final strings = context.t.settings.backup_and_restore.export_import;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Icon(Icons.check_circle_outline, size: 72),
            const SizedBox(height: 16),
            Text(
              strings.local_media_export_saved.replaceAll(
                '{name}',
                receipt.fileName,
              ),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              strings.export_file_size.replaceAll(
                '{size}',
                Filesize.parse(receipt.byteLength, round: 1),
              ),
              textAlign: TextAlign.center,
            ),
            if (receipt.folderName case final folder?)
              Text(
                strings.export_saved_folder.replaceAll('{folder}', folder),
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(strings.done),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExportReady extends ConsumerStatefulWidget {
  const _ExportReady({required this.state});

  final ExportFlowState state;

  @override
  ConsumerState<_ExportReady> createState() => _ExportReadyState();
}

class _ExportReadyState extends ConsumerState<_ExportReady> {
  late String _fileName;
  var _copyInProgress = false;

  @override
  void initState() {
    super.initState();
    _fileName = p.basename(widget.state.packagePath!);
  }

  @override
  void didUpdateWidget(covariant _ExportReady oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.packagePath != oldWidget.state.packagePath) {
      _fileName = p.basename(widget.state.packagePath!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final path = state.packagePath!;
    final strings = context.t.settings.backup_and_restore.export_import;
    return FutureBuilder<bool>(
      key: ValueKey(path),
      future: ref.watch(_canCopyExportProvider(path).future),
      builder: (context, snapshot) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.check_circle_outline, size: 72),
            const SizedBox(height: 16),
            Text(
              context.t.settings.backup_and_restore.export_import.export_ready,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            ExportReadySummary(
              state: state,
              descriptors: ref.read(exportFlowProvider.notifier).descriptors,
              sourceLabel: (id) => _sourceLabel(context, id),
              onEdit: ref.read(exportFlowProvider.notifier).editSelection,
            ),
            const SizedBox(height: 16),
            Text(
              context.t.settings.backup_and_restore.export_import.file_name,
              style: Theme.of(context).textTheme.labelMedium,
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _fileName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: context
                      .t
                      .settings
                      .backup_and_restore
                      .export_import
                      .edit_file_name,
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _editFileName,
                ),
              ],
            ),
            if (state.packageBytes case final bytes?)
              Text(
                context
                    .t
                    .settings
                    .backup_and_restore
                    .export_import
                    .export_file_size
                    .replaceAll('{size}', Filesize.parse(bytes, round: 1)),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _save(path),
              icon: const Icon(Icons.save_alt),
              label: Text(
                context.t.settings.backup_and_restore.export_import.save,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => SharePlus.instance.share(
                ShareParams(
                  files: [
                    XFile(
                      path,
                      mimeType: 'application/vnd.boorusama.export',
                    ),
                  ],
                ),
              ),
              icon: const Icon(Icons.share),
              label: Text(
                context.t.settings.backup_and_restore.export_import.share,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: (snapshot.data ?? false) && !_copyInProgress
                  ? _copy
                  : null,
              icon: const Icon(Icons.content_copy),
              label: Text(
                strings.copy_base64,
              ),
            ),
            if (snapshot.data == false || snapshot.hasError) ...[
              const SizedBox(height: 8),
              Text(
                snapshot.hasError
                    ? strings.clipboard_export_read_failed
                    : strings.clipboard_unavailable,
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _copy() async {
    if (_copyInProgress) return;
    final path = widget.state.packagePath!;
    bool isCurrentExport() =>
        mounted && ref.read(exportFlowProvider).packagePath == path;

    setState(() => _copyInProgress = true);
    final result = await ref
        .read(exportClipboardServiceProvider)
        .copy(
          path,
          containsCredentials: widget.state.packageContainsCredentials ?? true,
          canWrite: isCurrentExport,
          confirmSensitiveCopy: () async {
            if (!isCurrentExport()) return false;
            final confirmed = await _confirmClipboardCopy(context);
            return confirmed && isCurrentExport();
          },
        );
    if (!mounted) return;
    setState(() => _copyInProgress = false);
    if (!isCurrentExport()) return;
    final strings = context.t.settings.backup_and_restore.export_import;
    switch (result) {
      case ExportClipboardCopyResult.copied:
        Kurumi.showSuccessToast(context, strings.copied);
      case ExportClipboardCopyResult.cancelled:
        break;
      case ExportClipboardCopyResult.tooLarge:
        Kurumi.showErrorToast(context, strings.clipboard_unavailable);
      case ExportClipboardCopyResult.failed:
        Kurumi.showErrorToast(context, strings.clipboard_copy_failed);
    }
  }

  Future<bool> _confirmClipboardCopy(BuildContext context) async {
    final strings = context.t.settings.backup_and_restore.export_import;
    return await showDialog<bool>(
          context: context,
          builder: (context) => KurumiDialog(
            width: 420,
            semanticLabel: strings.clipboard_confirmation_title,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.clipboard_confirmation_title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Text(strings.clipboard_confirmation_body),
                  const SizedBox(height: 16),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: Text(strings.cancel),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: Text(strings.copy),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ) ??
        false;
  }

  Future<void> _editFileName() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _ExportFileNameDialog(initialName: _fileName),
    );
    if (name != null && mounted) {
      setState(() => _fileName = name);
    }
  }

  Future<void> _save(String source) async {
    if (isAndroid()) {
      try {
        final saved = await ref
            .read(androidExportSaveServiceProvider)
            .save(source, fileName: _fileName);
        if (saved && mounted) {
          Kurumi.showSuccessToast(
            context,
            context.t.settings.backup_and_restore.export_import.saved,
          );
        }
      } catch (_) {
        if (mounted) {
          Kurumi.showErrorToast(
            context,
            context.t.settings.backup_and_restore.export_import.save_failed,
          );
        }
      }
      return;
    }
    return pickDirectoryPathToastOnError(
      context: context,
      picker: ref.read(appFilePickerProvider),
      onPick: (directory) async {
        final fs = ref.read(appFileSystemProvider);
        await copyExportToDirectory(fs, source, directory, fileName: _fileName);
        if (mounted) {
          Kurumi.showSuccessToast(
            context,
            context.t.settings.backup_and_restore.export_import.saved,
          );
        }
      },
    );
  }
}

class _ExportFileNameDialog extends StatefulWidget {
  const _ExportFileNameDialog({required this.initialName});

  final String initialName;

  @override
  State<_ExportFileNameDialog> createState() => _ExportFileNameDialogState();
}

class _ExportFileNameDialogState extends State<_ExportFileNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final stem = exportFileNameStem(widget.initialName);
    _controller = TextEditingController(text: stem);
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: stem.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = normalizedExportFileName(_controller.text);
    if (name != null) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.t.settings.backup_and_restore.export_import;
    final name = normalizedExportFileName(_controller.text);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: KurumiDialog(
        width: 420,
        semanticLabel: strings.edit_file_name,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.edit_file_name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              KurumiTextField(
                key: const ValueKey('export-file-name-input'),
                controller: _controller,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: strings.file_name,
                  suffixText: kExportPackageExtension,
                  errorText: name == null ? strings.invalid_file_name : null,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(strings.cancel),
                    ),
                    FilledButton(
                      onPressed: name == null ? null : _submit,
                      child: Text(strings.save),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ExportReadySummary extends StatelessWidget {
  const ExportReadySummary({
    super.key,
    required this.state,
    required this.descriptors,
    required this.sourceLabel,
    required this.onEdit,
  });

  final ExportFlowState state;
  final List<ExportSelectionDescriptor> descriptors;
  final String Function(String) sourceLabel;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final strings = context.t.settings.backup_and_restore.export_import;
    return Column(
      children: [
        Text(
          state.isFull ? strings.full_export : strings.custom_export,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (state.isFull)
          Text(strings.full_export_description, textAlign: TextAlign.center)
        else
          for (final descriptor in descriptors)
            if (state.nodes[descriptor.id] case final selection?)
              Text(
                _selectionSummary(
                  context,
                  descriptor,
                  selection,
                  sourceLabel(descriptor.id),
                ),
              ),
        TextButton.icon(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined),
          label: Text(strings.edit_selection),
        ),
      ],
    );
  }

  String _selectionSummary(
    BuildContext context,
    ExportSelectionDescriptor descriptor,
    ExportNodeSelection selection,
    String label,
  ) {
    final strings = context.t.settings.backup_and_restore.export_import;
    if (!descriptor.isCollection) {
      return strings.source_selected
          .replaceAll('{source}', label)
          .replaceAll('{selection}', strings.selected);
    }
    if (selection.kind == ExportNodeSelectionKind.all) {
      return strings.source_selected
          .replaceAll('{source}', label)
          .replaceAll('{selection}', strings.all_including_future);
    }
    return strings.source_selected_count
        .replaceAll('{source}', label)
        .replaceAll('{count}', '${selection.childIds.length}');
  }
}

String _sourceLabel(BuildContext context, String id) => switch (id) {
  localMediaBackupSourceId => context.t.local_media.title,
  'profiles' =>
    context.t.settings.backup_and_restore.export_import.sources.profiles,
  'settings' =>
    context.t.settings.backup_and_restore.export_import.sources.settings,
  'favorite_tags' =>
    context.t.settings.backup_and_restore.export_import.sources.favorite_tags,
  'search_histories' =>
    context.t.settings.backup_and_restore.export_import.sources.search_history,
  'downloads' =>
    context.t.settings.backup_and_restore.export_import.sources.downloads,
  'blacklisted_tags' =>
    context
        .t
        .settings
        .backup_and_restore
        .export_import
        .sources
        .blacklisted_tags,
  'bookmarks' =>
    context.t.settings.backup_and_restore.export_import.sources.bookmarks,
  followingTopicsBackupSourceId =>
    context
        .t
        .settings
        .backup_and_restore
        .export_import
        .sources
        .following_topics,
  topicFeedsBackupSourceId =>
    context.t.settings.backup_and_restore.export_import.sources.topic_feeds,
  _ => id,
};

ExportSelectionPresentation _localizedPresentation(
  BuildContext context,
  ExportSelectionPresentation presentation,
) => ExportSelectionPresentation(
  items: {
    ...presentation.items,
    'ungrouped': ExportItemPresentation(
      label: context.t.bookmark.groups.default_group,
    ),
    'home': ExportItemPresentation(label: context.t.following_topics.home),
  },
);
