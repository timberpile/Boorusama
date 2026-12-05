import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The engine-owned queue receives intents independently of Flutter mounting.
class NavigationNotificationChannel {
  NavigationNotificationChannel({this.failFirstRead = false}) {
    _messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'takePending');
      if (failFirstRead && _reads++ == 0) {
        throw PlatformException(code: 'temporarily_unavailable');
      }
      final pending = _pending.toList();
      _pending.clear();
      return pending;
    });
    addTearDown(() => _messenger.setMockMethodCallHandler(_channel, null));
  }

  static const _channel = MethodChannel(
    'boorusama/navigation_notification_taps',
  );
  final _messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final bool failFirstRead;
  var _reads = 0;
  final _pending = <Map<String, Object>>[];

  void enqueue(String payload, {int id = 1}) =>
      _pending.add({'id': id, 'payload': payload});

  Future<void> signal() => _messenger.handlePlatformMessage(
    _channel.name,
    const StandardMethodCodec().encodeMethodCall(const MethodCall('available')),
    (_) {},
  );

  Future<void> tap(String payload, {int id = 1}) async {
    enqueue(payload, id: id);
    await signal();
  }
}
