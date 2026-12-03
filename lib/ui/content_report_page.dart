import 'package:flutter/material.dart';
import '../application/content_report.dart';
import '../l10n/ui_strings.dart';
import '../platform/content_report_server.dart';
import 'package:url_launcher/url_launcher.dart';

class ContentReportPage extends StatefulWidget {
  const ContentReportPage({
    super.key,
    required this.node,
    this.text,
    this.receivedAt,
    this.server,
  });
  final String node;
  final String? text;
  final int? receivedAt;
  final ContentReportServer? server;
  @override
  State<ContentReportPage> createState() => _ContentReportPageState();
}

class _ContentReportPageState extends State<ContentReportPage> {
  final note = TextEditingController();
  ContentReportReason reason = ContentReportReason.harassment;
  ContentReport? selection;
  bool busy = false;
  String? receipt;
  bool failed = false;
  ContentReportPolicy? policy;
  bool loadingPolicy = false;
  ContentReportServer get server => widget.server ?? configuredContentReports;
  static const labels = {
    ContentReportReason.harassment: 'Harassment',
    ContentReportReason.hate: 'Hate speech',
    ContentReportReason.threats: 'Threats',
    ContentReportReason.sexual: 'Sexual content',
    ContentReportReason.spam: 'Spam',
    ContentReportReason.personalData: 'Personal information',
    ContentReportReason.other: 'Other',
  };

  @override
  void initState() {
    super.initState();
    loadPolicy();
  }

  Future<void> loadPolicy() async {
    if (!server.configured) return;
    setState(() => loadingPolicy = true);
    try {
      final result = await server.policy();
      if (mounted) setState(() => policy = result);
    } catch (_) {
      if (mounted) setState(() => policy = null);
    } finally {
      if (mounted) setState(() => loadingPolicy = false);
    }
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final report = selection;
    if (report == null || busy || policy == null) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final id = await server.submit(report);
      if (mounted) setState(() => receipt = id);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const LText('Report content')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const LText(
          'Only the node, selected message and reason shown here will be sent. Your other messages, Tags, location and keys are not included.',
        ),
        const SizedBox(height: 16),
        if (loadingPolicy) const LinearProgressIndicator(),
        if (policy != null) ...[
          LText('Handled by: {0}', args: [policy!.operator]),
          SelectableText(policy!.contact),
          LText(
            'Reports are kept for up to {0} days. An administrator may delete them sooner.',
            args: [policy!.retentionDays],
          ),
          TextButton(
            onPressed: () => launchUrl(
              Uri.parse(policy!.privacyUrl),
              mode: LaunchMode.externalApplication,
            ),
            child: const LText('Report privacy policy'),
          ),
        ] else if (!loadingPolicy) ...[
          const LText(
            'Reporting is temporarily unavailable. You can still ignore this node locally.',
          ),
          if (server.configured)
            TextButton(onPressed: loadPolicy, child: const LText('Retry')),
        ],
        LText('Node {0}', args: [widget.node]),
        if (widget.text != null) ...[
          const SizedBox(height: 12),
          const LText('Selected message'),
          SelectableText(widget.text!),
          if (widget.receivedAt != null)
            Text(formatPhoneTime(context, widget.receivedAt!)),
        ],
        const SizedBox(height: 16),
        if (receipt != null) ...[
          const LText(
            'Report received. This does not remove messages from other radios.',
          ),
          LText('Receipt: {0}', args: [receipt]),
        ] else if (selection == null) ...[
          DropdownButtonFormField<ContentReportReason>(
            initialValue: reason,
            decoration: InputDecoration(
              labelText: tr(context, 'Report reason'),
            ),
            items: [
              for (final value in ContentReportReason.values)
                DropdownMenuItem(value: value, child: LText(labels[value]!)),
            ],
            onChanged: (value) => setState(() => reason = value!),
          ),
          TextField(
            controller: note,
            maxLength: 250,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: tr(context, 'Additional reason'),
            ),
            onChanged: (_) => setState(() {}),
          ),
          FilledButton(
            onPressed:
                reason == ContentReportReason.other && note.text.trim().isEmpty
                ? null
                : () => setState(
                    () => selection = ContentReport(
                      senderNodeId: widget.node,
                      reason: reason,
                      reasonText: note.text.trim(),
                      messageText: widget.text,
                      receivedAt: widget.receivedAt,
                    ),
                  ),
            child: const LText('Review report'),
          ),
        ] else ...[
          LText(labels[selection!.reason]!),
          if (selection!.reasonText.isNotEmpty)
            SelectableText(selection!.reasonText),
          const SizedBox(height: 12),
          const LText(
            'Submitting sends this information to the report service. The service also receives your network IP address. Nothing is sent until you confirm.',
          ),
          if (failed)
            const LText(
              'Receipt could not be confirmed. Check your internet connection and retry the same report. It will not be sent automatically.',
            ),
          if (busy) const LinearProgressIndicator(),
          FilledButton(
            onPressed: busy || policy == null ? null : send,
            child: LText(failed ? 'Retry report' : 'Confirm and submit report'),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () => setState(() {
                    selection = null;
                    failed = false;
                  }),
            child: const LText('Edit report'),
          ),
        ],
      ],
    ),
  );
}
