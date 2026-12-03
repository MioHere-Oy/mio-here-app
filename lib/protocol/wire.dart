import '../domain/tag_heatmap.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/mesh.dart';
import '../domain/node_avatar.dart';

Uint8List digestPrefix(List<int> data, int length) =>
    Uint8List.fromList(sha256.convert(data).bytes.take(length).toList());
String hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
Uint8List fromHex(String value, [int? length]) {
  if (value.length.isOdd ||
      (length != null && value.length != length * 2) ||
      !RegExp(r'^[0-9a-fA-F]*$').hasMatch(value)) {
    throw const FormatException('Invalid hexadecimal value');
  }
  return Uint8List.fromList([
    for (var i = 0; i < value.length; i += 2)
      int.parse(value.substring(i, i + 2), radix: 16),
  ]);
}

List<int> uint32(int value) {
  if (value < 0 || value > 0xffffffff) {
    throw const FormatException('Sequence or timestamp exceeds its range');
  }
  return (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List();
}

int read32(Uint8List data, int offset) =>
    ByteData.sublistView(data).getUint32(offset, Endian.little);

bool hasHeader(Uint8List data, int type) =>
    data.length >= 4 &&
    data[0] == 0x49 &&
    data[1] == 0x48 &&
    data[2] == 1 &&
    data[3] == type;

sealed class TagPacket {
  const TagPacket(this.sender, this.sequence);
  final String sender;
  final int sequence;

  List<int> header(int type) => [
    0x49,
    0x48,
    1,
    type,
    ...fromHex(sender, 8),
    ...uint32(sequence),
  ];
  Uint8List encode();

  static TagPacket? decode(Uint8List data) {
    if (data.length < 17) return null;
    final sender = hex(data.sublist(4, 12));
    final seq = read32(data, 12);
    try {
      if (hasHeader(data, 6) && data.length >= 51) {
        final key = data.sublist(16, 48);
        if (hex(digestPrefix(key, 8)) != sender ||
            !validNodeAvatar(data[48] | (data[49] << 8)) ||
            data[50] > 4) {
          return null;
        }
        var offset = 51;
        final tags = <String>[];
        for (var i = 0; i < data[50]; i++) {
          if (offset >= data.length) return null;
          final length = data[offset++];
          if (length < 1 || offset + length > data.length) return null;
          final tag = ascii.decode(data.sublist(offset, offset + length));
          offset += length;
          if (!isTag(tag) ||
              (tags.isNotEmpty && tags.last.compareTo(tag) >= 0)) {
            return null;
          }
          tags.add(tag);
        }
        return offset == data.length
            ? NodeIdentity(
                sender,
                seq,
                key,
                tags,
                avatarId: data[48] | (data[49] << 8),
              )
            : null;
      }
      if (hasHeader(data, 5)) {
        if (data[16] == 0 && data.length == 17) {
          return HeatContribution(sender, seq, null, const []);
        }
        if (data[16] != 1 || data.length < 23) return null;
        final fields = ByteData.sublistView(data);
        final cell = HeatCell(
          data[17],
          fields.getUint16(18, Endian.little),
          fields.getUint16(20, Endian.little),
        );
        final count = data[22];
        if (!cell.valid || count < 1 || count > 4) return null;
        var offset = 23;
        final tags = <String>[];
        for (var i = 0; i < count; i++) {
          if (offset >= data.length) return null;
          final length = data[offset++];
          if (length < 1 || offset + length > data.length) return null;
          final tag = ascii.decode(data.sublist(offset, offset + length));
          offset += length;
          if (!isTag(tag) ||
              (tags.isNotEmpty && tags.last.compareTo(tag) >= 0)) {
            return null;
          }
          tags.add(tag);
        }
        return offset == data.length
            ? HeatContribution(sender, seq, cell, tags)
            : null;
      }
      if (hasHeader(data, 1) || hasHeader(data, 4)) {
        var name = '';
        var offset = 17;
        var count = data[16];
        if (hasHeader(data, 4)) {
          final length = data[16];
          if (length < 1 || length > 24 || 17 + length >= data.length) {
            return null;
          }
          name = utf8.decode(data.sublist(17, 17 + length));
          count = data[17 + length];
          offset = 18 + length;
        }
        if (count > 4) return null;
        final tags = <String>[];
        for (var index = 0; index < count; index++) {
          if (offset >= data.length) return null;
          final size = data[offset++];
          if (size == 0 || offset + size > data.length) return null;
          final tag = ascii.decode(data.sublist(offset, offset + size));
          if (!isTag(tag) ||
              (tags.isNotEmpty && tags.last.compareTo(tag) >= 0)) {
            return null;
          }
          tags.add(tag);
          offset += size;
        }
        return offset == data.length
            ? Interest(sender, seq, tags, name: name)
            : null;
      }
      if (hasHeader(data, 2) && data.length >= 18) {
        final nameLength = data[16];
        final textLength = data[17];
        if (nameLength < 1 ||
            nameLength > 24 ||
            textLength < 1 ||
            textLength > 120 ||
            data.length != 18 + nameLength + textLength) {
          return null;
        }
        final end = 18 + nameLength;
        return TagChat(
          sender,
          seq,
          utf8.decode(data.sublist(18, end)),
          utf8.decode(data.sublist(end)),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

final class Interest extends TagPacket {
  const Interest(super.sender, super.sequence, this.tags, {this.name = ''});
  final List<String> tags;
  final String name;

  @override
  Uint8List encode() {
    final sorted = tags.toSet().toList()..sort();
    final displayName = utf8.encode(name);
    if (displayName.length > 24) {
      throw const FormatException('Display name exceeds 24 UTF-8 bytes');
    }
    if (sorted.length > 4 || !sorted.every(isTag)) {
      throw const FormatException('Use up to four valid tags');
    }
    return Uint8List.fromList([
      ...header(name.isEmpty ? 1 : 4),
      if (name.isNotEmpty) ...[displayName.length, ...displayName],
      sorted.length,
      for (final tag in sorted) ...[tag.length, ...ascii.encode(tag)],
    ]);
  }
}

final class NodeIdentity extends TagPacket {
  const NodeIdentity(
    super.sender,
    super.sequence,
    this.publicKey,
    this.tags, {
    this.avatarId = 0,
  });
  final Uint8List publicKey;
  final List<String> tags;
  final int avatarId;
  @override
  Uint8List encode() {
    final sorted = tags.toSet().toList()..sort();
    if (!validNodeAvatar(avatarId) ||
        publicKey.length != 32 ||
        hex(digestPrefix(publicKey, 8)) != sender ||
        sorted.length > 4 ||
        !sorted.every(isTag)) {
      throw const FormatException('Invalid private messaging node identity');
    }
    return Uint8List.fromList([
      ...header(6),
      ...publicKey,
      avatarId & 255,
      avatarId >> 8,
      sorted.length,
      for (final tag in sorted) ...[tag.length, ...ascii.encode(tag)],
    ]);
  }
}

final class TagChat extends TagPacket {
  const TagChat(super.sender, super.sequence, this.name, this.text);
  final String name;
  final String text;

  @override
  Uint8List encode() {
    final displayName = utf8.encode(name);
    final body = utf8.encode(text);
    if (displayName.isEmpty ||
        displayName.length > 24 ||
        body.isEmpty ||
        body.length > 120) {
      throw const FormatException(
        'Name and message must fit 24 and 120 UTF-8 bytes',
      );
    }
    return Uint8List.fromList([
      ...header(2),
      displayName.length,
      body.length,
      ...displayName,
      ...body,
    ]);
  }
}

final class HeatContribution extends TagPacket {
  const HeatContribution(super.sender, super.sequence, this.cell, this.tags);
  final HeatCell? cell;
  final List<String> tags;
  @override
  Uint8List encode() {
    final area = cell;
    if (area == null) return Uint8List.fromList([...header(5), 0]);
    final sorted = tags.toSet().toList()..sort();
    if (!area.valid ||
        sorted.isEmpty ||
        sorted.length > 4 ||
        !sorted.every(isTag)) {
      throw const FormatException('Invalid heatmap contribution');
    }
    final fields = ByteData(4)
      ..setUint16(0, area.row, Endian.little)
      ..setUint16(2, area.column, Endian.little);
    return Uint8List.fromList([
      ...header(5),
      1,
      area.scale,
      ...fields.buffer.asUint8List(),
      sorted.length,
      for (final tag in sorted) ...[tag.length, ...ascii.encode(tag)],
    ]);
  }
}
