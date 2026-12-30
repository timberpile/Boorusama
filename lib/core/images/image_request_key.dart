import 'package:flutter/foundation.dart';

/// Compare the complete request, but never print its URLs or private metadata
/// when Flutter includes this key in widget diagnostics.
final class ImageRequestKey<T extends Object> extends ValueKey<T> {
  const ImageRequestKey(super.value);

  @override
  String toString() => '[image request]';
}
