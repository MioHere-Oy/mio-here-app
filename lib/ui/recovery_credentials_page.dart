import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../application/recovery_credentials.dart';
import '../application/user_error.dart';
import '../application/online_service.dart';
import '../l10n/ui_strings.dart';
import 'island_components.dart';
import '../platform/device_recovery_server.dart';

class RecoveryCredentialsPage extends StatefulWidget {
  const RecoveryCredentialsPage({super.key, required this.credentials});
  final RecoveryCredentials credentials;
  @override
  State<RecoveryCredentialsPage> createState() =>
      _RecoveryCredentialsPageState();
}

class _RecoveryCredentialsPageState extends State<RecoveryCredentialsPage> {
  List<RecoveryCredential> entries = [];
  bool busy = true;
  String? error, notice;
  Future<void> Function()? retryOnline;
  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final loaded = await widget.credentials.list();
      if (mounted) {
        setState(() {
          entries = loaded;
          busy = false;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error =
              'Saved recovery credentials are unavailable. Import your exported credential or try again.';
        });
      }
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
      retryOnline = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = userError(e);
          if (e is OnlineServiceException) retryOnline = action;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> password(bool exporting) => showDialog<String>(
    context: context,
    builder: (_) => _RecoveryPasswordDialog(exporting: exporting),
  );
  Future<void> export(RecoveryCredential item) async {
    final secret = await password(true);
    if (secret == null) return;
    await run(() async {
      final bytes = await RecoveryFile.export(item, secret);
      if (!mounted) return;
      final saved = await FilePicker.platform.saveFile(
        dialogTitle: tr(context, 'Save recovery credential'),
        fileName: 'MioHere-${item.proof.hardwareUid}.miohere-recovery',
        type: FileType.custom,
        allowedExtensions: ['miohere-recovery'],
        bytes: bytes,
      );
      if (saved != null && mounted) {
        setState(
          () => notice =
              'Recovery credential exported. Keep the file and its password; both are needed to import it.',
        );
      }
    });
  }

