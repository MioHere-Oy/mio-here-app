import 'package:flutter/material.dart';
import '../application/miohere.dart';
import '../application/user_error.dart';
import '../l10n/ui_strings.dart';
import 'island_components.dart';

Future<void> editIgnoredNode(
  BuildContext context,
  MioHere app,
  String id,
) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _IgnoreNodeDialog(app: app, id: id),
  );
}

class _IgnoreNodeDialog extends StatefulWidget {
  const _IgnoreNodeDialog({required this.app, required this.id});
  final MioHere app;
  final String id;
  @override
  State<_IgnoreNodeDialog> createState() => _IgnoreNodeDialogState();
}

class _IgnoreNodeDialogState extends State<_IgnoreNodeDialog> {
  late final IgnoredNode? previous;
  late final TextEditingController note;
  late IgnoreReason reason;
  bool busy = false;
  String? error;
  String get id => widget.id;
  @override
  void initState() {
    super.initState();
    previous = widget.app.ignoredNodes[id];
    reason = previous?.reason ?? IgnoreReason.abusiveLanguage;
    note = TextEditingController(text: previous?.note ?? '');
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.app.ignoreNode(id, reason, note.text);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = userError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: IslandDialog(
      scrollable: true,
      title: LText(
        previous == null ? 'Ignore this node?' : 'Edit ignore reason',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(localizedNode(context, id)),
          const SizedBox(height: 12),
          const LText(
            'Applies to all Tag channels on this phone. Your reasons are stored locally by MioHere. New messages from this node will not be saved.',
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<IgnoreReason>(
            initialValue: reason,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr(context, 'Reason')),
            items: [
              for (final value in IgnoreReason.values)
                DropdownMenuItem(
                  value: value,
                  child: Text(tr(context, value.label)),
                ),
            ],
            onChanged: busy ? null : (value) => setState(() => reason = value!),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: note,
            enabled: !busy,
            minLines: 2,
            maxLines: 4,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: tr(
                context,
                reason == IgnoreReason.other ? 'Your reason' : 'Optional note',
              ),
            ),
          ),
          if (error != null) Text(tr(context, error!)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const LText('Cancel'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: LText(previous == null ? 'Ignore node' : 'Save reason'),
        ),
      ],
    ),
  );
}

class LocalBlacklistPage extends StatelessWidget {
  const LocalBlacklistPage({super.key, required this.app});
  final MioHere app;

  Future<void> remove(BuildContext context, IgnoredNode node) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => IslandDialog(
        title: const LText('Stop ignoring this node?'),
        content: const LText(
          'Previously hidden history will be visible again. Messages skipped while ignored cannot be recovered.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const LText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const LText('Stop ignoring'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await app.stopIgnoring(node.id);
    } catch (e) {
      if (context.mounted) islandNotify(context, tr(context, userError(e)));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final nodes = app.ignoredNodes.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return Scaffold(
        appBar: AppBar(title: const LText('Local blacklist')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: LText(
                'Ignored nodes and your reasons are saved in your local MioHere data.',
              ),
            ),
            if (nodes.isEmpty)
              const ListTile(
                title: LText('No ignored nodes'),
                subtitle: LText(
                  'Use Ignore sender beside a received Tag channel message.',
                ),
              ),
            for (final node in nodes)
              IslandCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        localizedNode(context, node.id),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(tr(context, node.reason.label)),
                      if (node.note.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SelectableText(node.note),
                        ),
                      const SizedBox(height: 8),
                      LText(
                        'Ignored on: {0}',
                        args: [formatPhoneTime(context, node.createdAt)],
                      ),
                      if (node.updatedAt != node.createdAt)
                        LText(
                          'Reason updated: {0}',
                          args: [formatPhoneTime(context, node.updatedAt)],
                        ),
                      Wrap(
                        spacing: 12,
                        children: [
                          TextButton(
                            onPressed: () =>
                                editIgnoredNode(context, app, node.id),
                            child: const LText('Edit reason'),
                          ),
                          TextButton(
                            onPressed: () => remove(context, node),
                            child: const LText('Stop ignoring'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
