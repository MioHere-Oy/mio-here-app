import '../l10n/ui_strings.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../application/miohere.dart';
import '../application/user_error.dart';
import 'island_components.dart';

class GroupDetailsPage extends StatefulWidget {
  const GroupDetailsPage({super.key, required this.app, required this.tag});
  final MioHere app;
  final String tag;
  @override
  State<GroupDetailsPage> createState() => _GroupDetailsPageState();
}

class _GroupDetailsPageState extends State<GroupDetailsPage> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  Future<void> change(Future<void> Function() save) async {
    try {
      await save();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr(context, userError(e)))));
      }
    }
  }

  String time(int millis) => formatPhoneTime(context, millis);
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final app = widget.app, tag = widget.tag;
      final settings = app.groupNotifications(tag);
      final count = app.heardPeerCount(tag);
      return Scaffold(
        appBar: AppBar(title: LText("#{0} · Channel settings", args: [tag])),
        body: ListView(
          children: [
            if (app.tags.contains(tag))
              IslandSwitchTile(
                title: LText('Advertise {0} publicly', args: [tag]),
                subtitle: const LText(
                  'Used when discovery is on. Listening to this channel does not broadcast your interests.',
                ),
                value: app.selectedTags.contains(tag),
                onChanged: (value) => change(() => app.selectTag(tag, value)),
              ),
            const ListTile(
              title: LText("Channel notifications"),
              subtitle: LText(
                "Alerts for this channel. Muted nodes do not trigger message alerts.",
              ),
            ),
            IslandSwitchTile(
              title: const LText("New peers heard"),
              value: settings.joins,
              onChanged: (v) =>
                  change(() => app.setGroupNotifications(tag, joins: v)),
            ),
            IslandSwitchTile(
              title: const LText("Messages"),
              value: settings.messages,
              onChanged: (v) =>
                  change(() => app.setGroupNotifications(tag, messages: v)),
            ),
            IslandSwitchTile(
              title: const LText("Tag announcements withdrawn"),
              value: settings.departures,
              onChanged: (v) =>
                  change(() => app.setGroupNotifications(tag, departures: v)),
            ),
            ListTile(
              title: LText('Recently heard: {0}', args: [count]),
              subtitle: LText(
                'Distinct other nodes heard on this Tag channel in the last {0} minutes. This is a local observation, not the channel size or an online list.',
                args: [app.recentObservationSeconds ~/ 60],
              ),
            ),
          ],
        ),
      );
    },
  );
}
