// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/picker.dart';
import '../../../foundation/platform.dart';
import '../../settings/providers.dart';
import '../zip/providers.dart';
import 'alert.dart';
import 'failure.dart';
import 'providers.dart';
import 'repo_android.dart';
import 'types.dart';

class AutoBackupSection extends ConsumerWidget {
  const AutoBackupSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Kurumi.themeOf(context);
    final colorScheme = theme.colorScheme;
    final settings = ref.watch(settingsProvider.select((s) => s.autoBackup));
    final settingsNotifier = ref.watch(settingsNotifierProvider.notifier);
    final isLoading = ref.watch(
      backupProvider.select((s) => s.isActive),
    );
    final storagePath = ref
        .watch(autoBackupDefaultDirectoryPathProvider)
        .maybeWhen(
          data: (defaultPath) => settings.userSelectedPath ?? defaultPath,
          orElse: () => null,
        );

    final hasValidPath = isAndroid()
        ? AutoBackupRepositoryAndroid.isTree(storagePath)
        : storagePath != null;
    final canEnableAutoBackup = !isLoading && hasValidPath;

    final retentionOptions = <int>{
      ...AutoBackupSettings.retentionOptions,
      settings.maxBackups,
    }.toList()..sort();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Material(
        color: colorScheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            KurumiSwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              title: Text(context.t.settings.auto_backup.enable_auto_backup),
              value: settings.enabled && hasValidPath,
              onChanged: canEnableAutoBackup
                  ? (enabled) async {
                      final saved = await settingsNotifier.updateWith(
                        (current) => current.copyWith(
                          autoBackup: current.autoBackup.copyWith(
                            enabled: enabled,
                          ),
                        ),
                      );
                      if (saved &&
                          enabled &&
                          context.mounted &&
                          ref.read(settingsProvider).autoBackup.enabled) {
                        await ref
                            .read(autoBackupAlertProvider.notifier)
                            .requestPermission();
                      }
                    }
                  : null,
            ),

            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              title: Text(context.t.settings.auto_backup.backup_location),
              subtitle: Text(
                ref
                    .watch(autoBackupDefaultDirectoryPathProvider)
                    .when(
                      data: (defaultPath) {
                        final location =
                            settings.userSelectedPath ?? defaultPath;
                        if (location == null) {
                          return context.t.settings.auto_backup.no_location;
                        }
                        return ref
                            .watch(
                              autoBackupDirectoryDisplayPathProvider(location),
                            )
                            .when(
                              data: (path) =>
                                  path ??
                                  context
                                      .t
                                      .settings
                                      .auto_backup
                                      .backup_location,
                              loading: () =>
                                  context.t.settings.data_and_storage.loading,
                              error: (_, _) => context
                                  .t
                                  .settings
                                  .auto_backup
                                  .backup_location,
                            );
                      },
                      loading: () =>
                          context.t.settings.data_and_storage.loading,
                      error: (_, _) => context.t.generic.errors.unknown,
                    ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.hintColor,
                ),
              ),
              trailing: TextButton(
                onPressed: isLoading
                    ? null
                    : () async {
                        if (isAndroid()) {
                          try {
                            final path =
                                await AutoBackupRepositoryAndroid.pickDirectory();
                            if (path != null && context.mounted) {
                              await ref
                                  .read(autoBackupDirectoryRecoveryProvider)
                                  .selectDirectory(path);
                            }
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    _autoBackupFailureMessage(
                                      context,
                                      AutoBackupFailure.fromError(error),
                                    ),
                                  ),
                                ),
                              );
                            }
                          }
                        } else {
                          await pickDirectoryPathToastOnError(
                            context: context,
                            picker: ref.read(appFilePickerProvider),
                            onPick: (path) => _updateSettings(
                              settingsNotifier,
                              settings.copyWith(userSelectedPath: () => path),
                            ),
                            initialDirectory: storagePath,
                          );
                        }
                      },
                child: Text(
                  ref
                      .watch(autoBackupDefaultDirectoryPathProvider)
                      .maybeWhen(
                        data: (defaultPath) =>
                            settings.userSelectedPath != null ||
                                defaultPath != null
                            ? context.t.settings.auto_backup.change
                            : context.t.generic.action.select,
                        orElse: () => context.t.settings.auto_backup.change,
                      ),
                ),
              ),
            ),
            if (!hasValidPath) const _SelectLocationRequestBanner(),
            if (ref.watch(autoBackupFailureProvider) ??
                    ref.watch(autoBackupAlertProvider)
                case final failure?)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _autoBackupFailureMessage(context, failure),
                  style: TextStyle(color: colorScheme.error),
                ),
              ),
            if (settings.enabled && hasValidPath) ...[
              _BackupOptionTile(
                title: Text(context.t.settings.auto_backup.backup_frequency),
                selectedOption: settings.frequency,
                items: AutoBackupFrequency.values,
                onChanged: (frequency) => _updateSettings(
                  settingsNotifier,
                  settings.copyWith(frequency: frequency),
                ),
                optionBuilder: (frequency) => Text(
                  switch (frequency) {
                    AutoBackupFrequency.daily =>
                      context.t.settings.auto_backup.frequency.daily,
                    AutoBackupFrequency.weekly =>
                      context.t.settings.auto_backup.frequency.weekly,
                  },
                ),
              ),
              _BackupOptionTile(
                title: Text(context.t.settings.auto_backup.maximum_backups),
                selectedOption: settings.maxBackups,
                items: retentionOptions,
                onChanged: (maxBackups) => _updateSettings(
                  settingsNotifier,
                  settings.copyWith(maxBackups: maxBackups),
                ),
                optionBuilder: (count) =>
                    Text(context.t.settings.auto_backup.backup_count(n: count)),
              ),
              const Divider(height: 1),
              const _StatusTile(),
            ],
          ],
        ),
      ),
    );
  }

  void _updateSettings(
    SettingsNotifier settingsNotifier,
    AutoBackupSettings newAutoBackup,
  ) {
    settingsNotifier.updateWith(
      (s) => s.copyWith(autoBackup: newAutoBackup),
    );
  }
}

