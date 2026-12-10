import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/domain/mesh.dart';
import 'package:miohere_app/protocol/node_identity.dart';

void main() {
  test(
    'connected radio and channel share the same public-key-derived display code',
    () {
      final key = List<int>.generate(32, (i) => i);
      expect(nodeCodeFromPublicKey(key), '630D…3366');
      expect(shortNodeId('630dcd2966c43366'), '630D');
      expect(connectedRadioName('MioHere Card', key), 'MioHere Card 630D…3366');
      expect(
        connectedRadioName('MioHere Card ABCD', key),
        'MioHere Card 630D…3366',
      );
    },
  );
  test(
    'no node identity is invented before the secured connection provides a key',
    () {
      expect(connectedRadioName('MioHere Card', null), 'MioHere Card');
      expect(() => nodeCodeFromPublicKey([1, 2]), throwsFormatException);
    },
  );
}
