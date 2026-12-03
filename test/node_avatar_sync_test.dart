import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/domain/mesh.dart';
import 'package:miohere_app/protocol/wire.dart';
import 'support/direct_fakes.dart';

class LinkedRadio extends DirectTestRadio {
  LinkedRadio? other;
  @override
  Future<void> sendGroup(int slot, Uint8List payload) async {
    await super.sendGroup(slot, payload);
    final packet = TagPacket.decode(payload);
    final destination = packet is NodeIdentity
        ? discoveryChannel
        : tagChannel('hiking');
    final target = other?.slots[destination];
    if (target != null) {
      other!.groupsController.add(GroupData(slot: target, payload: payload));
    }
  }
}

void main() {
  test(
    'changing an avatar updates a peer after channel participation with discovery off',
    () async {
      final a = LinkedRadio(),
          b = LinkedRadio()..key = Uint8List.fromList(List.filled(32, 2));
      a.other = b;
      b.other = a;
      final first = MioHere(a, DirectTestStore()),
          second = MioHere(b, DirectTestStore());
      first.joined.add('hiking');
      second.joined.add('hiking');
      await first.setupRadio();
      await second.setupRadio();
      await first.sendTag('hiking', 'hello');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(first.discovering, isFalse);
      final sender = hex(digestPrefix(a.publicKey!, 8));
      expect(second.nodeProfiles[sender]!.avatarId, 0);
      await first.setNodeAvatar(600);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(second.nodeProfiles[sender]!.avatarId, 600);
      second.nodeProfiles[sender]!.avatarId = 0;
      await first.setupRadio();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(second.nodeProfiles[sender]!.avatarId, 600);
      expect(first.discovering, isFalse);
      first.dispose();
      second.dispose();
      await a.close();
      await b.close();
    },
  );
  test(
    'changing an avatar does not announce a passive listening channel',
    () async {
      final radio = LinkedRadio();
      final listener = MioHere(radio, DirectTestStore())..joined.add('hiking');
      await listener.setupRadio();
      await listener.setNodeAvatar(600);
      await listener.setupRadio();
      expect(radio.sentGroups, isEmpty);
      expect(listener.discovering, isFalse);
      listener.dispose();
      await radio.close();
    },
  );
}
