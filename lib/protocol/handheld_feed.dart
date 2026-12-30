import 'dart:convert';
import 'dart:typed_data';

import 'institutions.dart';
import 'wire.dart';

/// An owner-authorized copy of one already reviewed publisher grant.
/// The label and identity window are supplied by the phone. Only the grant
/// itself is authenticated by the institution on the handheld.
Future<Uint8List> handheldFeedCommand(
  Institution institution,
  PublisherGrant grant,
  int now,
) async {
  final root = fromHex(institution.root, 32);
  if (!institution.publishers.contains(grant) ||
      !institution.identity.validAt(now) ||
      now < grant.start ||
      now > grant.end ||
      !await grant.verifyGrant(root)) {
    throw const FormatException('Invalid or expired publisher authorization');
  }
  final label = <int>[];
  for (final scalar in institution.name.runes) {
    if (scalar < 32 || scalar == 127) continue;
    final bytes = utf8.encode(String.fromCharCode(scalar));
    if (label.length + bytes.length > 32) break;
    label.addAll(bytes);
  }
  if (label.isEmpty) throw const FormatException('Empty institution label');
  return Uint8List.fromList([
    0xf0,
    0x4d,
    0x48,
    1,
    12,
    ...root,
    ...grant.publicKey,
    ...uint32(grant.start),
    ...uint32(grant.end),
    ...grant.signature,
    ...uint32(institution.identity.start),
    ...uint32(institution.identity.end),
    label.length,
    ...label,
  ]);
}

bool handheldFeedSaved(List<int> reply) =>
    reply.length == 6 &&
    reply[0] == 0xf0 &&
    reply[1] == 0x4d &&
    reply[2] == 0x48 &&
    reply[3] == 1 &&
    reply[4] == 12 &&
    reply[5] == 0;
