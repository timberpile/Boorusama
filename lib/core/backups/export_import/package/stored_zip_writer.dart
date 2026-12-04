import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Writes STORE entries to a forward-only destination. The central directory
/// records sizes and CRCs calculated while copying each entry.
final class StoredZipWriter {
  StoredZipWriter(this._write);

  static const _utf8AndDescriptor = 0x0808;
  static const _uint32Max = 0xffffffff;
  static const _uint16Max = 0xffff;

  final Future<void> Function(Uint8List) _write;
  final _entries = <_StoredEntry>[];
  var _offset = 0;

  /// Estimates an archive with classic-sized STORE entries. After the
  /// local entries cross the ZIP64 offset boundary, this reserves at most
  /// 12 extra bytes per entry for their central-directory offsets.
  static int estimateBytes({
    required int payloadBytes,
    required int entryCount,
    required int nameBytes,
  }) {
    final directoryBytes = 46 * entryCount + nameBytes;
    final localBytes = payloadBytes + (30 + 16) * entryCount + nameBytes;
    final wideOffset = localBytes >= _uint32Max;
    final zip64 =
        wideOffset || entryCount >= _uint16Max || directoryBytes >= _uint32Max;
    return localBytes +
        directoryBytes +
        (wideOffset ? 12 * entryCount : 0) +
        (zip64 ? 76 : 0) +
        22;
  }

  Future<void> add(
    String path,
    int size,
    Stream<List<int>> data, {
    void Function(int bytes)? onBytes,
  }) async {
    final name = utf8.encode(path);
    final entry = _StoredEntry(name, size, _offset);
    final large = size >= _uint32Max;
    final header = _ZipFields()
      ..u32(0x04034b50)
      ..u16(large ? 45 : 20)
      ..u16(_utf8AndDescriptor)
      ..u16(0)
      ..u16(0)
      ..u16(0x21)
      ..u32(0)
      ..u32(large ? _uint32Max : 0)
      ..u32(large ? _uint32Max : 0)
      ..u16(name.length)
      ..u16(large ? 20 : 0)
      ..bytes(name);
    if (large) {
      header
        ..u16(1)
        ..u16(16)
        ..u64(size)
        ..u64(size);
    }
    await _emit(header.take());
    var written = 0;
    await for (final chunk in data) {
      written += chunk.length;
      if (written > size) throw const FormatException('ZIP entry grew');
      entry.crc = getCrc32(chunk, entry.crc);
      await _emit(chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
      onBytes?.call(chunk.length);
    }
    if (written != size) throw const FormatException('ZIP entry shrank');
    final descriptor = _ZipFields()
      ..u32(0x08074b50)
      ..u32(entry.crc);
    if (large) {
      descriptor
        ..u64(size)
        ..u64(size);
    } else {
      descriptor
        ..u32(size)
        ..u32(size);
    }
    await _emit(descriptor.take());
    _entries.add(entry);
  }

  Future<void> finish() async {
    final start = _offset;
    final block = BytesBuilder(copy: false);
    for (final entry in _entries) {
      block.add(_centralHeader(entry));
      if (block.length >= 64 * 1024) await _emit(block.takeBytes());
    }
    if (block.isNotEmpty) await _emit(block.takeBytes());

    final size = _offset - start;
    final count = _entries.length;
    final count64 = count >= _uint16Max;
    final size64 = size >= _uint32Max;
    final offset64 = start >= _uint32Max;
    final end = _ZipFields();
    if (count64 || size64 || offset64) {
      end
        ..u32(0x06064b50)
        ..u64(44)
        ..u16(45)
        ..u16(45)
        ..u32(0)
        ..u32(0)
        ..u64(count)
        ..u64(count)
        ..u64(size)
        ..u64(start)
        ..u32(0x07064b50)
        ..u32(0)
        ..u64(_offset)
        ..u32(1);
    }
    end
      ..u32(0x06054b50)
      ..u16(0)
      ..u16(0)
      ..u16(count64 ? _uint16Max : count)
      ..u16(count64 ? _uint16Max : count)
      ..u32(size64 ? _uint32Max : size)
      ..u32(offset64 ? _uint32Max : start)
      ..u16(0);
    await _emit(end.take());
  }

  Uint8List _centralHeader(_StoredEntry entry) {
    final large = entry.size >= _uint32Max;
    final distant = entry.offset >= _uint32Max;
    final extraSize = (large ? 16 : 0) + (distant ? 8 : 0);
    final header = _ZipFields()
      ..u32(0x02014b50)
      ..u16(45)
      ..u16(extraSize == 0 ? 20 : 45)
      ..u16(_utf8AndDescriptor)
      ..u16(0)
      ..u16(0)
      ..u16(0x21)
      ..u32(entry.crc)
      ..u32(large ? _uint32Max : entry.size)
      ..u32(large ? _uint32Max : entry.size)
      ..u16(entry.name.length)
      ..u16(extraSize == 0 ? 0 : extraSize + 4)
      ..u16(0)
      ..u16(0)
      ..u16(0)
      ..u32(0)
      ..u32(distant ? _uint32Max : entry.offset)
      ..bytes(entry.name);
    if (extraSize != 0) {
      header
        ..u16(1)
        ..u16(extraSize);
      if (large) {
        header
          ..u64(entry.size)
          ..u64(entry.size);
      }
      if (distant) header.u64(entry.offset);
    }
    return header.take();
  }

  Future<void> _emit(Uint8List bytes) async {
    await _write(bytes);
    _offset += bytes.length;
  }
}

final class _StoredEntry {
  _StoredEntry(this.name, this.size, this.offset);

  final List<int> name;
  final int size;
  final int offset;
  var crc = 0;
}

final class _ZipFields {
  final _bytes = BytesBuilder(copy: false);

  void u16(int value) => bytes(
    (ByteData(2)..setUint16(0, value, Endian.little)).buffer.asUint8List(),
  );

  void u32(int value) => bytes(
    (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List(),
  );

  void u64(int value) => bytes(
    (ByteData(8)..setUint64(0, value, Endian.little)).buffer.asUint8List(),
  );

  void bytes(List<int> value) => _bytes.add(value);

  Uint8List take() => _bytes.takeBytes();
}
