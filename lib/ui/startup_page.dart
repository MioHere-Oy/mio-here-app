import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../l10n/ui_strings.dart';
import '../platform/legal.dart';
import 'theme.dart';

class StartupGate extends StatefulWidget {
  const StartupGate({
    super.key,
    required this.initialize,
    required this.builder,
  });
  final Future<void> Function() initialize;
  final WidgetBuilder builder;
  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  bool ready = false, initializing = false, failed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  Future<void> load() async {
    if (initializing) return;
    setState(() {
      initializing = true;
      failed = false;
    });
    try {
      await widget.initialize();
      if (mounted) setState(() => ready = true);
    } catch (error) {
      // Do not expose local records, exception codes or file contents.
      debugPrint('MioHere startup failed: ${error.runtimeType}');
      if (mounted) setState(() => failed = true);
    } finally {
      initializing = false;
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 240),
    child: ready
        ? KeyedSubtree(
            key: const ValueKey('miohere-ready'),
            child: widget.builder(context),
          )
        : StartupPage(
            key: const ValueKey('miohere-loading'),
            failed: failed,
            onRetry: load,
          ),
  );
}

class StartupPage extends StatelessWidget {
  const StartupPage({super.key, this.failed = false, this.onRetry});
  final bool failed;
  final VoidCallback? onRetry;
  Widget logo(BuildContext context, double width) => SvgPicture.asset(
    'assets/branding/miohere-logo.svg',
    width: width,
    height: width * 2 / 3,
    semanticsLabel: tr(context, 'MioHere logo'),
  );
  Widget details(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        'MioHere',
        style: Theme.of(context).textTheme.headlineLarge?.copyWith(
          fontWeight: FontWeight.w800,
          color: islandInk,
        ),
      ),
      const SizedBox(height: 24),
      if (!failed) ...[
        const SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 3, color: islandTeal),
        ),
        const SizedBox(height: 16),
        const LText('Loading MioHere…', textAlign: TextAlign.center),
      ] else ...[
        const LText(
          'MioHere could not finish loading. Please try again.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const LText('Try again'),
        ),
      ],
    ],
  );
  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context);
    final copyright = Text(
      appCopyright,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: islandCream,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: islandCream,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: islandCream,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth.clamp(0.0, 280.0).toDouble();
                if (constraints.maxHeight >= 600 &&
                    screen.textScaler.scale(16) <= 24) {
                  // Match the system splash's full-window icon center. Only the
                  // loading details appear below it; the logo does not jump upward.
                  final centerY =
                      (screen.size.height / 2 - screen.padding.top - 24)
                          .clamp(width / 3, constraints.maxHeight - width / 3)
                          .toDouble();
                  return Stack(
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: centerY - width / 3,
                        child: Center(child: logo(context, width)),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: centerY + width / 3 + 12,
                        child: details(context),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: copyright,
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              logo(context, width),
                              const SizedBox(height: 12),
                              details(context),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    copyright,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
