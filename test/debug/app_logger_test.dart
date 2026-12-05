import 'package:boorusama/core/debug/data.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'verbose capture expires, can stop early, and retains captured logs',
    () {
      fakeAsync((async) {
        final clock = async.getClock(DateTime.utc(2026, 12, 2));
        final logger = AppLogger(now: clock.now);
        logger.debug('Boot', 'before capture');
        logger.startVerboseCapture();
        expect(logger.verboseCaptureActive, isTrue);
        logger.debug('Boot', 'debug');
        logger.verbose('Boot', 'verbose');
        async.elapse(const Duration(minutes: 14));
        logger.startVerboseCapture();
        async.elapse(const Duration(minutes: 1));
        expect(logger.verboseCaptureActive, isFalse);
        expect(logger.currentLevel, LogLevel.info);
        logger.verbose('Boot', 'expired');
        logger.startVerboseCapture();
        logger.debug('Boot', 'second capture');
        logger.stopVerboseCapture();
        logger.debug('Boot', 'stopped');
        expect(logger.logs.map((log) => log.message), [
          'debug',
          'verbose',
          'second capture',
        ]);
        logger.dispose();
      });
    },
  );

  test('admission checks the deadline before the expiry timer runs', () {
    fakeAsync((async) {
      var now = DateTime.utc(2026, 12, 2);
      final logger = AppLogger(now: () => now)..startVerboseCapture();
      now = now.add(AppLogger.captureDuration);
      logger.debug('Boot', 'late');
      expect(logger.logs, isEmpty);
      logger.dispose();
    });
  });

  test('retention evicts oldest records and bounds both message variants', () {
    final logger = AppLogger()..setIncludeSensitiveDetails(true);
    for (var index = 0; index <= AppLogger.retainedEntries; index++) {
      logger.info('Test', '$index');
    }
    expect(logger.logs, hasLength(AppLogger.retainedEntries));
    expect(logger.logs.first.message, '1');

    final prefix = 'x' * (AppLogger.maxMessageLength - 2);
    final message = '$prefix𐐷tail';
    final entry = logger.captureEntry(
      'Test',
      message,
      sensitiveMessage: message,
    )!;
    expect(entry.safeMessage, '$prefix…');
    expect(entry.sensitiveMessage, '$prefix…');
    logger.publishEntries([entry]);
    expect(logger.logs.first.message, '2');
    expect(logger.logs.last.dateTime, entry.dateTime);
  });
}
