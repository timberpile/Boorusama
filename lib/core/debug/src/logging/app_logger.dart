import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../../../../foundation/loggers/logger.dart';
import '../types/log_capture_buffer.dart';
import '../types/log_data.dart';
import 'log_formatter.dart';
import 'log_redaction.dart';

class AppLogger extends ChangeNotifier implements Logger, EventLogSink {
  AppLogger({
    LogLevel initialLevel = LogLevel.info,
    this.output,
    DateTime Function()? now,
  }) : _normalLevel = initialLevel,
       _now = now ?? DateTime.now;

  static const captureDuration = Duration(minutes: 15);
  static const retainedEntries = 2000;
  static const maxMessageLength = 4096;

  final Logger? output;
  final DateTime Function() _now;
  final Map<String, String> _reportContext = {
    'app': 'unknown',
    'platform': defaultTargetPlatform.name,
    'webViewEngineFromUserAgent': 'unknown',
    'networkTransports': 'unknown',
    'vpnRoute': 'unknown',
  };
  final _logs = ListQueue<LogData>();
  final _captureBuffers = <LogCaptureBuffer>{};
  var _includeSensitiveDetails = false;
  var _redactionRevision = 0;
  LogLevel _normalLevel;
  Timer? _captureTimer;
  DateTime? _captureDeadline;

  bool get includesSensitiveDetails => _includeSensitiveDetails;

  /// Changes whenever retained sensitive details are removed.
  int get redactionRevision => _redactionRevision;

  bool get verboseCaptureActive => switch (_captureDeadline) {
    final deadline? => _now().isBefore(deadline),
    null => false,
  };

  LogLevel get currentLevel =>
      verboseCaptureActive ? LogLevel.debug : _normalLevel;

  Map<String, String> get reportContext => Map.unmodifiable({
    ..._reportContext,
    'sensitiveDetailsRedacted': '${!includesSensitiveDetails}',
  });

  void updateReportContext(Map<String, String> values) {
    for (final entry in values.entries) {
      _reportContext[_safeText(entry.key)] = _safeText(entry.value);
    }
  }

  void setIncludeSensitiveDetails(bool include) {
    if (include == _includeSensitiveDetails) return;
    _includeSensitiveDetails = include;
    if (!include) {
      _redactionRevision++;
      for (final buffer in _captureBuffers) {
        buffer.removeSensitiveDetails();
      }
      final count = _logs.length;
      for (var index = 0; index < count; index++) {
        _logs.addLast(_logs.removeFirst().withoutSensitiveDetails());
      }
    }
    notifyListeners();
  }

  void startVerboseCapture() {
    if (verboseCaptureActive) return;
    _captureTimer?.cancel();
    _captureDeadline = _now().add(captureDuration);
    _captureTimer = Timer(captureDuration, stopVerboseCapture);
    notifyListeners();
  }

  void stopVerboseCapture() {
    final timer = _captureTimer;
    if (timer == null) return;
    timer.cancel();
    _captureTimer = null;
    _captureDeadline = null;
    notifyListeners();
  }

  void updateLevel(LogLevel newLevel) => _normalLevel = newLevel;

  @override
  String getDebugName() => 'App Logger';

  void _record(
    LogLevel level,
    String serviceName,
    String message,
    String? sensitiveMessage, {
    String? eventId,
  }) {
    final entry = captureEntry(
      serviceName,
      message,
      level: level,
      sensitiveMessage: sensitiveMessage,
      eventId: eventId,
    );
    if (entry == null) return;
    _append(entry);
    notifyListeners();
  }

  /// Attaches pending capture to log clearing and privacy changes.
  VoidCallback attachCaptureBuffer(LogCaptureBuffer buffer) {
    if (!_captureBuffers.add(buffer)) {
      throw StateError('Capture buffer is already attached');
    }
    return () {
      _captureBuffers.remove(buffer);
      buffer.clearAtOrBelow(LogLevel.error);
    };
  }