  Future<void> import() async {
    Uint8List? bytes;
    await run(() async {
      final selected = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['miohere-recovery'],
        withData: false,
      );
      if (selected == null) return;
      final file = selected.files.single;
      if (file.size <= 0 ||
          file.size > RecoveryFile.maxBytes ||
          file.path == null) {
        throw const FormatException('Invalid recovery file size');
      }
      final input = File(file.path!);
      if (await input.length() > RecoveryFile.maxBytes) {
        throw const FormatException('Invalid recovery file size');
      }
      bytes = await input.readAsBytes();
    });
    if (bytes == null || !mounted) return;
    final secret = await password(false);
    if (secret == null) return;
    await run(() async {
      final item = await RecoveryFile.import(bytes!, secret);
      RecoveryCredential? existing;
      var unreadable = false;
      try {
        existing = await widget.credentials.find(item.proof.hardwareUid);
      } catch (_) {
        unreadable = true;
      }
      if (!mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => IslandDialog(
          scrollable: true,
          title: LText(
            unreadable
                ? 'Replace unavailable recovery storage?'
                : existing != null
                ? 'Replace saved recovery credential?'
                : 'Import recovery credential?',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.proof.deviceId),
              Text(item.proof.hardwareUid),
              const SizedBox(height: 12),
              if (unreadable)
                const LText(
                  'The saved recovery credentials cannot be read. Replacing this storage keeps only the imported credential. Your messages and other App data are kept.',
                ),
              const LText(
                'This saves the device recovery credential on this phone. It does not restore phone history.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const LText('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const LText('Import'),
            ),
          ],
        ),
      );
      if (accepted != true) return;
      await widget.credentials.importCredential(
        item,
        replace: true,
        replaceUnreadable: unreadable,
      );
      final loaded = await widget.credentials.list();
      if (mounted) {
        setState(() {
          entries = loaded;
          notice =
              'Recovery credential imported. The recovery service verifies device authorization when you request restoration.';
        });
      }
    });
  }

  Future<void> remove(RecoveryCredential item) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => IslandDialog(
        scrollable: true,
        title: const LText('Remove saved recovery credential?'),
        content: const LText(
          'Export it first if needed. This removes the saved credential from this phone; exported files remain usable unless the credential is revoked.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const LText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const LText('Remove from this phone'),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    await run(() async {
      await widget.credentials.remove(item.proof.hardwareUid);
      final loaded = await widget.credentials.list();
      if (mounted) setState(() => entries = loaded);
    });
  }

  Future<void> revoke(RecoveryCredential item) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => IslandDialog(
        scrollable: true,
        title: const LText('Revoke recovery credential?'),
        content: const LText(
          'This disables this credential and every exported copy at the recovery service. It does not erase the radio. Connect the authorized radio again to prepare a new credential.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const LText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const LText('Revoke'),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    await run(() async {
      await configuredRecoveryService().revoke(item);
      await widget.credentials.remove(item.proof.hardwareUid);
      final loaded = await widget.credentials.list();
      if (mounted) {
        setState(() {
          entries = loaded;
          notice =
              'Recovery credential revoked. Its exported copies can no longer authorize restoration.';
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const LText('Recovery credentials'),
      centerTitle: true,
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 690),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const LText(
              'Your radio prepares a recovery credential automatically. Export a password-protected copy to keep it when changing phones.',
            ),
            const SizedBox(height: 12),
            const LText(
              'Recovery and revocation need internet. Importing or exporting your recovery file works offline.',
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: busy ? null : import,
              icon: const Icon(Icons.file_open_outlined),
              label: const LText('Import recovery file'),
            ),
            const SizedBox(height: 20),
            if (busy)
              const Padding(
                padding: EdgeInsets.all(16),
                child: IslandProgress(),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(tr(context, error!)),
              ),
            if (retryOnline != null)
              TextButton.icon(
                onPressed: busy ? null : () => run(retryOnline!),
                icon: const Icon(Icons.refresh),
                label: const LText('Retry'),
              ),
            if (notice != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(tr(context, notice!)),
              ),
            if (!busy && entries.isEmpty && error == null)
              const ListTile(title: LText('No saved recovery credentials')),
            for (final item in entries)
              IslandCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 4, right: 12),
                            child: Icon(Icons.key_outlined, size: 28),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const LText(
                                  'MioHere Card',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item.proof.deviceId,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            enabled: !busy,
                            tooltip: tr(context, 'Credential actions'),
                            onSelected: (action) async {
                              if (action == 'remove') {
                                await remove(item);
                              } else if (action == 'revoke') {
                                await revoke(item);
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'remove',
                                child: LText('Remove from this phone'),
                              ),
                              PopupMenuItem(
                                value: 'revoke',
                                child: LText('Revoke recovery credential'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      IslandTag(
                        tr(context, 'Saved locally'),
                        active: false,
                        icon: Icons.phone_android_outlined,
                      ),
                      const SizedBox(height: 12),
                      LText(
                        'Hardware ID: {0}',
                        args: [item.proof.hardwareUid],
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      LText(
                        'Saved on: {0}',
                        args: [formatPhoneDate(context, item.createdAt)],
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: busy ? null : () => export(item),
                          icon: const Icon(Icons.file_download_outlined),
                          label: const LText('Export encrypted file'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _RecoveryPasswordDialog extends StatefulWidget {
  const _RecoveryPasswordDialog({required this.exporting});
  final bool exporting;
  @override
  State<_RecoveryPasswordDialog> createState() =>
      _RecoveryPasswordDialogState();
}

class _RecoveryPasswordDialogState extends State<_RecoveryPasswordDialog> {
  final password = TextEditingController(),
      confirmation = TextEditingController();
  String? error;
  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  void submit() {
    if (password.text.trim().runes.length < 12 || password.text.length > 1024) {
      setState(
        () => error = 'Use a recovery-file password of at least 12 characters',
      );
      return;
    }
    if (widget.exporting && password.text != confirmation.text) {
      setState(() => error = 'The passwords do not match');
      return;
    }
    Navigator.pop(context, password.text);
  }

  @override
  Widget build(BuildContext context) => IslandDialog(
    scrollable: true,
    title: LText(
      widget.exporting ? 'Protect recovery file' : 'Unlock recovery file',
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const LText(
          'Use a long, unique password. MioHere cannot recover a forgotten file password.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: password,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          maxLength: 1024,
          decoration: InputDecoration(
            labelText: tr(context, 'File password'),
            counterText: '',
          ),
        ),
        if (widget.exporting)
          TextField(
            controller: confirmation,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 1024,
            decoration: InputDecoration(
              labelText: tr(context, 'Repeat file password'),
              counterText: '',
            ),
          ),
        if (error != null) Text(tr(context, error!)),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const LText('Cancel'),
      ),
      FilledButton(onPressed: submit, child: const LText('Continue')),
    ],
  );
}
