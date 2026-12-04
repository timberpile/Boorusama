// Project imports:
import '../../../../foundation/loggers/logger.dart';

class LogData {
  const LogData({
    required this.dateTime,
    required this.serviceName,
    required this.safeMessage,
    required this.level,
    this.eventId,
    this.sensitiveMessage,
  });

  final DateTime dateTime;
  final String serviceName;
  final String safeMessage;
  final String? sensitiveMessage;
  final String? eventId;
  final LogLevel level;

  String get message => sensitiveMessage ?? safeMessage;

  LogData withoutSensitiveDetails() => sensitiveMessage == null
      ? this
      : LogData(
          dateTime: dateTime,
          serviceName: serviceName,
          safeMessage: safeMessage,
          level: level,
          eventId: eventId,
        );
}