  /// Captures details now, preserving the timestamp for delayed publication.
  LogData? captureEntry(
    String serviceName,
    String message, {
    LogLevel level = LogLevel.info,
    String? sensitiveMessage,
    String? eventId,
  }) => level.shouldLog(currentLevel)
      ? _createEntry(
          dateTime: _now(),
          level: level,
          serviceName: serviceName,
          message: message,
          sensitiveMessage: sensitiveMessage,
          eventId: eventId,
        )
      : null;

  /// Publishes captured entries without losing the original event metadata.
  void publishEntries(Iterable<LogData> entries) {
    var changed = false;
    for (final entry in entries) {
      _append(
        _createEntry(
          dateTime: entry.dateTime,
          level: entry.level,
          serviceName: entry.serviceName,
          message: entry.safeMessage,
          sensitiveMessage: entry.sensitiveMessage,
          eventId: entry.eventId,
        ),
      );
      changed = true;
    }
    if (changed) notifyListeners();
  }

  LogData _createEntry({
    required DateTime dateTime,
    required LogLevel level,
    required String serviceName,
    required String message,
    required String? sensitiveMessage,
    required String? eventId,
  }) => LogData(
    dateTime: dateTime,
    serviceName: _safeText(serviceName),
    safeMessage: _safeText(message),
    sensitiveMessage: includesSensitiveDetails && sensitiveMessage != null
        ? _boundedText(sensitiveMessage)
        : null,
    level: level,
    eventId: eventId == null ? null : _safeText(eventId),
  );

  void _append(LogData entry) {
    if (_logs.length == retainedEntries) _logs.removeFirst();
    _logs.addLast(entry);
    final destination = output;
    if (destination == null) return;
    if (entry.eventId case final eventId?) {
      destination.logEvent(
        entry.serviceName,
        eventId,
        entry.safeMessage,
        level: entry.level,
      );
    } else {
      destination.log(entry.serviceName, entry.safeMessage, level: entry.level);
    }
  }

  @override
  void writeEvent(
    String serviceName,
    String eventId,
    String message, {
    required LogLevel level,
    String? sensitiveMessage,
  }) => _record(
    level,
    serviceName,
    message,
    sensitiveMessage,
    eventId: eventId,
  );

  @override
  void error(String serviceName, String message, {String? sensitiveMessage}) =>
      _record(LogLevel.error, serviceName, message, sensitiveMessage);

  @override
  void warn(String serviceName, String message, {String? sensitiveMessage}) =>
      _record(LogLevel.warning, serviceName, message, sensitiveMessage);

  @override
  void info(String serviceName, String message, {String? sensitiveMessage}) =>
      _record(LogLevel.info, serviceName, message, sensitiveMessage);

  @override
  void verbose(
    String serviceName,
    String message, {
    String? sensitiveMessage,
  }) => _record(LogLevel.verbose, serviceName, message, sensitiveMessage);

  @override
  void debug(String serviceName, String message, {String? sensitiveMessage}) =>
      _record(LogLevel.debug, serviceName, message, sensitiveMessage);

  List<LogData> get logs => List.unmodifiable(_logs);
  String dump() => formatLogs(logs, context: reportContext);

  void clearLogsAtOrBelow(LogLevel level) {
    for (final buffer in _captureBuffers) {
      buffer.clearAtOrBelow(level);
    }
    _logs.removeWhere((log) => log.level.priority <= level.priority);
    notifyListeners();
  }

  @override
  void dispose() {
    _captureTimer?.cancel();
    super.dispose();
  }

  static String _safeText(String text) => _boundedText(redactLogMessage(text));

  static String _boundedText(String text) {
    if (text.length <= maxMessageLength) return text;
    var end = 0;
    for (final character in text.characters) {
      if (end + character.length >= maxMessageLength) break;
      end += character.length;
    }
    return '${text.substring(0, end)}…';
  }
}
