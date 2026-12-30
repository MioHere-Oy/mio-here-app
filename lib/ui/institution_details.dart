import '../l10n/ui_strings.dart';
import '../platform/companion.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../application/miohere.dart';
import '../application/user_error.dart';
import '../protocol/institutions.dart';
import 'island_components.dart';

class InstitutionDetailsPage extends StatefulWidget {
  const InstitutionDetailsPage({
    super.key,
    required this.app,
    required this.institution,
    required this.review,
  });
  final MioHere app;
  final Institution institution;
  final Future<void> Function(Institution) review;
  @override
  State<InstitutionDetailsPage> createState() => _InstitutionDetailsPageState();
}

class _InstitutionDetailsPageState extends State<InstitutionDetailsPage> {
  bool working = false;
  String? error;
  Future<void> run(Future<void> Function() action) async {
    if (working) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = userError(e));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final app = widget.app, institution = widget.institution;
      final subscribed =
          app.followed.contains(institution.id) &&
          app.trusted[institution.id]?.root == institution.root;
      return Scaffold(
        appBar: AppBar(title: const LText("Channel introduction")),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.campaign_outlined, size: 40),
                const SizedBox(height: 16),
                Text(
                  institution.name,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (const bool.fromEnvironment('MIOHERE_TEST_ENVIRONMENT'))
                      IslandTag(tr(context, "Test environment")),
                    IslandTag(
                      tr(context, institution.identity.label),
                      active: institution.identity.label == 'MioHere verified',
                    ),
                    IslandTag(
                      displayCategory(
                        context,
                        app.feedCategory(institution.id),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                LText(
                  "About this channel",
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                SelectableText(
                  institution.description.isEmpty
                      ? tr(
                          context,
                          'This channel has not provided an introduction. Check its website and verification details before subscribing.',
                        )
                      : institution.description,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyLarge?.copyWith(height: 1.6),
                ),
                const SizedBox(height: 24),
                LText(
                  "What subscribing does",
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                const LText(
                  "MioHere shows announcements whose signatures match this channel. Subscribing does not share your profile or location with the institution.",
                ),
                if (institution.identity.website.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  const LText("Official website"),
                  const SizedBox(height: 6),
                  SelectableText(institution.identity.website),
                  TextButton.icon(
                    icon: const Icon(Icons.open_in_new),
                    label: const LText("Open website"),
                    onPressed: working
                        ? null
                        : () => run(() async {
                            if (!await launchUrl(
                              Uri.parse(institution.identity.website),
                              mode: LaunchMode.externalApplication,
                            )) {
                              throw StateError('Could not open the website');
                            }
                          }),
                  ),
                ],
                const SizedBox(height: 20),
                IslandCollapse(
                  title: tr(context, "Verification and key details"),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr(context, institution.identity.label)),
                          const SizedBox(height: 8),
                          Text(
                            institution.identity.label == 'MioHere verified'
                                ? tr(
                                    context,
                                    "MioHere has certified this institution identity. The introduction is signed by the institution.",
                                  )
                                : tr(
                                    context,
                                    "The displayed institution name is not certified by MioHere. Confirm its key through an independent source.",
                                  ),
                          ),
                          const SizedBox(height: 12),
                          const LText("Key fingerprint"),
                          SelectableText(
                            institution.fingerprint,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                          ),
                          TextButton(
                            onPressed: working
                                ? null
                                : () => run(() => widget.review(institution)),
                            child: const LText("Review key material"),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (subscribed &&
                    app.radio is Companion &&
                    (app.radio as Companion).supportsHandheldFeeds &&
                    institution.publishers.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const LText(
                    "Copy a signing key to this T9 for offline announcements. Remove it separately on the radio.",
                  ),
                  for (final grant in institution.publishers)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.bluetooth_connected),
                      label: LText(
                        "Copy to T9 · {0}",
                        args: [grant.id.substring(0, 8)],
                      ),
                      onPressed: working
                          ? null
                          : () => run(() async {
                              final trusted = app.trusted[institution.id];
                              if (trusted == null ||
                                  !app.followed.contains(institution.id) ||
                                  trusted.root != institution.root ||
                                  !trusted.publishers.any(
                                    (g) =>
                                        g.id == grant.id &&
                                        g.start == grant.start &&
                                        g.end == grant.end,
                                  )) {
                                throw StateError('Review and subscribe');
                              }
                              await (app.radio as Companion).copyPublisher(
                                trusted,
                                trusted.publishers.firstWhere(
                                  (g) =>
                                      g.id == grant.id &&
                                      g.start == grant.start &&
                                      g.end == grant.end,
                                ),
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: LText("Signing key saved on T9"),
                                  ),
                                );
                              }
                            }),
                    ),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(tr(context, error!)),
                  ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
            child: FilledButton.icon(
              icon: working
                  ? const Icon(Icons.hourglass_top_rounded)
                  : Icon(
                      subscribed
                          ? Icons.bookmark_remove_outlined
                          : Icons.bookmark_add_outlined,
                    ),
              label: Text(
                working
                    ? tr(context, "Working…")
                    : subscribed
                    ? tr(context, "Unsubscribe")
                    : tr(context, "Review and subscribe"),
              ),
              onPressed: working
                  ? null
                  : () => run(() async {
                      if (subscribed) {
                        await app.follow(institution.id, false);
                      } else {
                        await widget.review(institution);
                      }
                    }),
            ),
          ),
        ),
      );
    },
  );
}
