import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/ui_strings.dart';
import 'island_components.dart';

const privacyPolicyUrl = 'https://www.miohere.com/privacy';

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const LText('Privacy policy')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const LText(
          'This summary is available offline. The full policy on our website explains online services and your rights.',
        ),
        const SizedBox(height: 16),
        const IslandCard(
          child: Padding(
            padding: EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('MioHere Oy · 3671407-2'),
                SizedBox(height: 8),
                SelectableText('hello@miohere.com'),
                SizedBox(height: 16),
                LText(
                  'Radio messages use Bluetooth and LoRa. Conversations, subscriptions, local labels and ignored nodes are saved on your phone.',
                ),
                SizedBox(height: 16),
                LText(
                  'Tag channels are public interest channels. Other receivers may keep their own copies of messages.',
                ),
                SizedBox(height: 16),
                LText(
                  'Heatmap contributions are optional and off by default. Shared areas are at least 1 km across. You can turn contributions off in Tag heatmap privacy.',
                ),
                SizedBox(height: 16),
                LText(
                  'Firmware checks and institution directory downloads contact our servers. The servers receive network information, including your IP address and request metadata.',
                ),
                SizedBox(height: 16),
                LText(
                  'If you choose to report a message or node, review the selected content and reason before submitting. MioHere Oy keeps submitted reports for up to 30 days; administrators can delete them earlier.',
                ),
                SizedBox(height: 16),
                LText(
                  'To remove conversations and preferences, clear MioHere storage in your phone settings or delete the App. Recovery credentials use separate protected storage. Keep an encrypted export if you need them later.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.open_in_new),
          label: const LText('Read full privacy policy online'),
          onPressed: () async {
            var opened = false;
            try {
              opened = await launchUrl(
                Uri.parse(privacyPolicyUrl),
                mode: LaunchMode.externalApplication,
              );
            } catch (_) {
              // Keep the offline summary available if no browser is available.
            }
            if (!opened && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: LText(
                    'Could not open the website. Try again when you are online.',
                  ),
                ),
              );
            }
          },
        ),
        const SizedBox(height: 8),
        const SelectableText(privacyPolicyUrl),
      ],
    ),
  );
}
