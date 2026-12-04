import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';

import 'export_package_exception.dart';

/// Bounded ZIP/ZIP64 directory reader for manual packages. Local headers and
/// descriptors are checked before any entry is exposed to a decoder.
final class PackageZipIndex {
  PackageZipIndex._(this.entries);

  factory PackageZipIndex.read(
    RandomAccessFile input, {
    required int maxEntries,
    required int maxDirectoryBytes,
  }) {
    final length = input.lengthSync();
    final tailStart = length > 65557 ? length - 65557 : 0;
    final tail = _read(input, tailStart, length - tailStart);
    var endIndex = tail.lengthInBytes - 22;
    while (endIndex >= 0) {
      if (_u32(tail, endIndex) == 0x06054b50 &&
          endIndex + 22 + _u16(tail, endIndex + 20) == tail.lengthInBytes) {
        break;
      }
      endIndex--;
    }
    if (endIndex < 0 ||
        _u16(tail, endIndex + 4) != 0 ||
        _u16(tail, endIndex + 6) != 0) {
      throw _invalid;
    }
    var endOffset = tailStart + endIndex;
    var count = _u16(tail, endIndex + 10);
    final diskCount = _u16(tail, endIndex + 8);
    var size = _u32(tail, endIndex + 12);
    var start = _u32(tail, endIndex + 16);
    if (count == _uint16Max || size == _uint32Max || start == _uint32Max) {
      final locator = _read(input, endOffset - 20, 20);
      if (_u32(locator, 0) != 0x07064b50 ||
          _u32(locator, 4) != 0 ||
          _u32(locator, 16) != 1) {
        throw _invalid;
      }
      final offset = _u64(locator, 8);
      final end64 = _read(input, offset, 56);
      final recordSize = _u64(end64, 4);
      if (_u32(end64, 0) != 0x06064b50 ||
          recordSize < 44 ||
          recordSize != endOffset - 32 - offset ||
          _u32(end64, 16) != 0 ||
          _u32(end64, 20) != 0 ||
          _u64(end64, 24) != _u64(end64, 32)) {
        throw _invalid;
      }
      count = _u64(end64, 32);
      size = _u64(end64, 40);
      start = _u64(end64, 48);
      endOffset = offset;
    } else if (count != diskCount) {
      throw _invalid;
    }
    if (count < 1 || count > maxEntries || size > maxDirectoryBytes) {
      throw const ExportPackageLimitException('ZIP directory is too large');
    }
    if (start > endOffset || size != endOffset - start || count > size ~/ 46) {
      throw _invalid;
    }
    final directory = _read(input, start, size);
    final entries = <String, PackageZipEntry>{};
    var cursor = 0;
    for (var index = 0; index < count; index++) {
      if (cursor + 46 > size || _u32(directory, cursor) != 0x02014b50) {
        throw _invalid;
      }
      final flags = _u16(directory, cursor + 8);
      final method = _u16(directory, cursor + 10);
      final crc = _u32(directory, cursor + 16);
      var compressed = _u32(directory, cursor + 20);
      var expanded = _u32(directory, cursor + 24);
      final nameLength = _u16(directory, cursor + 28);
      final extraLength = _u16(directory, cursor + 30);
      final commentLength = _u16(directory, cursor + 32);
      final disk = _u16(directory, cursor + 34);
      final attributes = _u32(directory, cursor + 38);
      var offset = _u32(directory, cursor + 42);
      final nameStart = cursor + 46;
      final extraStart = nameStart + nameLength;
      cursor = extraStart + extraLength + commentLength;
      final mode = (attributes >> 16) & 0xf000;
      if (nameLength == 0 ||
          nameLength > 4096 ||
          cursor > size ||
          disk != 0 ||
          flags & ~0x080e != 0 ||
          (method != 0 && method != 8) ||
          mode != 0 && mode != 0x8000 ||
          attributes & 0x10 != 0) {
        throw _invalid;
      }
      final path = utf8.decode(_bytes(directory, nameStart, nameLength));
      if (entries.containsKey(path)) throw _invalid;
      if (compressed == _uint32Max ||
          expanded == _uint32Max ||
          offset == _uint32Max) {
        final extra = _zip64Extra(directory, extraStart, extraLength);
        var position = 0;
        if (expanded == _uint32Max) {
          expanded = _u64(extra, position);
          position += 8;
        }
        if (compressed == _uint32Max) {
          compressed = _u64(extra, position);
          position += 8;
        }
        if (offset == _uint32Max) offset = _u64(extra, position);
      }
      final entry = PackageZipEntry._local(
        input,
        path,
        offset,
        start,
        flags,
        method,
        crc,
        compressed,
        expanded,
      );
      entries[path] = entry;
    }
    if (cursor != size) throw _invalid;
    var previousEnd = 0;
    final ranges = entries.values.toList()
      ..sort((a, b) => a.headerOffset.compareTo(b.headerOffset));
    for (final entry in ranges) {
      if (entry.headerOffset < previousEnd) throw _invalid;
      previousEnd = entry.endOffset;
    }
    return PackageZipIndex._(entries);
  }

  static const _uint32Max = 0xffffffff;
  static const _uint16Max = 0xffff;

  final Map<String, PackageZipEntry> entries;

