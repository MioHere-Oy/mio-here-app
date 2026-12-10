import '../domain/mesh.dart';
import 'wire.dart';

String nodeCodeFromPublicKey(List<int> key) {
  if (key.length != 32) throw const FormatException('Invalid node public key');
  return abbreviatedNodeId(hex(digestPrefix(key, 8)));
}

String connectedRadioName(String name, List<int>? key) {
  final base =
      RegExp(
        r'^(MioHere (?:Card|T9)) [0-9A-Fa-f]{4}(?:…[0-9A-Fa-f]{4})?$',
      ).firstMatch(name)?.group(1) ??
      name;
  return key == null ? name : '$base ${nodeCodeFromPublicKey(key)}';
}
