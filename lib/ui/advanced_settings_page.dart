import 'dart:async';
import 'package:flutter/material.dart';
import '../application/miohere.dart';
import '../application/user_error.dart';
import '../l10n/ui_strings.dart';
import '../platform/companion.dart';
import '../protocol/business_settings.dart';
import 'island_components.dart';

class AdvancedSettingsPage extends StatefulWidget {
  const AdvancedSettingsPage({
    super.key,
    required this.app,
    required this.radio,
    required this.onUpdate,
    required this.onRestart,
  });
  final MioHere app;
  final Companion radio;
  final Future<void> Function() onUpdate, onRestart;
  @override
  State<AdvancedSettingsPage> createState() => _AdvancedSettingsPageState();
}

class _AdvancedSettingsPageState extends State<AdvancedSettingsPage> {
  final form = GlobalKey<FormState>();
  final hops = TextEditingController(),
      rx = TextEditingController(),
      flood = TextEditingController(),
      direct = TextEditingController();
  int hashBytes = 1;
  String? target, error, notice;
  RadioBusinessSettings? loaded;
  RadioDiagnostics? diagnostics;
  int? sampledAt;
  bool busy = false, dirty = false;

  @override
  void initState() {
    super.initState();
    target = widget.radio.connectedId;
    widget.app.addListener(changed);
    unawaited(load());
  }

  @override
  void dispose() {
    widget.app.removeListener(changed);
    for (final controller in [hops, rx, flood, direct]) {
      controller.dispose();
    }
    super.dispose();
  }