  static ByteData _zip64Extra(ByteData data, int start, int length) {
    final end = start + length;
    var position = start;
    while (position + 4 <= end) {
      final id = _u16(data, position);
      final size = _u16(data, position + 2);
      position += 4;
      if (position + size > end) throw _invalid;
      if (id == 1) return ByteData.sublistView(_bytes(data, position, size));
      position += size;
    }
    throw _invalid;
  }
}

final class PackageZipEntry {
  const PackageZipEntry._({
    required this.path,
    required this.headerOffset,
    required this.dataOffset,
    required this.endOffset,
    required this.method,
    required this.crc,
    required this.compressed,
    required this.size,
  });

  factory PackageZipEntry._local(
    RandomAccessFile input,
    String path,
    int offset,
    int directory,
    int flags,
    int method,
    int crc,
    int compressed,
    int expanded,
  ) {
    if (offset > directory - 30 || (method == 0 && compressed != expanded)) {
      throw _invalid;
    }
    final header = _read(input, offset, 30);
    if (_u32(header, 0) != 0x04034b50 ||
        _u16(header, 6) != flags ||
        _u16(header, 8) != method) {
      throw _invalid;
    }
    final crcLocal = _u32(header, 14);
    final compressedLocal = _u32(header, 18);
    final expandedLocal = _u32(header, 22);
    final name = _u16(header, 26);
    final extra = _u16(header, 28);
    final data = offset + 30 + name + extra;
    if (name > 4096 ||
        data > directory ||
        compressed > directory - data ||
        utf8.decode(_bytes(_read(input, offset + 30, name), 0, name)) != path) {
      throw _invalid;
    }
    var end = data + compressed;
    final large =
        compressedLocal == PackageZipIndex._uint32Max ||
        expandedLocal == PackageZipIndex._uint32Max;
    if (flags & 8 != 0) {
      if ((crcLocal != 0 && crcLocal != crc) ||
          (compressedLocal != 0 && compressedLocal != compressed && !large) ||
          (expandedLocal != 0 && expandedLocal != expanded && !large)) {
        throw _invalid;
      }
      final descriptor = _read(input, end, 4);
      if (_u32(descriptor, 0) == 0x08074b50) end += 4;
      final descriptorSize = large ? 20 : 12;
      if (end + descriptorSize > directory) throw _invalid;
      final values = _read(input, end, descriptorSize);
      if (_u32(values, 0) != crc ||
          (large ? _u64(values, 4) : _u32(values, 4)) != compressed ||
          (large ? _u64(values, 12) : _u32(values, 8)) != expanded) {
        throw _invalid;
      }
      end += descriptorSize;
    } else {
      if (crcLocal != crc) throw _invalid;
      if (large) {
        final fields = PackageZipIndex._zip64Extra(
          _read(input, offset + 30 + name, extra),
          0,
          extra,
        );
        if (_u64(fields, 0) != expanded || _u64(fields, 8) != compressed) {
          throw _invalid;
        }
      } else if (compressedLocal != compressed || expandedLocal != expanded) {
        throw _invalid;
      }
    }
    return PackageZipEntry._(
      path: path,
      headerOffset: offset,
      dataOffset: data,
      endOffset: end,
      method: method,
      crc: crc,
      compressed: compressed,
      size: expanded,
    );
  }

  final String path;
  final int headerOffset;
  final int dataOffset;
  final int endOffset;
  final int method;
  final int crc;
  final int compressed;
  final int size;

  Future<void> extract(
    File archive,
    void Function(List<int>) write, {
    void Function()? checkCancelled,
  }) async {
    final output = _CheckedZipOutput(this, write);
    final decoder = method == 0
        ? output
        : ZLibCodec(raw: true).decoder.startChunkedConversion(output);
    await for (final chunk in archive.openRead(
      dataOffset,
      dataOffset + compressed,
    )) {
      checkCancelled?.call();
      decoder.add(chunk);
    }
    decoder.close();
    if (output.written != size || output.crc != crc) {
      throw const ExportPackageException('Invalid ZIP entry content');
    }
  }
}

const _invalid = ExportPackageException('Invalid ZIP directory or entry');

final class _CheckedZipOutput extends ByteConversionSink {
  _CheckedZipOutput(this.entry, this.write);

  final PackageZipEntry entry;
  final void Function(List<int>) write;
  var written = 0;
  var crc = 0;

  @override
  void add(List<int> chunk) {
    written += chunk.length;
    if (written > entry.size) throw _invalid;
    crc = getCrc32(chunk, crc);
    write(chunk);
  }

  @override
  void close() {}
}

ByteData _read(RandomAccessFile file, int offset, int length) {
  if (offset < 0 || length < 0) throw _invalid;
  file.setPositionSync(offset);
  final bytes = file.readSync(length);
  if (bytes.length != length) throw _invalid;
  return ByteData.sublistView(bytes);
}

Uint8List _bytes(ByteData data, int position, int length) =>
    data.buffer.asUint8List(data.offsetInBytes + position, length);

int _u16(ByteData data, int position) =>
    data.getUint16(position, Endian.little);
int _u32(ByteData data, int position) =>
    data.getUint32(position, Endian.little);
int _u64(ByteData data, int position) {
  final value = data.getUint64(position, Endian.little);
  if (value < 0) throw _invalid;
  return value;
}
