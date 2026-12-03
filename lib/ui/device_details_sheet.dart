import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/ui_strings.dart';
import 'island_components.dart';

class DeviceDetailsSheet extends StatelessWidget {
  const DeviceDetailsSheet({
    super.key,
    required this.name,
    required this.hardware,
    required this.firmware,
    this.publicKey,
    this.onRefresh,
    this.onUnpair,
  });
  final String name, hardware, firmware;
  final String? publicKey;
  final VoidCallback? onRefresh, onUnpair;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const SizedBox(width: 48),
                  Expanded(
                    child: LText(
                      'Device details',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                name,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (hardware.isNotEmpty && hardware != name)
                Text(hardware, textAlign: TextAlign.center),
              if (firmware.isNotEmpty)
                LText(
                  'Firmware {0}',
                  args: [firmware],
                  textAlign: TextAlign.center,
                ),
              if (publicKey case final key?) ...[
                const SizedBox(height: 20),
                IslandCard(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: LText(
                                'Radio public key',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            IconButton(
                              tooltip: tr(context, 'Copy public key'),
                              icon: const Icon(Icons.copy_outlined),
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: key),
                                );
                                if (context.mounted) {
                                  islandNotify(
                                    context,
                                    tr(context, 'Public key copied'),
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                        const LText('Identity of the connected radio.'),
                        const SizedBox(height: 12),
                        SelectableText(
                          key,
                          style: const TextStyle(fontSize: 13, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (onRefresh != null || onUnpair != null)
                const SizedBox(height: 12),
              if (onRefresh != null)
                FilledButton.icon(
                  onPressed: onRefresh,
                  icon: const Icon(Icons.key_outlined),
                  label: const LText(
                    'Refresh device authorization',
                    textAlign: TextAlign.center,
                  ),
                ),
              if (onRefresh != null && onUnpair != null)
                const SizedBox(height: 18),
              if (onUnpair != null)
                OutlinedButton.icon(
                  onPressed: onUnpair,
                  icon: const Icon(Icons.bluetooth_disabled),
                  label: const LText(
                    'Unpair radio',
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