  void changed() {
    if (!mounted) return;
    if (target != widget.radio.connectedId) {
      target = widget.radio.connectedId;
      loaded = null;
      diagnostics = null;
      sampledAt = null;
      dirty = false;
      unawaited(load());
    } else {
      setState(() {});
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      await action();
      if (mounted && notice != null) {
        islandNotify(context, tr(context, notice!));
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = userError(e));
        islandNotify(context, tr(context, error!), isError: true);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void show(RadioBusinessSettings value) {
    loaded = value;
    hops.text = '${value.floodMaxHops}';
    hashBytes = value.pathHashBytes;
    rx.text = '${value.rxDelayMilli / 1000}';
    flood.text = '${value.floodTxDelayMilli / 1000}';
    direct.text = '${value.directTxDelayMilli / 1000}';
    dirty = false;
  }

  Future<void> load() => run(() async {
    if (!widget.app.online || !widget.radio.supportsBusinessSettings) return;
    final current = target;
    final value = await widget.radio.readBusinessSettings();
    if (mounted && current == widget.radio.connectedId) {
      setState(() => show(value));
    }
  });
  double? number(String? value) =>
      double.tryParse((value ?? '').trim().replaceAll(',', '.'));
  Widget field(
    String label,
    String help,
    TextEditingController controller,
    double min,
    double max, {
    bool integer = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LText(label, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Semantics(
          label: tr(context, label),
          child: TextFormField(
            controller: controller,
            enabled: !busy && widget.radio.businessReady,
            keyboardType: TextInputType.numberWithOptions(decimal: !integer),
            onChanged: (_) => setState(() => dirty = true),
            validator: (text) {
              final value = number(text);
              if (value == null ||
                  !value.isFinite ||
                  value < min ||
                  value > max) {
                return tr(context, 'Use a value from {0} to {1}', [
                  min.toInt(),
                  max.toInt(),
                ]);
              }
              if (integer && value != value.roundToDouble()) {
                return tr(context, 'Use a whole number from {0} to {1}', [
                  min.toInt(),
                  max.toInt(),
                ]);
              }
              if (!integer &&
                  (value * 1000 - (value * 1000).round()).abs() > .000001) {
                return tr(context, 'Use at most three decimal places');
              }
              return null;
            },
          ),
        ),
        const SizedBox(height: 8),
        LText(help, style: const TextStyle(fontSize: 12, height: 1.5)),
      ],
    ),
  );

  Future<void> save() async {
    FocusScope.of(context).unfocus();
    if (!form.currentState!.validate()) return;
    final value = RadioBusinessSettings(
      floodMaxHops: number(hops.text)!.toInt(),
      pathHashBytes: hashBytes,
      rxDelayMilli: (number(rx.text)! * 1000).round(),
      floodTxDelayMilli: (number(flood.text)! * 1000).round(),
      directTxDelayMilli: (number(direct.text)! * 1000).round(),
    );
    await run(() async {
      final confirmed = await widget.radio.saveBusinessSettings(value);
      if (mounted) {
        setState(() {
          show(confirmed);
          notice = 'Settings saved and confirmed by the radio';
        });
      }
    });
  }

  Future<void> reset() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => IslandDialog(
        title: const LText('Restore standard business settings?'),
        content: const LText(
          'Restores forwarding and app timing defaults. Device identity, recovery credentials, tags and messages are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const LText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const LText('Restore'),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    await run(() async {
      final confirmed = await widget.radio.saveBusinessSettings(
        RadioBusinessSettings.defaults,
      );
      await widget.app.setAnnouncementSeconds(40);
      await widget.app.setRecentObservationSeconds(120);
      if (mounted) {
        setState(() {
          show(confirmed);
          notice = 'Settings saved and confirmed by the radio';
        });
      }
    });
  }

  Future<void> restart() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => IslandDialog(
        title: const LText('Restart radio?'),
        content: const LText(
          'The radio will restart and reconnect. Software restart keeps Bluetooth pairing and device authorization.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const LText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const LText('Restart'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    final action = widget.onRestart;
    Navigator.pop(context);
    await action();
  }

  Widget timing() => IslandCard(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          DropdownButtonFormField<int>(
            key: ValueKey(widget.app.announcementSeconds),
            initialValue: widget.app.announcementSeconds,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: tr(context, 'Interest announcement interval'),
            ),
            items: [
              for (final seconds in BusinessSettings.announcementChoices)
                DropdownMenuItem(
                  value: seconds,
                  child: LText('{0} seconds', args: [seconds]),
                ),
            ],
            onChanged: busy
                ? null
                : (value) {
                    if (value != null) {
                      run(() => widget.app.setAnnouncementSeconds(value));
                    }
                  },
          ),
          const SizedBox(height: 12),
          const LText(
            'Applies while discovery is on, including enabled heatmap contributions. Actual intervals vary slightly to reduce collisions.',
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            key: ValueKey(widget.app.recentObservationSeconds),
            initialValue: widget.app.recentObservationSeconds,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: tr(context, 'Recently heard window'),
            ),
            items: [
              for (final seconds in BusinessSettings.observationChoices)
                DropdownMenuItem(
                  value: seconds,
                  child: LText('{0} minutes', args: [seconds ~/ 60]),
                ),
            ],
            onChanged: busy
                ? null
                : (value) {
                    if (value != null) {
                      run(() => widget.app.setRecentObservationSeconds(value));
                    }
                  },
          ),
        ],
      ),
    ),
  );
  Widget metric(String label, Object value) =>
      ListTile(dense: true, title: LText(label), subtitle: Text('$value'));
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const LText('Advanced settings')),
    body: ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(20),
      children: [
        const LText(
          'Mesh forwarding and app behavior. Frequency, modulation, transmit power and duty limits stay fixed.',
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: IslandProgress(),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(tr(context, error!)),
          ),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(tr(context, notice!)),
          ),
        IslandSectionDivider(tr(context, 'Mesh forwarding')),
        if (!widget.app.online)
          IslandNoData(
            title: tr(context, 'Radio offline'),
            description: tr(
              context,
              'Connect your radio to read and change its forwarding settings.',
            ),
          )
        else if (!widget.radio.supportsBusinessSettings) ...[
          const LText('Update the radio firmware to configure mesh forwarding'),
          TextButton(
            onPressed: busy ? null : () => widget.onUpdate(),
            child: const LText('Check firmware update'),
          ),
        ] else if (loaded == null)
          OutlinedButton(
            onPressed: busy ? null : load,
            child: const LText('Read device settings'),
          )
        else ...[
          IslandCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    IslandTag(tr(context, 'Mesh forwarding enabled')),
                    const SizedBox(height: 16),
                    field(
                      'Maximum flood hops',
                      'Forward flooded packets up to this hop limit. Forwarding stays enabled.',
                      hops,
                      1,
                      64,
                      integer: true,
                    ),
                    DropdownButtonFormField<int>(
                      initialValue: hashBytes,
                      isExpanded: true,
                      key: ValueKey('path-hash-$hashBytes'),
                      decoration: InputDecoration(
                        labelText: tr(context, 'Path hash length'),
                      ),
                      items: [
                        for (final size in [1, 2, 3])
                          DropdownMenuItem(
                            value: size,
                            child: LText(
                              size == 1 ? '1 byte' : '{0} bytes',
                              args: [size],
                            ),
                          ),
                      ],
                      onChanged: busy || !widget.radio.businessReady
                          ? null
                          : (value) {
                              if (value != null) {
                                setState(() {
                                  hashBytes = value;
                                  dirty = true;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 10),
                    const LText(
                      'Longer routing addresses reduce collisions but use more packet space.',
                    ),
                    const SizedBox(height: 16),
                    field(
                      'Receive delay factor',
                      'Signal-based waiting before forwarding. Zero disables this extra wait.',
                      rx,
                      0,
                      20,
                    ),
                    field(
                      'Flood retransmit delay factor',
                      'Random forwarding delay relative to packet airtime. MeshCore default: 0.5.',
                      flood,
                      0,
                      2,
                    ),
                    field(
                      'Direct retransmit delay factor',
                      'Waiting for packets following a known route. MeshCore default: 0.2.',
                      direct,
                      0,
                      2,
                    ),
                    FilledButton(
                      onPressed: busy || !dirty || !widget.radio.businessReady
                          ? null
                          : save,
                      child: const LText('Save to radio'),
                    ),
                    const SizedBox(height: 18),
                    OutlinedButton(
                      onPressed: busy || !widget.radio.businessReady
                          ? null
                          : reset,
                      child: const LText('Restore standard business settings'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        IslandSectionDivider(tr(context, 'App timing')),
        timing(),
        IslandSectionDivider(tr(context, 'Device diagnostics')),
        OutlinedButton.icon(
          onPressed: busy || !widget.app.online
              ? null
              : () => run(() async {
                  final value = await widget.radio.readDiagnostics();
                  if (mounted) {
                    setState(() {
                      diagnostics = value;
                      sampledAt = DateTime.now().millisecondsSinceEpoch;
                    });
                  }
                }),
          icon: const Icon(Icons.refresh),
          label: const LText('Refresh diagnostics'),
        ),
        if (diagnostics case final d?)
          IslandCard(
            child: Column(
              children: [
                if (sampledAt != null)
                  ListTile(
                    subtitle: LText(
                      'Updated on this phone: {0}',
                      args: [formatPhoneTime(context, sampledAt!)],
                    ),
                  ),
                metric('Uptime in seconds', d.uptimeSeconds),
                metric('Queued transmissions', d.queueLength),
                metric('Packets received', d.received),
                metric('Packets sent', d.sent),
                metric(
                  'Flood packets sent / received',
                  '${d.floodSent} / ${d.floodReceived}',
                ),
                metric(
                  'Direct packets sent / received',
                  '${d.directSent} / ${d.directReceived}',
                ),
                metric('Receive errors', d.receiveErrors),
                metric(
                  'Transmit / receive airtime in seconds',
                  '${d.txAirSeconds} / ${d.rxAirSeconds}',
                ),
                metric('Noise floor in dBm', d.noiseFloor),
                if (d.received > 0) ...[
                  metric('Last RSSI in dBm', d.lastRssi),
                  metric('Last SNR in dB', d.lastSnr),
                ],
                if (d.errorFlags != 0)
                  const ListTile(
                    title: LText(
                      'The radio reports a hardware warning. Reconnect and check the device.',
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: busy || !widget.app.online
              ? null
              : () => run(() async {
                  await widget.radio.synchronizePhoneTime();
                  if (mounted) {
                    setState(
                      () => notice = 'Radio time synchronized with this phone',
                    );
                  }
                }),
          icon: const Icon(Icons.schedule),
          label: const LText('Sync phone time'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: busy || !widget.app.online ? null : restart,
          icon: const Icon(Icons.restart_alt),
          label: const LText('Restart radio'),
        ),
      ],
    ),
  );
}
