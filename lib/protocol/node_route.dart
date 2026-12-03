import 'dart:typed_data';
import 'wire.dart';

int? decodeOutboundRelays(Uint8List contact, String publicKey) {
  if (contact.length < 100 ||
      contact[0] != 3 ||
      hex(contact.sublist(1, 33)) != publicKey) {
    throw const FormatException('Invalid node route response');
  }
  final encoded = contact[35];
  if (encoded == 255) return null;
  final count = encoded & 63, size = (encoded >> 6) + 1;
  if (size == 4 || count * size > 64) {
    throw const FormatException('Invalid node route length');
  }
  return count;
}
