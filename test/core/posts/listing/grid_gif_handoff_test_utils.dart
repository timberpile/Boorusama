import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import '../details/progressive_image_test_utils.dart';

class HeldGridReadCache extends DrainingImageCacheManager {
  HeldGridReadCache(String Function() root, this.url)
    : super(cacheRootPathProvider: root);

  final String url;
  final releaseRead = Completer<void>();

  @override
  Future<Uint8List?> getCachedFileBytes(String key, {Duration? maxAge}) async {
    if (key == generateCacheKey(url)) await releaseRead.future;
    return super.getCachedFileBytes(key, maxAge: maxAge);
  }
}

class GridCodecGate {
  GridCodecGate(this.byteCount, {required this.fail});

  final int byteCount;
  final bool fail;
  final release = Completer<void>();
  var started = false;
  var finished = false;
}

class GridDecodeBinding extends AutomatedTestWidgetsFlutterBinding {
  GridCodecGate? codecGate;

  @override
  Future<ui.Codec> instantiateImageCodecWithSize(
    ui.ImmutableBuffer buffer, {
    ui.TargetImageSizeCallback? getTargetSize,
  }) async {
    final gate = codecGate;
    if (gate != null && gate.byteCount == buffer.length) {
      gate.started = true;
      await gate.release.future;
      gate.finished = true;
      if (gate.fail) {
        buffer.dispose();
        throw StateError('Synthetic first GIF decode failure');
      }
    }
    return super.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: getTargetSize,
    );
  }
}
