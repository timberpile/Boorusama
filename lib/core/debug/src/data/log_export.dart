// Package imports:
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

// Project imports:
import '../../../../foundation/filesystem.dart';
import '../../../downloads/path/types.dart';
import '../logging/log_formatter.dart';
import '../types/log_data.dart';
import '../types/write_log_status.dart';

Future<WriteLogStatus> writeLogs(
  AppFileSystem fs,
  String Function() buildReport,
) async => switch (await tryGetDownloadDirectory(fs)) {
  DownloadDirectoryFailure(:final message) => WriteLogFailure(
    message ?? 'Failed to get download directory',
  ),
  DownloadDirectorySuccess(:final path) => WriteLogSuccess(
    await _writeReport(fs, path, buildReport()),
  ),
};

Future<String> writeDebugLogsToFilePath(
  AppFileSystem fs,
  String directoryPath,
  List<LogData> logs, {
  Map<String, String> context = const {},
}) => _writeReport(fs, directoryPath, formatLogs(logs, context: context));

Future<String> _writeReport(
  AppFileSystem fs,
  String directoryPath,
  String report,
) async {
  final now = DateTime.now();
  final timestamp = DateFormat('yyyyMMdd_HHmmss_SSS').format(now);
  final filePath = p.join(
    directoryPath,
    'boorusama_logs_${timestamp}_${now.microsecond}.txt',
  );
  await fs.writeString(filePath, report);
  return filePath;
}
