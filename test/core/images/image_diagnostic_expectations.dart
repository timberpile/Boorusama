import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Only report the channel and field, never an actual diagnostic or value.
void expectImageDiagnosticsRedacted(Widget widget, {bool keyed = true}) {
  final descriptions = {
    if (keyed) 'key': widget.key!.toString(),
    'short': widget.toStringShort(),
    'widget': widget.toString(),
    'diagnostics': widget.toDiagnosticsNode().toStringDeep(),
  };
  const markers = {
    'URL': 'https://',
    'host': 'image-fixture',
    'query': 'query-fixture',
    'header': 'header-fixture',
    'profile': 'profile-fixture',
  };
  final exposed = [
    for (final entry in descriptions.entries)
      for (final marker in markers.entries)
        if (entry.value.contains(marker.value)) '${entry.key} / ${marker.key}',
  ];
  expect(exposed, isEmpty, reason: widget.runtimeType.toString());
}
