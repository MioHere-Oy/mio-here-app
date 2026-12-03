import '../l10n/ui_strings.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../platform/legal.dart';
import 'island_components.dart';
import 'privacy_page.dart';

class AboutMioHerePage extends StatefulWidget {
  const AboutMioHerePage({super.key});
  @override
  State<AboutMioHerePage> createState() => _AboutMioHerePageState();
}

class _AboutMioHerePageState extends State<AboutMioHerePage> {
  late final version = PackageInfo.fromPlatform();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const LText("About MioHere")),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Image.asset(
              'assets/branding/miohere-app-icon.png',
              width: 64,
              height: 64,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LText(
                    "MioHere",
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  FutureBuilder<PackageInfo>(
                    future: version,
                    builder: (context, snapshot) => Text(
                      snapshot.hasData
                          ? tr(context, "Version {0} ({1})", [
                              snapshot.data!.version,
                              snapshot.data!.buildNumber,
                            ])
                          : tr(context, "Version information"),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        IslandCard(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    appCopyright,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                  ),
                  SizedBox(height: 8),
                  SelectableText(
                    tr(context, 'Business ID (Y-tunnus): {0}', [
                      companyBusinessId,
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
        const LText(
          "Radio channels, trusted institution broadcasts and offline maps.",
          style: TextStyle(height: 1.5),
        ),
        const SizedBox(height: 20),
        IslandCard(
          child: ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const LText("Licenses & notices"),
            subtitle: const LText(
              "Software, native libraries, fonts, icons and map data",
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const LicensesAndNoticesPage(),
              ),
            ),
          ),
        ),
        IslandCard(
          child: ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const LText('Privacy policy'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const PrivacyPage()),
            ),
          ),
        ),
        const LText(
          "Third-party components retain their own copyrights and license terms.",
          style: TextStyle(fontSize: 12, height: 1.5),
        ),
      ],
    ),
  );
}

class LicensesAndNoticesPage extends StatefulWidget {
  const LicensesAndNoticesPage({super.key, this.loader});
  final Future<List<ComponentLicense>> Function()? loader;
  @override
  State<LicensesAndNoticesPage> createState() => _LicensesAndNoticesPageState();
}

class _LicensesAndNoticesPageState extends State<LicensesAndNoticesPage> {
  late Future<List<ComponentLicense>> components;
  String query = '';
  @override
  void initState() {
    super.initState();
    components = (widget.loader ?? loadComponentLicenses)();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const LText("Licenses & notices")),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Semantics(
            label: tr(context, "Search components or licenses"),
            child: TextField(
              onChanged: (value) => setState(() => query = value),
              decoration: InputDecoration(
                labelText: tr(context, "Search components or licenses"),
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<ComponentLicense>>(
            future: components,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return IslandNoData(
                  title: tr(context, "Could not load notices"),
                  action: TextButton(
                    onPressed: () => setState(
                      () => components =
                          (widget.loader ?? loadComponentLicenses)(),
                    ),
                    child: const LText("Retry"),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(20),
                  child: IslandProgress(),
                );
              }
              final matches = snapshot.data!
                  .where((entry) => entry.matches(query))
                  .toList();
              final normalized = query.trim().toLowerCase();
              matches.sort((a, b) {
                final rank = (a.name.toLowerCase().contains(normalized) ? 0 : 1)
                    .compareTo(
                      b.name.toLowerCase().contains(normalized) ? 0 : 1,
                    );
                return rank != 0
                    ? rank
                    : a.name.toLowerCase().compareTo(b.name.toLowerCase());
              });
              if (matches.isEmpty) {
                return IslandNoData(
                  title: tr(context, "No matching components"),
                  icon: Icons.search,
                  description: tr(
                    context,
                    "Try a component name or a license such as MIT or AGPL.",
                  ),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                itemCount: matches.length,
                itemBuilder: (context, index) {
                  final entry = matches[index];
                  return IslandCard(
                    child: ListTile(
                      title: Text(
                        entry.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => LicenseTextPage(component: entry),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

class LicenseTextPage extends StatelessWidget {
  const LicenseTextPage({super.key, required this.component});
  final ComponentLicense component;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(component.name)),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: SelectionArea(
        child: Text(
          component.notices.join('\n\n────────────────\n\n'),
          style: const TextStyle(fontSize: 13, height: 1.55),
        ),
      ),
    ),
  );
}
