import '../l10n/ui_strings.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../application/miohere.dart';

class BulletinDetailsPage extends StatefulWidget {
  const BulletinDetailsPage({super.key, required this.app, required this.item});
  final MioHere app;
  final Bulletin item;
  @override
  State<BulletinDetailsPage> createState() => _BulletinDetailsPageState();
}

class _BulletinDetailsPageState extends State<BulletinDetailsPage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _readAfterFrame();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _readAfterFrame();
  }

  void _readAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(
          widget.app
              .markBulletinRead(widget.item)
              .catchError(widget.app.report),
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final institution = widget.app.trusted[widget.item.institution];
    return Scaffold(
      appBar: AppBar(
        title: Text(institution?.name ?? tr(context, "Subscribed message")),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, institution?.identity.label ?? ""),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              if (widget.item.phoneTime != null)
                Text(formatPhoneTime(context, widget.item.phoneTime!)),
              const SizedBox(height: 24),
              SelectableText(
                widget.item.message.text,
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(height: 1.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
