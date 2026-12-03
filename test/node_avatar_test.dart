import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/domain/node_avatar.dart';
import 'package:miohere_app/protocol/wire.dart';
import 'package:miohere_app/ui/node_avatar_picker.dart';
import 'package:miohere_app/ui/private_messages.dart';
import 'support/direct_fakes.dart';

void main() {
  testWidgets(
    'node details display the remote emoji rather than the local avatar',
    (tester) async {
      final radio = DirectTestRadio();
      final app = MioHere(radio, DirectTestStore())..joined.add('hiking');
      await app.setupRadio();
      await app.setNodeAvatar(7);
      await app.receiveNodeIdentity(
        NodeIdentity(radio.peer, 1, radio.peerKey, ['hiking'], avatarId: 600),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: NodeDetailsPage(app: app, node: radio.peer),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(nodeAvatars[600]), findsOneWidget);
      expect(find.text(nodeAvatars[7]), findsNothing);
      await app.receiveNodeIdentity(
        NodeIdentity(radio.peer, 2, radio.peerKey, ['hiking'], avatarId: 601),
      );
      await tester.pumpAndSettle();
      expect(find.text(nodeAvatars[600]), findsNothing);
      expect(find.text(nodeAvatars[601]), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      app.dispose();
      await radio.close();
    },
  );
  test(
    'catalog has over 500 distinct emoji, stable initial IDs and two-byte IDs',
    () {
      expect(nodeAvatars.length - 1, greaterThanOrEqualTo(500));
      expect(nodeAvatars.toSet().length, nodeAvatars.length);
      expect(nodeAvatars[1], '🦊');
      expect(nodeAvatars[32], '📻');
      expect(nodeAvatarNamesFi.length, nodeAvatars.length);
      expect(nodeAvatarNamesFi.every((s) => s.isNotEmpty), isTrue);
      final radio = DirectTestRadio();
      final encoded = NodeIdentity(radio.peer, 5, radio.peerKey, [
        'hiking',
      ], avatarId: 600).encode();
      expect((TagPacket.decode(encoded) as NodeIdentity).avatarId, 600);
      expect(encoded[48], 600 & 255);
      expect(encoded[49], 600 >> 8);
      radio.close();
    },
  );
  testWidgets('picker searches Finnish names and saves the selected emoji', (
    tester,
  ) async {
    final radio = DirectTestRadio();
    final app = MioHere(radio, DirectTestStore());
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => chooseNodeAvatar(context, app),
              child: const Text('Choose'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'kettu');
    await tester.pumpAndSettle();
    await tester.tap(find.text('🦊'));
    await tester.pumpAndSettle();
    expect(app.avatarId, 1);
    expect(await app.store.getInt('node-avatar'), 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
    await radio.close();
  });
}
