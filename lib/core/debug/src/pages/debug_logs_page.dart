// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:readmore/readmore.dart';

// Project imports:
import '../../../../foundation/clipboard.dart';
import '../../../../foundation/filesystem.dart';
import '../../../../foundation/loggers.dart';
import '../../../settings/providers.dart';
import '../data/log_export.dart';
import '../logging/log_formatter.dart';
import '../providers/providers.dart';
import '../types/log_data.dart';
import '../types/write_log_status.dart';
import '../widgets/log_text_highlighting.dart';

class DebugLogsPage extends ConsumerStatefulWidget {
  const DebugLogsPage({super.key});

  @override
  ConsumerState<DebugLogsPage> createState() => _DebugLogsPageState();
}

class _DebugLogsPageState extends ConsumerState<DebugLogsPage> {
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  String? _service;
  LogLevel? _level;
  var _query = '';
  var _exporting = false;

  bool get _hasFilters =>
      _service != null || _level != null || _query.isNotEmpty;

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<LogData> _filter(
    List<LogData> logs, {
    required String? service,
    required LogLevel? level,
    required String query,
  }) {
    if (service == null && level == null && query.isEmpty) return logs;
    return [
      for (final log in logs)
        if ((service == null || log.serviceName == service) &&
            (level == null || log.level == level) &&
            (query.isEmpty ||
                log.message.toLowerCase().contains(query) ||
                log.serviceName.toLowerCase().contains(query) ||
                (log.eventId?.toLowerCase().contains(query) ?? false)))
          log,
    ];
  }

  void _updateFilters(VoidCallback update) {
    setState(update);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _resetFilters() {
    _searchController.clear();
    _updateFilters(() {
      _query = '';
      _service = null;
      _level = null;
    });
  }

  Future<void> _export({required bool filtered, required bool copy}) async {
    if (_exporting) return;
    final logger = ref.read(appLoggerProvider);
    final snapshot = logger.logs;
    final reportContext = logger.reportContext;
    final redactionRevision = logger.redactionRevision;
    final labels = context.t.settings.debug_logs;
    final service = _service;
    final level = _level;
    final query = _query;

    // A file save may wait for the downloads path. Apply any redaction made
    // since the export started to the original snapshot.
    String buildReport() {
      final redacted = logger.redactionRevision != redactionRevision;
      final all = redacted
          ? snapshot.map((log) => log.withoutSensitiveDetails()).toList()
          : snapshot;
      final logs = filtered
          ? _filter(all, service: service, level: level, query: query)
          : all;
      return formatLogs(
        logs,
        context: {
          ...reportContext,
          if (redacted) 'sensitiveDetailsRedacted': 'true',
          'recordScope': filtered ? 'filtered' : 'all',
          'recordCount': '${logs.length}',
        },
      );
    }

    setState(() => _exporting = true);
    try {
      if (copy) {
        await AppClipboard.copyAndToast(
          context,
          buildReport(),
          message: labels.logs_copied,
        );
        return;
      }

      final result = await writeLogs(
        ref.read(appFileSystemProvider),
        buildReport,
      );
      if (!mounted) return;
      switch (result) {
        case WriteLogSuccess(:final filePath):
          Kurumi.showSuccessToast(
            context,
            labels.logs_saved(path: filePath),
            duration: KurumiDurations.longToast,
          );
        case WriteLogFailure():
          Kurumi.showErrorToast(context, labels.export_failed);
      }
    } catch (_) {
      if (mounted) Kurumi.showErrorToast(context, labels.export_failed);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(debugLogsProvider);
    final logger = ref.watch(appLoggerProvider);
    final logs = _filter(all, service: _service, level: _level, query: _query);
    final services = all.map((log) => log.serviceName).toSet().toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final labels = context.t.settings.debug_logs;
    final canExport = !_exporting && all.isNotEmpty;
    final canExportFiltered = canExport && _hasFilters && logs.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(labels.debug_logs),
        actions: [
          KurumiPopupMenuButton(
            tooltip: labels.export_logs,
            semanticLabel: labels.export_logs,
            icon: const Icon(Symbols.ios_share),
            enabled: canExport,
            items: [
              KurumiPopupMenuItem(
                title: Text(labels.copy_all),
                onTap: () => _export(filtered: false, copy: true),
              ),
              KurumiPopupMenuItem(
                title: Text(labels.copy_filtered),
                onTap: canExportFiltered
                    ? () => _export(filtered: true, copy: true)
                    : null,
              ),
              KurumiPopupMenuItem(
                title: Text(labels.save_all),
                onTap: () => _export(filtered: false, copy: false),
              ),
              KurumiPopupMenuItem(
                title: Text(labels.save_filtered),
                onTap: canExportFiltered
                    ? () => _export(filtered: true, copy: false)
                    : null,
              ),
            ],
          ),
          KurumiPopupMenuButton(
            tooltip: labels.log_options,
            semanticLabel: labels.log_options,
            items: [
              KurumiPopupMenuItem(
                title: Text(
                  logger.verboseCaptureActive
                      ? labels.stop_capture
                      : labels.start_capture,
                ),
                onTap: logger.verboseCaptureActive
                    ? logger.stopVerboseCapture
                    : logger.startVerboseCapture,
              ),
              KurumiPopupMenuItem(
                title: Text(
                  logger.includesSensitiveDetails
                      ? labels.redact_sensitive
                      : labels.include_sensitive,
                ),
                onTap: () => logger.setIncludeSensitiveDetails(
                  !logger.includesSensitiveDetails,
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: logs.isEmpty
          ? null
          : KurumiScrollToTop(
              scrollController: _scrollController,
              child: KurumiScrollToTopButton(
                onPressed: () {
                  if (!_scrollController.hasClients) return;
                  _scrollController.animateToWithAccessibility(
                    _scrollController.position.minScrollExtent,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                    reduceAnimations: ref
                        .read(settingsProvider)
                        .reduceAnimations,
                  );
                },
              ),
            ),
      body: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight),
              child: SingleChildScrollView(
                primary: false,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      KurumiSearchBar(
                        controller: _searchController,
                        hintText: labels.search_logs,
                        onChanged: (value) => _updateFilters(() {
                          _query = value.trim().toLowerCase();
                        }),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        children: [
                          _FilterMenu(
                            icon: Icons.category_outlined,
                            label: labels.service,
                            value: _service,
                            items: [
                              _ServiceOptions(
                                services: services,
                                selected: _service,
                                onSelected: (service) => _updateFilters(
                                  () => _service = service,
                                ),
                              ),
                            ],
                          ),
                          _FilterMenu(
                            icon: Icons.flag_outlined,
                            label: labels.severity,
                            value: _level == null
                                ? null
                                : _levelLabel(context, _level!),
                            items: [
                              for (final level in [null, ...LogLevel.values])
                                KurumiPopupMenuItem(
                                  title: Text(
                                    level == null
                                        ? labels.all
                                        : _levelLabel(context, level),
                                  ),
                                  trailing: level == _level
                                      ? const Icon(Icons.check)
                                      : null,
                                  onTap: () =>
                                      _updateFilters(() => _level = level),
                                ),
                            ],
                          ),
                        ],
                      ),
                      if (logger.verboseCaptureActive)
                        Text(
                          labels.capture_active,
                          textAlign: TextAlign.center,
                        ),
                      if (logger.includesSensitiveDetails)
                        Text(
                          labels.sensitive_active,
                          textAlign: TextAlign.center,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: logs.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        primary: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _hasFilters ? labels.no_matches : labels.no_logs,
                            ),
                            if (_hasFilters)
                              TextButton(
                                onPressed: _resetFilters,
                                child: Text(labels.reset_filters),
                              ),
                          ],
                        ),
                      ),
                    )
                  : _LogsList(logs: logs, scrollController: _scrollController),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterMenu extends StatelessWidget {
  const _FilterMenu({
    required this.icon,
    required this.label,
    required this.value,
    required this.items,
  });

  final IconData icon;
  final String label;
  final String? value;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final description =
        '$label · ${value ?? context.t.settings.debug_logs.all}';
    return KurumiPopupMenuButton(
      semanticLabel: description,
      tooltip: description,
      maxWidth: 280,
      items: items,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                value ?? label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      ),
    );
  }
}

class _ServiceOptions extends StatefulWidget {
  const _ServiceOptions({
    required this.services,
    required this.selected,
    required this.onSelected,
  });

  final List<String> services;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  State<_ServiceOptions> createState() => _ServiceOptionsState();
}

class _ServiceOptionsState extends State<_ServiceOptions> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final labels = context.t.settings.debug_logs;
    final services = widget.services.where(
      (service) => service.toLowerCase().contains(_query),
    );
    return SizedBox(
      width: 260,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KurumiSearchBar(
            dense: true,
            hintText: labels.search_services,
            onChanged: (value) => setState(() {
              _query = value.trim().toLowerCase();
            }),
          ),
          KurumiPopupMenuItem(
            title: Text(labels.all),
            trailing: widget.selected == null ? const Icon(Icons.check) : null,
            onTap: () => widget.onSelected(null),
          ),
          for (final service in services)
            KurumiPopupMenuItem(
              title: Text(service),
              trailing: widget.selected == service
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => widget.onSelected(service),
            ),
          if (services.isEmpty && _query.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(labels.no_services),
            ),
        ],
      ),
    );
  }
}

