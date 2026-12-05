import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

String formatReadableDuration(BuildContext context, Duration duration) {
  final unit = context.t.time.counters;
  final hours = duration.inHours;
  final minutes = duration.inMinutes % 60;
  final seconds = duration.inSeconds % 60;
  return [
    if (hours > 0) unit.hour(n: hours),
    if (minutes > 0) unit.minute(n: minutes),
    if (seconds > 0 || (hours == 0 && minutes == 0)) unit.second(n: seconds),
  ].join(' ');
}

extension DurationX on Duration {
  double get inPreciseSeconds => inMilliseconds.toDouble() / 1000;
  Future<void> get future => Future.delayed(this);
}
