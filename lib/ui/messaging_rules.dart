import 'package:flutter/material.dart';
import '../application/store.dart';
import '../l10n/ui_strings.dart';
import 'island_components.dart';

const messagingRulesKey = 'messaging-rules-v1';

Future<bool> ensureMessagingRules(
  BuildContext context,
  LocalStore store, {
  bool review = false,
}) async {
  if (!review && await store.getString(messagingRulesKey) == 'accepted') {
    return true;
  }
  if (!context.mounted) return false;
  final accepted = await showDialog<bool>(
    context: context,
    builder: (dialog) => IslandDialog(
      title: const LText('Messaging rules'),
      scrollable: true,
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LText(
            'Tag channels are public. Share only information you are comfortable sharing with other listeners.',
          ),
          SizedBox(height: 12),
          LText(
            'Do not send harassment, hate speech, threats, sexual exploitation, illegal content or spam. Do not share another person’s private information without permission.',
          ),
          SizedBox(height: 12),
          LText(
            'You can ignore a sender in node details. Where reporting is available, review the selected content before submitting a report.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const LText('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const LText('Accept messaging rules'),
        ),
      ],
    ),
  );
  if (accepted != true) return false;
  await store.setString(messagingRulesKey, 'accepted');
  return true;
}