String _levelLabel(BuildContext context, LogLevel level) {
  final labels = context.t.settings.debug_logs;
  return switch (level) {
    LogLevel.debug => labels.debug,
    LogLevel.verbose => labels.verbose,
    LogLevel.info => labels.info,
    LogLevel.warning => labels.warning,
    LogLevel.error => labels.error,
  };
}

class _LogsList extends StatelessWidget {
  const _LogsList({
    required this.logs,
    required this.scrollController,
  });

  final List<LogData> logs;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Kurumi.themeOf(context).colorScheme;
    final colors = LogTextColors.forBrightness(colorScheme.brightness);
    final annotations = logTextAnnotations(colors);
    // Buffered records can arrive late. Keep the latest publications first
    // when multiple events share a capture timestamp.
    final newestFirst = logs.reversed.toList();
    mergeSort(newestFirst, compare: (a, b) => b.dateTime.compareTo(a.dateTime));

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      controller: scrollController,
      itemCount: newestFirst.length,
      itemBuilder: (context, index) {
        final log = newestFirst[index];

        return SelectionArea(
          key: ObjectKey(log),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  log.dateTime.toString(),
                  style: TextStyle(
                    color: colors.muted,
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        _levelLabel(context, log.level),
                        log.serviceName,
                        ?log.eventId,
                      ].join(' · '),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: colors.text,
                      ),
                    ),
                    ReadMoreText(
                      log.message,
                      annotations: annotations,
                      trimCollapsedText: context.t.misc.trailing_more,
                      trimExpandedText: context.t.misc.trailing_less,
                      trimMode: TrimMode.Line,
                      trimLines: 3,
                      style: TextStyle(
                        fontSize: 13,
                        color: switch (log.level) {
                          LogLevel.warning => colors.warning,
                          LogLevel.error => colors.error,
                          _ => colors.text,
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
