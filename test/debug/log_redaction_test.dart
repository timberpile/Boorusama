import 'dart:io';

import 'package:boorusama/core/debug/data.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('URL redaction retains only the HTTP origin', () {
    for (final url in [
      'https://example.com:8443',
      'https://example.com:8443/path-secret?tags=search-secret',
      'https://user:password@example.com:8443/api?api%5Fkey=secret#fragment',
    ]) {
      expect(redactLogUri(Uri.parse(url)), 'https://example.com:8443');
      expect(redactLogMessage('GET $url'), 'GET https://example.com:8443');
    }
    expect(
      redactLogUri(Uri.parse('app://example.com/secret')),
      '[REDACTED URL]',
    );
    expect(
      redactLogMessage(
        'GET https%3A%2F%2Fexample.com%2Fsecret%3Ftags%3Dprivate',
      ),
      'GET [REDACTED URL]',
    );
  });

  test('report, console and new sessions start redacted', () {
    final destination = _RecordingLogger();
    final logger = AppLogger(
      output: MultiChannelLogger(loggers: [destination]),
    );
    logger.info(
      'Network',
      'https://user:SECRET@example.com/SECRET?tags=SECRET#SECRET\n'
          'Authorization: Bearer SECRET\n'
          'Cookie: session=SECRET\n'
          '{"nested":{"password":"SECRET","refresh_token":"SECRET"}}',
      sensitiveMessage: 'STARTUP_SECRET',
    );
    expect(logger.dump(), isNot(contains('SECRET')));
    expect(logger.dump(), contains('example.com'));
    expect(logger.logs.single.sensitiveMessage, isNull);
    expect(destination.messages.single, isNot(contains('SECRET')));

    logger.setIncludeSensitiveDetails(true);
    logger.logEvent(
      'Network',
      'test_event',
      'safe details',
      level: LogLevel.info,
      sensitiveMessage: 'ACTIVE_SECRET',
    );
    expect(logger.dump(), contains('ACTIVE_SECRET'));
    expect(logger.dump(), contains('SENSITIVE DETAILS INCLUDED'));
    expect(logger.dump(), isNot(contains('STARTUP_SECRET')));
    expect(destination.messages.last, '[test_event] safe details');
    expect(AppLogger().includesSensitiveDetails, isFalse);

    logger.setIncludeSensitiveDetails(false);
    logger.setIncludeSensitiveDetails(true);
    expect(logger.dump(), isNot(contains('SECRET')));
    expect(logger.logs.last.eventId, 'test_event');
    expect(logger.logs.last.sensitiveMessage, isNull);
  });

  test('quoted credential values can contain escaped quotation marks', () {
    final logger = AppLogger()
      ..info('Legacy', r'''{"password":"first\"PRIVATE_PASSWORD"}''')
      ..info('Legacy', r'''secret='first\'PRIVATE_SECRET' ''');

    expect(logger.logs.first.message, '{"password":[REDACTED]}');
    expect(logger.logs.last.message, 'secret=[REDACTED] ');
    expect(logger.dump(), isNot(contains('PRIVATE')));
  });

  test('file and clipboard formatter use the same snapshot', () async {
    final directory = await Directory.systemTemp.createTemp('booru-log-test-');
    addTearDown(() => directory.delete(recursive: true));
    final logger = AppLogger()..setIncludeSensitiveDetails(true);
    logger.updateReportContext({'networkTransports': 'wifi'});
    logger.logEvent(
      'Verification',
      'solver_result',
      'safe details',
      level: LogLevel.warning,
      sensitiveMessage: 'RAW_SECRET',
    );

    Future<String> save() => writeDebugLogsToFilePath(
      const IoFileSystem(),
      directory.path,
      logger.logs,
      context: logger.reportContext,
    );

    final sensitiveFile = await save();
    expect(await File(sensitiveFile).readAsString(), logger.dump());
    expect(logger.dump(), contains('[warning][Verification][solver_result]'));

    logger.setIncludeSensitiveDetails(false);
    final safeFile = await save();
    expect(safeFile, isNot(sensitiveFile));
    expect(await File(safeFile).readAsString(), logger.dump());
    expect(logger.dump(), isNot(contains('RAW_SECRET')));
  });
}

class _RecordingLogger implements Logger {
  final messages = <String>[];

  @override
  String getDebugName() => 'test';

  @override
  void info(String serviceName, String message, {String? sensitiveMessage}) {
    messages.add(sensitiveMessage ?? message);
  }

  @override
  void warn(String serviceName, String message, {String? sensitiveMessage}) =>
      info(serviceName, message, sensitiveMessage: sensitiveMessage);

  @override
  void error(String serviceName, String message, {String? sensitiveMessage}) =>
      info(serviceName, message, sensitiveMessage: sensitiveMessage);

  @override
  void verbose(
    String serviceName,
    String message, {
    String? sensitiveMessage,
  }) => info(serviceName, message, sensitiveMessage: sensitiveMessage);

  @override
  void debug(String serviceName, String message, {String? sensitiveMessage}) =>
      info(serviceName, message, sensitiveMessage: sensitiveMessage);
}