String _autoBackupFailureMessage(
  BuildContext context,
  AutoBackupFailure failure,
) {
  if (failure.requiresFolderAccess) {
    final message = context.t.settings.auto_backup.folder_access_error;
    return failure.stage == null ? message : '$message\n[${failure.stage}]';
  }
  return context.t.settings.backup_and_restore.export_operation_failed
      .replaceAll('{error}', failure.diagnostic);
}

class _SelectLocationRequestBanner extends StatelessWidget {
  const _SelectLocationRequestBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Kurumi.themeOf(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 12,
      ),
      margin: const EdgeInsets.only(
        left: 12,
        right: 12,
        bottom: 12,
      ),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline,
            color: colorScheme.primary,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              context.t.settings.auto_backup.select_location,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusTile extends ConsumerWidget {
  const _StatusTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Kurumi.themeOf(context);
    final colorScheme = theme.colorScheme;
    final isLoading = ref.watch(
      backupProvider.select((s) => s.isActive),
    );
    final settings = ref.watch(settingsProvider.select((s) => s.autoBackup));

    final needsBackup =
        settings.shouldBackup(ref.watch(appPlatformProvider)) ||
        ref.watch(autoBackupFailureProvider) != null ||
        ref.watch(autoBackupAlertProvider) != null;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t.settings.auto_backup.last_backup(
              lastBackup: _getLastBackupDisplay(context, settings),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            needsBackup
                ? context.t.settings.auto_backup.backup_needed
                : context.t.settings.auto_backup.up_to_date,
            style: theme.textTheme.bodySmall?.copyWith(
              color: needsBackup ? colorScheme.error : colorScheme.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          isLoading
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(context.t.settings.auto_backup.backing_up),
                    ),
                  ],
                )
              : FilledButton(
                  onPressed: () async {
                    await ref
                        .read(backupProvider.notifier)
                        .performManualAutoBackup(settings);
                  },
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(context.t.settings.auto_backup.backup_now),
                ),
        ],
      ),
    );
  }
}

String _getLastBackupDisplay(
  BuildContext context,
  AutoBackupSettings settings,
) => switch (settings.lastBackupTime) {
  null => context.t.settings.backup_and_restore.never,
  final time => switch (DateTime.now().difference(time)) {
    final diff when diff.inDays > 0 => context.t.time.timeago.days.replaceAll(
      '{days}',
      diff.inDays.toString(),
    ),
    final diff when diff.inHours > 0 => context.t.time.timeago.hours.replaceAll(
      '{hours}',
      diff.inHours.toString(),
    ),
    final diff when diff.inMinutes > 0 =>
      context.t.time.timeago.minutes.replaceAll(
        '{minutes}',
        diff.inMinutes.toString(),
      ),
    _ => context.t.time.timeago.just_now,
  },
};

class _BackupOptionTile<T> extends StatelessWidget {
  const _BackupOptionTile({
    required this.title,
    required this.selectedOption,
    required this.items,
    required this.onChanged,
    required this.optionBuilder,
  });

  final Widget title;
  final T selectedOption;
  final List<T> items;
  final ValueChanged<T> onChanged;
  final Widget Function(T) optionBuilder;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        DropdownButton<T>(
          value: selectedOption,
          isExpanded: true,
          itemHeight: null,
          onChanged: (value) {
            if (value != null) onChanged(value);
          },
          items: [
            for (final value in items)
              DropdownMenuItem<T>(
                value: value,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: optionBuilder(value),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}
