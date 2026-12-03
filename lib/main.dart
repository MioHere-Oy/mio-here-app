import 'platform/radio_lifecycle.dart';
import 'platform/background_radio_session.dart';
import 'l10n/ui_strings.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/material.dart';
import 'platform/preferences.dart';
import 'platform/legal.dart';

import 'application/miohere.dart';
import 'platform/companion.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/startup_page.dart';
import 'dart:async';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerBundledLicenses();
  runApp(const MioHereApplication());
}

class MioHereApplication extends StatefulWidget {
  const MioHereApplication({super.key});
  @override
  State<MioHereApplication> createState() => _MioHereApplicationState();
}

class _MioHereApplicationState extends State<MioHereApplication> {
  final store = Preferences();
  late final language = LanguageController(store);
  Companion? radio;
  MioHere? app;
  RadioLifecycle? lifecycle;
  @override
  void initState() {
    super.initState();
    language.addListener(refreshLanguage);
  }

  void refreshLanguage() {
    BackgroundRadioSession.language = language.value.languageCode;
    if (radio?.backgroundReception == true) {
      unawaited(
        radio!.refreshReceptionLanguage().catchError((Object error) {
          app?.report(error);
        }),
      );
    }
  }

  Future<void> initialize() async {
    final nextRadio = Companion();
    // Each retry gets a fresh model, so a partial load cannot duplicate history.
    final model = MioHere(nextRadio, store);
    try {
      await language.load();
      await model.load();
    } catch (_) {
      model.dispose();
      try {
        await nextRadio.disconnect();
      } catch (_) {}
      rethrow;
    }
    if (!mounted) {
      model.dispose();
      unawaited(nextRadio.disconnect());
      return;
    }
    radio = nextRadio;
    app = model;
    lifecycle = RadioLifecycle(nextRadio, onError: model.report);
    WidgetsBinding.instance.addObserver(lifecycle!);
    BackgroundRadioSession.channel.setMethodCallHandler((call) async {
      if (call.method == 'taskRemoved') {
        nextRadio.pauseReception();
        await nextRadio.disconnect();
      }
    });
  }

  @override
  void dispose() {
    language.removeListener(refreshLanguage);
    if (lifecycle != null) WidgetsBinding.instance.removeObserver(lifecycle!);
    BackgroundRadioSession.channel.setMethodCallHandler(null);
    app?.dispose();
    if (radio != null) unawaited(radio!.disconnect());
    language.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppLanguage(
    controller: language,
    child: ValueListenableBuilder<Locale>(
      valueListenable: language,
      builder: (_, locale, _) {
        BackgroundRadioSession.language = locale.languageCode;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'MioHere',
          theme: islandTheme(),
          locale: locale,
          supportedLocales: UiStrings.supported,
          localizationsDelegates: const [
            UiStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: StartupGate(
            initialize: initialize,
            builder: (_) => Shell(app: app!, radio: radio!),
          ),
        );
      },
    ),
  );
}
