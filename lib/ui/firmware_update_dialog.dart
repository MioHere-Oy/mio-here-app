import '../l10n/ui_strings.dart';
import 'island_components.dart';
import 'package:flutter/material.dart';

import '../application/firmware_update.dart';

class FirmwareUpdateDialog extends StatelessWidget {
  const FirmwareUpdateDialog({
    super.key,
    required this.update,
    this.fromServer = false,
    this.releaseNotes = '',
    this.onUsbRecovery,
  });
  final FirmwareUpdate update;
  final bool fromServer;
  final String releaseNotes;
  final VoidCallback? onUsbRecovery;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: update,
    builder: (context, _) => PopScope(
      canPop: !update.active,
      child: IslandDialog(
        scrollable: true,
        title: const LText("Firmware update"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              update.image.hardware,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  update.image.version,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                LText(
                  "{0} KiB",
                  args: [formatDecimal(context, update.image.size / 1024, 1)],
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (update.phase == UpdatePhase.ready) ...[
              if (releaseNotes.isNotEmpty) ...[
                Text(releaseNotes),
                const SizedBox(height: 12),
              ],
              Text(
                fromServer
                    ? tr(
                        context,
                        "Downloaded from the MioHere update server. Keep the radio powered and nearby, and keep this screen open until the update finishes.",
                      )
                    : tr(
                        context,
                        "Use a package from a source you trust. Keep the radio powered and nearby, and keep this screen open until the update finishes. Discovery will stop during the update.",
                      ),
              ),
              if (!fromServer) ...[
                const SizedBox(height: 8),
                const LText(
                  "The package checksum checks file integrity; it does not verify the publisher.",
                ),
                const SizedBox(height: 8),
                SelectableText(
                  'SHA-256 ${update.image.digest}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ] else ...[
              Text(firmwareStatus(context, update.status, update.percent)),
              if (update.active) ...[
                const SizedBox(height: 12),
                IslandProgress(
                  value:
                      update.phase == UpdatePhase.transferring &&
                          update.percent > 0
                      ? update.percent / 100
                      : null,
                ),
              ],
              if (update.error case final error?) ...[
                const SizedBox(height: 12),
                Text(tr(context, error)),
                const SizedBox(height: 8),
                Text(
                  update.phase == UpdatePhase.reconnectFailed
                      ? tr(
                          context,
                          "Reconnect the radio to check its installed firmware version.",
                        )
                      : tr(
                          context,
                          "Keep the radio powered and nearby, then tap Retry update. If it still cannot connect, contact MioHere support.",
                        ),
                ),
              ],
            ],
          ],
        ),
        actions: [
          if (update.canStop)
            TextButton(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => IslandDialog(
                    title: const LText('Stop this update?'),
                    content: const LText(
                      'Stopping may require USB recovery with a computer. Keep the radio powered.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const LText('Keep updating'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const LText('Stop update'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) await update.stop();
              },
              child: const LText('Stop update'),
            ),
          TextButton(
            onPressed: update.active ? null : () => Navigator.pop(context),
            child: Text(
              update.phase == UpdatePhase.ready
                  ? tr(context, "Cancel")
                  : tr(context, "Close"),
            ),
          ),
          if (update.phase == UpdatePhase.ready ||
              update.phase == UpdatePhase.failed)
            FilledButton(
              onPressed: update.start,
              child: Text(
                update.phase == UpdatePhase.ready
                    ? tr(context, "Install update")
                    : tr(context, "Retry update"),
              ),
            ),
          if ((update.phase == UpdatePhase.ready ||
                  update.phase == UpdatePhase.failed ||
                  update.phase == UpdatePhase.reconnectFailed) &&
              onUsbRecovery != null)
            TextButton.icon(
              onPressed: onUsbRecovery,
              icon: const Icon(Icons.usb),
              label: const LText('USB recovery'),
            ),
          if (update.phase == UpdatePhase.reconnectFailed ||
              (update.recovering && update.phase == UpdatePhase.failed))
            FilledButton(
              onPressed: update.reconnect,
              child: const LText("Reconnect radio"),
            ),
        ],
      ),
    ),
  );
}
