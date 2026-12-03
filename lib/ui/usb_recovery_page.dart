import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../application/user_error.dart';
import '../l10n/ui_strings.dart';
import '../platform/firmware_server.dart';
import '../protocol/firmware.dart';
import 'island_components.dart';

class UsbRecoveryPage extends StatefulWidget {
  const UsbRecoveryPage({
    super.key,
    required this.server,
    required this.release,
    required this.image,
    this.onReconnect,
  });
  final FirmwareServer server;
  final FirmwareRelease release;
  final FirmwareImage image;
  final Future<void> Function()? onReconnect;
  @override
  State<UsbRecoveryPage> createState() => _UsbRecoveryPageState();
}

class _UsbRecoveryPageState extends State<UsbRecoveryPage> {
  bool busy = false;
  String? error;
  bool saved = false;
  Future<void> download() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final bytes = await widget.server.downloadRecovery(
        widget.release,
        widget.image,
      );
      if (!mounted) return;
      final path = await FilePicker.platform.saveFile(
        dialogTitle: mounted ? tr(context, 'Save USB recovery file') : null,
        fileName: '${widget.image.board}-${widget.image.version}-recovery.uf2',
        type: FileType.custom,
        allowedExtensions: ['uf2'],
        bytes: bytes,
      );
      if (mounted && path != null) setState(() => saved = true);
    } catch (e) {
      if (mounted) setState(() => error = userError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const LText('USB recovery')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            '${widget.image.hardware} · ${widget.image.version}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 20),
          const LText(
            'If Bluetooth retry cannot find the radio after an interrupted update, use a computer for USB recovery.',
          ),
          const SizedBox(height: 20),
          const LText(
            '1. Keep the radio powered and connect it to a computer with a USB data cable.',
          ),
          const SizedBox(height: 12),
          LText(
            '2. Open the USB drive named {0}. If it does not appear, quickly press RST twice.',
            args: [widget.release.recovery!.driveLabel],
          ),
          const SizedBox(height: 12),
          const LText(
            '3. Save the matching recovery file below, transfer it to the computer, then copy it onto the radio USB drive.',
          ),
          const SizedBox(height: 12),
          const LText(
            '4. Wait for the radio to restart, return to MioHere and reconnect. Confirm Bluetooth pairing if requested; no code is needed.',
          ),
          const SizedBox(height: 20),
          const LText(
            'The recovery file updates only the application. Your Node ID and existing phone history are kept. Do not format the radio drive.',
          ),
          const SizedBox(height: 24),
          if (busy) const IslandProgress(),
          FilledButton.icon(
            onPressed: busy ? null : download,
            icon: const Icon(Icons.download),
            label: const LText('Save recovery file'),
          ),
          if (widget.onReconnect != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      Navigator.of(context).pop();
                      await widget.onReconnect!();
                    },
              child: const LText('Check recovered radio'),
            ),
          if (saved)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: LText(
                'Recovery file saved. Copy it to the radio USB drive using your computer.',
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(tr(context, error!)),
            ),
        ],
      ),
    ),
  );
}
