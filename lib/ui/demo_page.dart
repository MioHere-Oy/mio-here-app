import 'package:flutter/material.dart';
import '../application/demo_session.dart';
import '../l10n/ui_strings.dart';
import 'shell.dart';

class DemoPage extends StatefulWidget {
  const DemoPage({super.key});
  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  DemoSession? session;
  Object? error;
  @override
  void initState() {
    super.initState();
    DemoSession.create().then(
      (value) {
        if (!mounted) {
          value.dispose();
          return;
        }
        setState(() => session = value);
      },
      onError: (Object value) {
        if (mounted) setState(() => error = value);
      },
    );
  }

  @override
  void dispose() {
    session?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        // Paint the banner after Navigator so its modal semantics cannot hide it.
        verticalDirection: VerticalDirection.up,
        children: [
          Expanded(
            child: session == null
                ? Center(
                    child: error == null
                        ? const CircularProgressIndicator()
                        : const LText(
                            'Could not start demo mode. Exit and try again.',
                          ),
                  )
                : Navigator(
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => Shell(
                        app: session!.app,
                        radio: session!.radio,
                        directoryUrl: '',
                      ),
                    ),
                  ),
          ),
          Material(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LText(
                          'Demo mode',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        LText(
                          'Simulated messages and delivery. No radio transmission.',
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const LText('Exit demo'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
