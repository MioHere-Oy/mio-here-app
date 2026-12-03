import 'dart:typed_data';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/protocol/node_route.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/domain/mesh.dart';
import 'package:miohere_app/protocol/wire.dart';
import 'support/direct_fakes.dart';

class RouteTestRadio extends DirectTestRadio implements NodeRouteRadio {
  Completer<int?>? pending;
  @override
  Future<int?> readOutboundRelays(String publicKey) =>
      pending?.future ?? Future.value(3);
}

void main() {
  test(
    'route observations belong to the local radio and discard a late switch result',
    () async {
      final radio = RouteTestRadio(), store = DirectTestStore();
      final app = MioHere(radio, store);
      await app.setupRadio();
      await app.rememberNode(radio.peer, 'hiking', key: hex(radio.peerKey));
      await app.refreshNodeRoute(radio.peer);
      final profile = app.nodeProfiles[radio.peer]!, owner = app.privateOwner;
      expect(profile.outboundRelays, 3);
      expect(profile.routeOwner, owner);
      radio.pending = Completer<int?>();
      final request = app.refreshNodeRoute(radio.peer);
      radio.key = Uint8List.fromList(List.filled(32, 3));
      radio.pending!.complete(1);
      await request;
      expect(profile.routeOwner, owner);
      expect(profile.routeOwner, isNot(app.privateOwner));
      expect(profile.outboundRelays, 3);
      app.dispose();
      await radio.close();
    },
  );
  final key = '11' * 32;
  Uint8List contact(int path) => Uint8List(100)
    ..[0] = 3
    ..setRange(1, 33, List.filled(32, 0x11))
    ..[35] = path;
  test('learned path separates hash width from relay count and unknown', () {
    expect(decodeOutboundRelays(contact(0), key), 0);
    expect(decodeOutboundRelays(contact(3), key), 3);
    expect(decodeOutboundRelays(contact(0x43), key), 3);
    expect(decodeOutboundRelays(contact(0x83), key), 3);
    expect(decodeOutboundRelays(contact(255), key), isNull);
  });
  test(
    'invalid paths or a different node cannot produce a displayed count',
    () {
      for (final path in [0xc0, 0x7f, 0xbf]) {
        expect(
          () => decodeOutboundRelays(contact(path), key),
          throwsFormatException,
        );
      }
      expect(
        () => decodeOutboundRelays(contact(0), '22' * 32),
        throwsFormatException,
      );
      expect(
        () => decodeOutboundRelays(Uint8List(36), key),
        throwsFormatException,
      );
    },
  );
}
