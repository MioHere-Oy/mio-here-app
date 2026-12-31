import 'package:path_provider/path_provider.dart';
import '../platform/firmware_journal.dart';
import 'usb_recovery_page.dart';
import 'local_blacklist_page.dart';
import 'content_report_page.dart';
import 'messaging_rules.dart';
import 'message_bubble.dart';
import 'node_avatar_picker.dart';
import '../platform/content_report_server.dart';
import '../platform/message_notifications.dart';
import 'recovery_credentials_page.dart';
import 'device_details_sheet.dart';
import 'advanced_settings_page.dart';
import '../application/recovery_credentials.dart';
import '../platform/recovery_vault.dart';
import '../platform/device_recovery_server.dart';
import '../l10n/ui_strings.dart';
import 'institution_details.dart';
import 'bulletin_details.dart';
import '../platform/firmware_server.dart';
import '../application/user_error.dart';
import '../application/online_service.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:file_picker/file_picker.dart';

import '../application/miohere.dart';
import '../application/firmware_update.dart';
import '../domain/mesh.dart';
import '../domain/node_avatar.dart';
import '../platform/companion.dart';
import '../platform/background_radio_session.dart';
import '../platform/directory.dart';
import '../platform/firmware_transfer.dart';
import '../protocol/institutions.dart';
import '../protocol/wire.dart';
import '../protocol/node_identity.dart';
import '../protocol/issuance.dart';
import 'theme.dart';
import 'island_components.dart';
import 'animal_shapes.dart';
import 'firmware_update_dialog.dart';
import 'offline_map_page.dart';
import 'group_details.dart';
import 'private_messages.dart';
import 'legal_pages.dart';
import 'privacy_page.dart';
import 'demo_page.dart';
import '../platform/legal.dart';
import 'package:latlong2/latlong.dart';

class Shell extends StatefulWidget {
  const Shell({
    super.key,
    required this.app,
    required this.radio,
    this.directoryUrl,
    this.directoryFetcher,
    this.notifications,
  });
  final MioHere app;
  final Companion radio;
  final String? directoryUrl;
  final Future<String> Function(String)? directoryFetcher;
  final MessageNotifications? notifications;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static const _titles = ['Device', 'Tags', 'Chats', 'Feeds', 'Settings'];
  MioHere get app => widget.app;
  Companion get radio => widget.radio;
  int section = 0;
  bool busy = false;
  Future<void> Function()? retryOnline;
  bool scanStarted = false;
  List<Institution> candidates = [];
  String directorySource = '';
  bool directoryLoaded = false;
  bool directoryLoading = false;
  bool directoryUnavailable = false;

  Future<void> loadInstitutionDirectory() async {
    if (directoryLoading) return;
    final url =
        widget.directoryUrl ??
        const String.fromEnvironment('MIOHERE_DIRECTORY_URL');
    if (url.isEmpty) return;
    setState(() {
      directoryLoading = true;
      directoryUnavailable = false;
      directoryLoaded = true;
    });
    try {
      if (directorySource.isEmpty) {
        final cached = await app.store.getString('institution-directory-cache');
        if (cached != null) {
          try {
            final cache = jsonDecode(cached) as Map;
            if (cache['url'] != url || cache['source'] is! String) {
              throw const FormatException('Directory cache origin mismatch');
            }
            final entries = await Institution.importMaterial(
              cache['source'] as String,
            );
            if (mounted) {
              setState(() {
                candidates = entries;
                directorySource = url;
              });
            }
          } catch (_) {
            /* Invalid or expired cache is never displayed. */
          }
        }
      }
      final source = await (widget.directoryFetcher ?? fetchDirectory)(url);
      final entries = await Institution.importMaterial(source);
      await app.importFeedCategories(source, entries);
      await app.refreshKnownInstitutions(entries);
      await app.store.setString(
        'institution-directory-cache',
        jsonEncode({'url': url, 'source': source}),
      );
      if (mounted) {
        setState(() {
          candidates = entries;
          directorySource = url;
        });
      }
    } catch (_) {
      if (mounted) setState(() => directoryUnavailable = true);
    } finally {
      if (mounted) setState(() => directoryLoading = false);
    }
  }

  final feedSearch = TextEditingController();
  FeedScope feedScope = FeedScope.all;
  String? feedCategory;
  int feedLimit = 30;
  StreamSubscription<String>? alerts;
  StreamSubscription<IncomingAlert>? incomingAlerts;
  late final messageNotifications =
      widget.notifications ?? MessageNotifications();

  void openNotificationTarget(String target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (target == 'feeds') {
        setState(() => section = 3);
        if (!directoryLoaded) unawaited(loadInstitutionDirectory());
      } else if (target == 'settings-test') {
        setState(() => section = 4);
      } else if (target.startsWith('#miohere-tag-')) {
        unawaited(openTag(target.substring('#miohere-tag-'.length)));
      } else {
        final conversation = app.privateConversations
            .where((c) => c.id == target)
            .firstOrNull;
        if (conversation != null) {
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) =>
                  PrivateConversationPage(app: app, conversation: conversation),
            ),
          );
        }
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  final recoveryCredentials = RecoveryCredentials(PlatformRecoveryVault());
  FirmwareJournal? firmwareJournal;
  PendingFirmware? pendingFirmware;
  late final Future<void> pendingLoaded;
  bool startupConnecting = false;
  late final appVersionInfo = PackageInfo.fromPlatform();

  Future<void> connectLastSavedRadio() async {
    if (!mounted ||
        app.online ||
        busy ||
        pendingFirmware != null ||
        app.savedRadios.isEmpty) {
      return;
    }
    final id = app.savedRadios.containsKey(app.lastRadioId)
        ? app.lastRadioId!
        : app.savedRadios.keys.last;
    setState(() => startupConnecting = true);
    try {
      await run(() async {
        await radio.reconnectSaved(id);
        if (!mounted) {
          await radio.disconnect();
          return;
        }
        await finishConnection();
      });
    } finally {
      if (mounted) setState(() => startupConnecting = false);
    }
  }

  Future<void> loadPendingFirmware() async {
    if (app.isDemo) return;
    try {
      final journal = FirmwareJournal(
        await getApplicationSupportDirectory(),
        FirmwareServer().url,
      );
      final pending = await journal.load();
      if (mounted) {
        setState(() {
          firmwareJournal = journal;
          pendingFirmware = pending;
        });
      }
    } catch (error) {
      app.report(error);
    }
  }

  @override
  void initState() {
    super.initState();
    pendingLoaded = loadPendingFirmware();
    incomingAlerts = app.incomingAlerts.listen((alert) {
      if (mounted && !app.isDemo) {
        unawaited(
          messageNotifications
              .show(
                conversation: alert.conversation,
                body: localizeAlert(context, alert.text),
                unread:
                    app.unreadChats + app.unreadPrivate + app.unreadBulletins,
              )
              .catchError(app.report),
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(connectLastSavedRadio());
    });
    alerts = app.alerts.listen((text) {
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        islandNotify(context, localizeAlert(context, text));
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (app.isDemo) return;
    unawaited(
      messageNotifications
          .initialize(
            onOpen: openNotificationTarget,
            finnish: Localizations.localeOf(context).languageCode == 'fi',
          )
          .catchError(app.report),
    );
  }

  @override
  void dispose() {
    feedSearch.dispose();
    alerts?.cancel();
    incomingAlerts?.cancel();
    super.dispose();
  }

  Future<void> finishConnection() async {
    try {
      if (radio.businessReady) await app.setupRadio();
    } catch (_) {
      await radio.disconnect();
      rethrow;
    }
    if (radio.businessReady) await radio.startBusinessReception();
    if (radio.businessReady && !app.isDemo) {
      await messageNotifications.requestPermission();
    }
    final issuance = radio.issuance;
    if (radio.businessReady && issuance != null) {
      try {
        await recoveryCredentials.ensure(issuance, radio.enrollRecovery);
      } catch (error) {
        app.report(error);
      }
    }
    final id = radio.connectedId;
    if (id != null) {
      await app.rememberRadio(
        id,
        radio.name.isEmpty ? 'MioHere radio' : radio.name,
      );
    }
    try {
      await radio.readBattery();
    } catch (error) {
      if (!app.online) rethrow;
      app.report(error);
    }
  }

  Future<void> restoreIssuance() async {
    try {
      await _restoreIssuance();
    } catch (error) {
      app.report(error);
    }
  }

  Future<void> _restoreIssuance() async {
    final issuance = radio.issuance;
    if (issuance == null) return;
    final credential = await recoveryCredentials.find(issuance.hardwareUid);
    if (!mounted) return;
    if (credential == null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              RecoveryCredentialsPage(credentials: recoveryCredentials),
        ),
      );
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => IslandDialog(
        title: const LText('Restore device authorization?'),
        scrollable: true,
        content: const LText(
          'MioHere will contact the recovery service to restore the original issuance information for this radio. Keep Bluetooth connected. Phone history is not restored.',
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
      final service = configuredRecoveryService();
      final request = await radio.requestDeviceRecovery();
      final bundle = await service.restore(credential, request);
      await radio.restoreDeviceIssuance(request, bundle);
      await finishConnection();
      if (mounted) islandNotify(context, 'Device authorization restored');
    });
  }

  Future<void> pairRadioAgain(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => IslandDialog(
        title: const LText("Pair radio again"),
        content: const LText(
          "Press RST on the radio, then tap Pair. This renews Bluetooth pairing without changing your Node ID, tags or message history.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const LText("Cancel"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const LText("Pair"),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await run(() async {
        await radio.pairAgain(id);
        await finishConnection();
      });
    }
  }

  Future<void> unpairRadio(String id) async {
    final remote = app.online && radio.connectedId == id;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => IslandDialog(
        title: const LText("Unpair radio?"),
        content: Text(
          remote
              ? tr(
                  context,
                  "Remove the Bluetooth binding from this radio and phone? The radio will accept a new pairing. Node ID, tags and message history are kept.",
                )
              : tr(
                  context,
                  "The radio is offline. Remove this phone’s binding and saved radio entry? Press RST on the radio before pairing it again. Tags and message history are kept.",
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const LText("Cancel"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const LText("Unpair"),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await run(() async {
      final phoneRemoved = await radio.unpairRadio(id, clearOnRadio: remote);
      await app.forgetRadio(id);
      showFeedback(
        phoneRemoved
            ? (remote
                  ? 'Radio and phone unpaired. The radio is ready for a new pairing.'
                  : 'Phone pairing removed. Press RST on the radio before pairing again.')
            : "Radio removed from MioHere. Remove its phone record in system Bluetooth settings.",
      );
    });
  }

  Future<void> updateFirmware() async {
    if (app.isDemo) {
      showFeedback(
        'Firmware installation needs a real radio. Exit demo mode to update your radio.',
      );
      return;
    }
    final language = Localizations.localeOf(context).languageCode;
    await pendingLoaded;
    if (pendingFirmware case final pending?) {
      await showFirmwareUpdate(pending, recovering: true);
      return;
    }
    final target = radio.updateTarget;
    if (target == null) throw StateError('Connect a radio first');
    final server = FirmwareServer();
    final release = await server.check(
      target.hardware,
      radio.firmware,
      language: language,
    );
    if (release == null) {
      showFeedback("Your radio firmware is up to date.");
      return;
    }
    final image = await server.download(release, target.hardware);
    if (radio.updateTarget != target) {
      throw StateError('Radio changed while downloading firmware');
    }
    await showFirmwareUpdate(PendingFirmware(target, release, image));
  }

  Future<void> showFirmwareUpdate(
    PendingFirmware pending, {
    bool recovering = false,
  }) async {
    final target = pending.target,
        release = pending.release,
        image = pending.image;
    final server = FirmwareServer();
    firmwareJournal ??= FirmwareJournal(
      await getApplicationSupportDirectory(),
      server.url,
    );
    final update = FirmwareUpdate(
      radio,
      NordicFirmwareTransfer(),
      image,
      target,
      recovering: recovering,
      beforeStart: () async {
        await firmwareJournal!.save(pending);
        if (mounted) setState(() => pendingFirmware = pending);
      },
      afterReconnect: () async {
        await finishConnection();
        await firmwareJournal!.clear();
        if (mounted) setState(() => pendingFirmware = null);
      },
    );
    try {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => FirmwareUpdateDialog(
          update: update,
          fromServer: true,
          releaseNotes: release.notes,
          onUsbRecovery: release.recovery == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => UsbRecoveryPage(
                      server: server,
                      release: release,
                      image: image,
                      onReconnect: update.phase == UpdatePhase.ready
                          ? null
                          : update.reconnect,
                    ),
                  ),
                ),
        ),
      );
    } finally {
      update.dispose();
    }
  }

  void showFeedback(String message) {
    if (!mounted) return;
    islandNotify(context, tr(context, message));
  }

  Future<void> run(Future<void> Function() operation) async {
    if (busy) return;
    app.notice = null;
    retryOnline = null;
    setState(() => busy = true);
    try {
      await operation();
    } catch (error) {
      if (error is OnlineServiceException) retryOnline = operation;
      app.report(error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> enter(
    String title,
    String field,
    String action,
    Future<void> Function(String) save, {
    String initial = '',
    int lines = 1,
  }) async {
    var draft = initial;
    var saving = false;
    String? error;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          Future<void> submit() async {
            if (saving) return;
            update(() {
              saving = true;
              error = null;
            });
            try {
              await save(draft.trim());
              if (context.mounted) Navigator.pop(context);
            } catch (exception) {
              if (context.mounted) {
                update(() {
                  error = userError(exception);
                  saving = false;
                });
              }
            }
          }

          return PopScope(
            canPop: !saving,
            child: IslandDialog(
              scrollable: true,
              title: Text(title),
              content: TextFormField(
                initialValue: initial,
                autofocus: true,
                readOnly: saving,
                maxLines: lines,
                decoration: InputDecoration(
                  labelText: field,
                  errorText: error == null ? null : tr(context, error!),
                  errorMaxLines: 4,
                ),
                onChanged: (value) {
                  draft = value;
                  if (error != null) update(() => error = null);
                },
                onFieldSubmitted: lines == 1 ? (_) => submit() : null,
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(context),
                  child: const LText("Cancel"),
                ),
                FilledButton(
                  onPressed: saving ? null : submit,
                  child: Text(saving ? tr(context, "Working…") : action),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget intro(String heading, String detail) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipPath(
          clipper: const AnimalRibbon(),
          child: Container(
            color: islandContent,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            child: Text(
              heading,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w900,
                letterSpacing: -1,
              ),
            ),
          ),
        ),
        const SizedBox(height: 7),
        Text(detail, style: const TextStyle(fontSize: 13, height: 1.4)),
      ],
    ),
  );

  Widget card(Widget child) => IslandCard(child: child);

  Widget landscape(IconData icon, String title, String subtitle, Color color) =>
      IslandCard(
        pattern: true,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IslandIcon(
                icon == Icons.wifi_tethering_rounded
                    ? 'Bluetooth'
                    : icon == Icons.tag
                    ? 'Tag'
                    : icon == Icons.forum_outlined
                    ? 'RadioTower'
                    : 'Bell',
                size: 44,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      style: const TextStyle(fontSize: 13, height: 1.45),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: LText(
            "MioHere",
            style: TextStyle(
              fontWeight: FontWeight.w900,
              letterSpacing: -1.3,
              fontSize: 30,
            ),
          ),
        ),
        actions: [
          if (section == 3)
            PopupMenuButton<String>(
              tooltip: tr(context, 'Add subscriptions'),
              icon: const Icon(Icons.add),
              enabled: !busy,
              onSelected: (choice) {
                if (choice == 'paste') {
                  unawaited(pasteSubscription());
                } else {
                  unawaited(importSubscriptionFile());
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'paste',
                  child: LText('Paste subscription material'),
                ),
                PopupMenuItem(
                  value: 'file',
                  child: LText('Import subscription file'),
                ),
              ],
            ),
          IconButton(
            tooltip: tr(context, "Tag heatmap"),
            icon: const Icon(Icons.map_outlined),
            onPressed: busy
                ? null
                : () {
                    final position = radio.coordinates;
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => OfflineMapPage(
                          app: app,
                          radioPosition:
                              position == null ||
                                  (position.latitude == 0 &&
                                      position.longitude == 0)
                              ? null
                              : LatLng(position.latitude, position.longitude),
                        ),
                      ),
                    );
                  },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 21),
            child: Tooltip(
              message: app.online
                  ? tr(context, "Radio connected")
                  : tr(context, "Radio offline"),
              child:
                  MediaQuery.sizeOf(context).width < 480 ||
                      MediaQuery.textScalerOf(context).scale(14) > 20
                  ? Semantics(
                      label: tr(
                        context,
                        app.online ? 'Radio connected' : 'Radio offline',
                      ),
                      child: Icon(
                        app.online
                            ? Icons.bluetooth_connected
                            : Icons.bluetooth_disabled,
                      ),
                    )
                  : IslandTag(
                      app.online
                          ? tr(context, "Radio connected")
                          : tr(context, "Radio offline"),
                      active: app.online,
                      icon: app.online
                          ? Icons.bluetooth_connected
                          : Icons.bluetooth_disabled,
                    ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 690),
            child: Column(
              children: [
                if (busy)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 6, 20, 10),
                    child: IslandProgress(),
                  ),
                if (app.notice != null)
                  MaterialBanner(
                    content: Text(tr(context, app.notice!)),
                    actions: [
                      if (retryOnline != null)
                        TextButton(
                          onPressed: busy ? null : () => run(retryOnline!),
                          child: const LText('Retry'),
                        ),
                      TextButton(
                        onPressed: () => setState(() {
                          app.notice = null;
                          retryOnline = null;
                        }),
                        child: const LText("Dismiss"),
                      ),
                    ],
                  ),
                Expanded(
                  child: ListView(
                    key: ValueKey(section),
                    padding: const EdgeInsets.fromLTRB(20, 2, 20, 24),
                    children: switch (section) {
                      0 => device(),
                      1 => tags(),
                      2 => [PrivateInbox(app: app)],
                      3 => institutions(),
                      _ => settings(),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: IslandTabs(
        selected: section,
        labels: _titles.map((label) => tr(context, label)).toList(),
        unread: {
          1: app.unreadChats,
          2: app.unreadPrivate,
          3: app.unreadBulletins,
        },
        icons: const [
          Icons.bluetooth,
          Icons.tag,
          Icons.chat_bubble_outline,
          Icons.campaign_outlined,
          Icons.settings_outlined,
        ],
        onChanged: (index) {
          setState(() => section = index);
          if (index == 3 && !directoryLoaded) {
            unawaited(loadInstitutionDirectory());
          }
        },
      ),
    ),
  );

  Future<void> showDeviceDetails() async {
    final key = radio.publicKey;
    final name = connectedRadioName(
      radio.name.isEmpty ? 'MioHere radio' : radio.name,
      key,
    );
    final hardware = radio.hardware;
    final firmware = radio.firmware;
    final publicKey = key == null ? null : hex(key);
    final deviceId = radio.connectedId;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => DeviceDetailsSheet(
        name: name,
        hardware: hardware,
        firmware: firmware,
        publicKey: publicKey,
        onRefresh: deviceId != null && radio.supportsPrivateTags
            ? () {
                Navigator.pop(sheetContext);
                unawaited(restoreIssuance());
              }
            : null,
        onUnpair: deviceId == null
            ? null
            : () {
                Navigator.pop(sheetContext);
                unawaited(unpairRadio(deviceId));
              },
      ),
    );
  }

  Widget connectedRadioArtwork() {
    final t9 =
        radio.hardware == 'MioHere T9' ||
        radio.hardware == 'MioHere T9 Keyboard';
    if (!t9 && radio.hardware != 'MioHere Card') {
      return const Icon(Icons.radio_rounded, size: 72);
    }
    return Image.asset(
      t9
          ? 'assets/branding/miohere-t9-cartoon-v1.png'
          : 'assets/branding/miohere-card-cartoon-v2.png',
      key: ValueKey(
        t9 ? 'connected-t9-illustration' : 'connected-card-illustration',
      ),
      fit: BoxFit.contain,
      semanticLabel: t9
          ? tr(context, 'MioHere T9 illustration')
          : tr(context, 'MioHere Card illustration'),
    );
  }

  Future<void> openHandheldReport() async {
    final message = await radio.readSelectedReport();
    if (!mounted) return;
    if (message == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: LText(
            'Allow the selected message on your T9, then try again within 60 seconds.',
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ContentReportPage(
          node: message.node,
          text: message.text,
          receivedAt: message.receivedAt,
        ),
      ),
    );
  }

  List<Widget> device() => [
    intro(
      tr(context, "Your device"),
      tr(context, "Connect and manage your MioHere radio."),
    ),
    if (pendingFirmware case final pending?)
      card(
        ListTile(
          leading: const Icon(Icons.system_update_alt),
          title: const LText('Check previous firmware update'),
          subtitle: Text(
            '${pending.image.hardware} · ${pending.image.version}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => run(() => showFirmwareUpdate(pending, recovering: true)),
        ),
      ),
    if (!app.online)
      landscape(
        Icons.wifi_tethering_rounded,
        tr(
          context,
          startupConnecting
              ? 'Connecting to your saved radio…'
              : app.savedRadios.isEmpty
              ? 'Connect your radio'
              : 'Reconnect your radio',
        ),
        tr(
          context,
          startupConnecting
              ? 'Trying your last used radio. Keep it powered on and nearby.'
              : app.savedRadios.isEmpty
              ? 'Scan and select your radio. For a new pairing, press RST first, then confirm pairing on your phone if requested. No pairing code is needed.'
              : 'Select a saved radio, or scan for nearby radios.',
        ),
        const Color(0xffdcece1),
      ),
    if (app.online) ...[
      if (!radio.businessReady)
        card(
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LText(
                  radio.supportsPrivateTags
                      ? 'Device authorization required'
                      : 'Firmware update required',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                LText(
                  radio.supportsPrivateTags
                      ? 'This radio needs valid issuance information before it can use Tag channels. A repeating double flash indicates missing or invalid material.'
                      : 'Update this radio to protect Tag information over the air.',
                ),
                if (radio.supportsPrivateTags)
                  TextButton.icon(
                    onPressed: busy ? null : restoreIssuance,
                    icon: const Icon(Icons.key_outlined),
                    label: const LText('Restore device authorization'),
                  ),
              ],
            ),
          ),
        ),
      card(
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SizedBox(
                height: 172,
                width: double.infinity,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: busy ? null : showDeviceDetails,
                  child: connectedRadioArtwork(),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.bluetooth_connected),
              onTap: busy ? null : showDeviceDetails,
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      connectedRadioName(
                        radio.name.isEmpty
                            ? tr(context, "MioHere radio")
                            : radio.name,
                        radio.publicKey,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 18),
                ],
              ),
              subtitle: Text(
                [
                  if (radio.hardware.isNotEmpty && radio.hardware != radio.name)
                    radio.hardware,
                  if (radio.firmware.isNotEmpty)
                    tr(context, 'Firmware {0}', [radio.firmware]),
                ].join(' · '),
              ),
              trailing: TextButton(
                onPressed: busy ? null : () => run(radio.disconnect),
                child: const LText("Disconnect"),
              ),
            ),
          ],
        ),
      ),
      card(
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.battery_std_outlined, size: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LText(
                      "Battery",
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      radio.batteryPercent == null
                          ? tr(context, "Unavailable")
                          : tr(context, "{0}%", [radio.batteryPercent]),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      radio.batteryPercent == null
                          ? tr(context, "No usable battery reading")
                          : tr(context, "{0} V · Estimated", [
                              formatDecimal(
                                context,
                                radio.batteryMillivolts! / 1000,
                                2,
                              ),
                            ]),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: busy ? null : () => run(radio.readBattery),
                tooltip: tr(context, "Refresh battery"),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
      ),
      if (radio.loRaSettings case final settings?)
        card(
          ListTile(
            leading: const Icon(Icons.settings_input_antenna_outlined),
            title: const LText("LoRa settings"),
            subtitle: LText(
              "{0} MHz · {1} kHz · SF{2} · CR 4/{3} · {4} dBm",
              args: [
                formatDecimal(context, settings.frequencyKHz / 1000, 3),
                formatDecimal(context, settings.bandwidthHz / 1000, 1),
                settings.spreadingFactor,
                settings.codingRate,
                settings.txPowerDbm,
              ],
            ),
          ),
        ),
      if (!app.isDemo &&
          radio.supportsHandheldReports &&
          configuredContentReports.configured)
        card(
          ListTile(
            leading: const Icon(Icons.flag_outlined),
            title: const LText('Review a T9 report'),
            subtitle: const LText(
              'On a received Tag message, press * then # and allow one transfer. Tap here to review before submitting.',
            ),
            onTap: busy ? null : () => run(openHandheldReport),
          ),
        ),
      if (Platform.isAndroid || Platform.isIOS) ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: busy ? null : () => run(updateFirmware),
          icon: const Icon(Icons.system_update_alt),
          label: const LText("Check firmware update"),
        ),
        if (app.isDemo)
          const LText(
            'Firmware installation needs a real radio. Exit demo mode to update your radio.',
          )
        else
          const LText(
            'Checking and downloading updates needs internet. An already downloaded update can be installed offline.',
          ),
      ],
    ] else ...[
      if (app.savedRadios.isNotEmpty)
        IslandSectionDivider(tr(context, 'Saved radios')),
      for (final radioEntry in app.savedRadios.entries)
        card(
          ListTile(
            leading: const Icon(Icons.bluetooth),
            title: Text(radioEntry.value),
            subtitle: const LText("Saved radio · Tap to reconnect"),
            onTap: busy
                ? null
                : () => run(() async {
                    await radio.reconnect(radioEntry.key);
                    await finishConnection();
                  }),
            trailing: PopupMenuButton<String>(
              enabled: !busy,
              tooltip: tr(context, "Radio actions"),
              onSelected: (action) {
                if (action == 'pair') {
                  unawaited(pairRadioAgain(radioEntry.key));
                } else if (action == 'unpair') {
                  unawaited(unpairRadio(radioEntry.key));
                } else {
                  unawaited(run(() => app.forgetRadio(radioEntry.key)));
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'pair', child: LText("Pair again")),
                PopupMenuItem(value: 'unpair', child: LText("Unpair radio")),
                PopupMenuItem(
                  value: 'forget',
                  child: LText("Forget saved radio"),
                ),
              ],
            ),
          ),
        ),
      if (!app.isDemo)
        StreamBuilder<bool>(
          stream: radio.scanning,
          builder: (context, scanState) {
            final scanning = scanState.data == true;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  // The Animal Island button paints a raised lower edge. Keep
                  // scan results clear of that edge, including while it animates.
                  padding: const EdgeInsets.only(top: 4, bottom: 18),
                  child: FilledButton.icon(
                    onPressed: busy || scanning
                        ? null
                        : () => run(() async {
                            await radio.scan();
                            if (mounted) setState(() => scanStarted = true);
                          }),
                    icon: const IslandIcon('Search', size: 24),
                    label: Text(
                      scanning
                          ? tr(context, "Scanning…")
                          : tr(context, "Scan for radios"),
                    ),
                  ),
                ),
                StreamBuilder(
                  stream: radio.scans,
                  builder: (context, snapshot) {
                    final results = snapshot.data ?? [];
                    if (results.isEmpty) {
                      if (scanning) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            IslandSectionDivider(tr(context, 'Nearby radios')),
                            const IslandRadioSkeleton(),
                          ],
                        );
                      }
                      return scanStarted && !scanning && !busy
                          ? IslandNoData(
                              title: tr(context, "No radios found"),
                              description: tr(
                                context,
                                "Turn on your radio and scan again.",
                              ),
                              icon: Icons.search,
                            )
                          : const SizedBox.shrink();
                    }
                    return Column(
                      children: [
                        IslandSectionDivider(
                          tr(context, 'Nearby radios'),
                          count: results.length,
                        ),
                        for (final result in results)
                          card(
                            Semantics(
                              container: true,
                              child: ListTile(
                                leading: const Icon(Icons.bluetooth_searching),
                                title: Text(
                                  result.advertisementData.advName.isEmpty
                                      ? tr(context, "MioHere radio")
                                      : result.advertisementData.advName,
                                ),
                                subtitle: LText(
                                  'Connect to identify this radio',
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: busy
                                    ? null
                                    : () => run(() async {
                                        await radio.connect(result.device);
                                        await finishConnection();
                                      }),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            );
          },
        ),
      IslandCollapse(
        title: tr(context, 'Bluetooth pairing help'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: LText(
              app.savedRadios.isEmpty
                  ? 'Scan and select your radio. For a new pairing, press RST first, then confirm pairing on your phone if requested. No pairing code is needed.'
                  : 'Tap your saved radio to reconnect. Bluetooth pairing is kept when MioHere pauses or disconnects.',
            ),
          ),
        ],
      ),
    ],
  ];

  Future<void> openTag(String tag) async {
    if (!app.joined.contains(tag) &&
        !app.exited.contains(tag) &&
        radio.businessReady) {
      await run(() => app.allowTag(tag));
      if (!mounted) return;
    }
    openChat(tagChannel(tag), '#$tag', (text) => app.sendTag(tag, text));
  }

  void showTagSettings(String tag) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => GroupDetailsPage(app: app, tag: tag),
    ),
  );

  List<Widget> tags() {
    final entries = {...app.tags, ...app.joined, ...app.exited}.toList();
    return [
      intro(
        tr(context, 'Your tags'),
        tr(
          context,
          'Open a Tag channel to read messages. Broadcasting your interests is optional.',
        ),
      ),
      FilledButton.icon(
        onPressed: busy
            ? null
            : () => enter(
                tr(context, 'Add a tag'),
                tr(context, 'e.g. hiking'),
                tr(context, 'Add'),
                app.addTag,
              ),
        icon: const Icon(Icons.add),
        label: const LText('Add tag'),
      ),
      const SizedBox(height: 18),
      IslandCollapse(
        title: tr(
          context,
          app.discovering ? 'Discovery is on' : 'Interest discovery',
        ),
        initiallyExpanded: app.discovering,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LText(
                  'Choose up to four public interests. Shared tags bring you together.',
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed:
                      !radio.businessReady ||
                          busy ||
                          (!app.discovering && app.selectedTags.isEmpty)
                      ? null
                      : () => run(() async {
                          if (!app.discovering &&
                              !await ensureMessagingRules(context, app.store)) {
                            return;
                          }
                          await app.toggleDiscovery();
                        }),
                  icon: Icon(
                    app.discovering ? Icons.stop_circle_outlined : Icons.radar,
                  ),
                  label: LText(
                    app.discovering ? 'Stop discovery' : 'Start discovery',
                  ),
                ),
                const SizedBox(height: 12),
                LText(
                  app.online
                      ? 'Select public tags in Channel settings.'
                      : 'Connect your radio to start discovery.',
                ),
              ],
            ),
          ),
        ],
      ),
      if (entries.isEmpty)
        IslandNoData(
          title: tr(context, 'Your tags will appear here.'),
          description: tr(
            context,
            'Add an interest to listen to its channel. Broadcasting your interests is optional.',
          ),
          icon: Icons.tag,
        ),
      if (entries.isNotEmpty)
        IslandSectionDivider(
          tr(context, 'Tag channels'),
          count: entries.length,
        ),
      for (final tag in entries)
        card(
          ListTile(
            leading: IslandUnreadBadge(
              count: app.unreadCount(tagChannel(tag)),
              child: const IslandIcon('Tag', size: 28),
            ),
            title: Text(tag),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LText('Recently heard: {0}', args: [app.heardPeerCount(tag)]),
                if (app.exited.contains(tag))
                  const LText('Not listening · Open history')
                else if (app.visibleChat(tagChannel(tag)).lastOrNull
                    case final entry?)
                  Text(
                    entry.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
            onTap: busy ? null : () => openTag(tag),
            trailing: PopupMenuButton<String>(
              enabled: !busy,
              tooltip: tr(context, 'Manage {0}', [tag]),
              onSelected: (action) {
                switch (action) {
                  case 'settings':
                    showTagSettings(tag);
                  case 'edit':
                    unawaited(
                      enter(
                        tr(context, 'Edit tag'),
                        tr(context, 'Tag'),
                        tr(context, 'Save'),
                        (value) => app.editTag(tag, value),
                        initial: tag,
                      ),
                    );
                  case 'remove':
                    unawaited(run(() => app.removeTag(tag)));
                  case 'allow':
                    unawaited(run(() => app.allowTag(tag)));
                  case 'stop':
                    unawaited(run(() => app.leaveTag(tag)));
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'settings',
                  child: LText('Channel settings'),
                ),
                if (app.joined.contains(tag))
                  PopupMenuItem(
                    value: 'stop',
                    child: LText('Stop listening to #{0}', args: [tag]),
                  ),
                if (!app.joined.contains(tag) && radio.businessReady)
                  const PopupMenuItem(
                    value: 'allow',
                    child: LText('Listen to channel'),
                  ),
                if (app.tags.contains(tag)) ...[
                  const PopupMenuItem(value: 'edit', child: LText('Edit')),
                  const PopupMenuItem(value: 'remove', child: LText('Remove')),
                ],
              ],
            ),
          ),
        ),
    ];
  }

  void openChat(
    String conversation,
    String title,
    Future<void> Function(String)? send,
  ) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _Conversation(
        app: app,
        radio: radio,
        id: conversation,
        title: title,
        send: send,
      ),
    ),
  );

  Future<void> pasteSubscription() => enter(
    tr(context, 'Import subscription'),
    tr(context, 'Signed JSON or public key'),
    tr(context, 'Review'),
    (value) async {
      final entries = await Institution.importMaterial(value);
      if (mounted) {
        setState(() {
          candidates = entries;
          directorySource = 'Pasted subscription material';
        });
      }
    },
    lines: 6,
  );

  Future<void> importSubscriptionFile() => run(() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['miohere-subscription', 'json', 'pub'],
      allowMultiple: false,
    );
    if (result == null) return;
    final file = result.files.single;
    if (file.path == null || file.size > 256 * 1024) {
      throw const FormatException('Subscription file must fit 256 KiB');
    }
    final source = File(file.path!);
    if (await source.length() > 256 * 1024) {
      throw const FormatException('Subscription file exceeds 256 KiB');
    }
    final entries = await Institution.importMaterial(
      await source.readAsString(),
    );
    if (mounted) {
      setState(() {
        candidates = entries;
        directorySource = 'Local file: ${file.name}';
      });
    }
  });

  void showInstitution(Institution institution) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InstitutionDetailsPage(
          app: app,
          institution: institution,
          review: reviewTrust,
        ),
      ),
    );
  }

  Future<void> reviewTrust(Institution candidate) async {
    if (candidate.identity.proof == IdentityProof.bareKey) {
      var accepted = false;
      await enter(
        tr(context, "Label imported public key"),
        tr(context, "Local label · not a verified institution name"),
        tr(context, "Continue"),
        (value) async {
          candidate = candidate.withLocalName(value);
          accepted = true;
        },
        initial: candidate.name,
      );
      if (!accepted || !mounted) return;
    }
    final previous = app.trusted[candidate.id];
    final changed = previous != null && previous.root != candidate.root;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => IslandDialog(
        title: Text(
          changed
              ? tr(context, "Replace institution key?")
              : tr(context, "Review subscription"),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(candidate.name),
              if (candidate.description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  candidate.description,
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 8),
              Text(
                tr(context, candidate.identity.label),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (candidate.identity.website.isNotEmpty)
                Text(candidate.identity.website),
              if (candidate.identity.proof != IdentityProof.unverified &&
                  candidate.identity.proof != IdentityProof.bareKey)
                LText(
                  "Identity valid until {0}",
                  args: [
                    formatPhoneDate(context, candidate.identity.end * 1000),
                  ],
                ),
              if (candidate.identity.proof == IdentityProof.miohere)
                LText(
                  "MioHere certification valid until {0}",
                  args: [
                    formatPhoneDate(
                      context,
                      candidate.identity.issuerEnd * 1000,
                    ),
                  ],
                ),
              if (candidate.identity.proof != IdentityProof.miohere)
                const LText(
                  "The displayed name has not been verified by MioHere. Confirm the key using an independent source.",
                ),
              Text(
                directorySource.startsWith('Local file: ')
                    ? tr(context, 'Local file: {0}', [
                        directorySource.substring(12),
                      ])
                    : tr(context, directorySource),
              ),
              const SizedBox(height: 12),
              const LText(
                "Compare this Ed25519 root key to the key published by the institution.",
              ),
              const SizedBox(height: 10),
              SelectableText(
                candidate.root,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              const SizedBox(height: 10),
              const LText("SHA-256 fingerprint"),
              SelectableText(
                hex(digestPrefix(fromHex(candidate.root, 32), 32)),
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              if (changed)
                const LText("Replacing the key clears your subscription."),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const LText("Cancel"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              changed
                  ? tr(context, "Replace and subscribe")
                  : tr(context, "Subscribe"),
            ),
          ),
        ],
      ),
    );
    if (approved == true && mounted) await run(() => app.subscribe(candidate));
  }

  bool matchesFeed(Institution entry) => app.matchesFeed(
    entry,
    query: feedSearch.text,
    category: feedCategory,
    scope: feedScope,
  );
  List<Institution> get matchingCandidates =>
      candidates.where(matchesFeed).toList();
  List<Institution> get matchingTrusted =>
      app.trusted.values.where(matchesFeed).toList();
  List<Bulletin> get matchingBulletins => app.bulletins
      .where(
        (item) => app.matchesBulletin(
          item,
          query: feedSearch.text,
          category: feedCategory,
          scope: feedScope,
        ),
      )
      .toList();
  List<String> get feedCategoryChoices => ({
    for (final entry in [...candidates, ...app.trusted.values])
      app.feedCategory(entry.id),
    ?feedCategory,
  }.toList()..sort());

  List<Widget> categorySections(
    List<Institution> entries, {
    required bool directory,
  }) {
    final groups = <String, List<Institution>>{};
    for (final entry in entries) {
      (groups[app.feedCategory(entry.id)] ??= []).add(entry);
    }
    final categories = groups.keys.toList()..sort();
    return [
      for (final category in categories)
        IslandCollapse(
          key: PageStorageKey(
            'feeds-${directory ? 'directory' : 'saved'}-$category-${feedSearch.text.isEmpty ? 'browse' : feedSearch.text.trim().toLowerCase()}-${feedScope.name}',
          ),
          title: tr(context, "{0} ({1})", [
            displayCategory(context, category),
            groups[category]!.length,
          ]),
          unread: directory
              ? 0
              : app.bulletins
                    .where(
                      (item) =>
                          groups[category]!.any(
                            (entry) =>
                                entry.id == item.institution &&
                                entry.root == item.root,
                          ) &&
                          app.followed.contains(item.institution) &&
                          app.bulletinUnread(item),
                    )
                    .length,
          initiallyExpanded:
              feedSearch.text.isNotEmpty ||
              feedCategory != null ||
              (categories.length == 1 && entries.length <= 8),
          children: [
            for (final entry
                in (groups[category]!..sort(
                      (a, b) =>
                          a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                    ))
                    .take(feedLimit))
              directory ? candidateCard(entry) : savedInstitutionCard(entry),
            if (groups[category]!.length > feedLimit)
              TextButton(
                onPressed: () => setState(() => feedLimit += 30),
                child: const LText("Show more channels"),
              ),
          ],
        ),
    ];
  }

  Widget candidateCard(Institution candidate) => card(
    ListTile(
      onTap: () => showInstitution(candidate),
      title: Text(candidate.name),
      subtitle: Text(
        candidate.description.isEmpty
            ? tr(context, "{0} · Introduction not provided", [
                tr(context, candidate.identity.label),
              ])
            : candidate.description,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: TextButton(
        onPressed: busy ? null : () => showInstitution(candidate),
        child: const LText("Introduction"),
      ),
    ),
  );

  Widget savedInstitutionCard(Institution institution) => card(
    ListTile(
      leading: Icon(
        institution.identity.label == 'MioHere verified'
            ? Icons.verified_user
            : Icons.key_outlined,
      ),
      onTap: () => showInstitution(institution),
      title: Text(institution.name),
      subtitle: LText(
        "{0}\n{1}",
        args: [
          tr(context, institution.identity.label),
          app.followed.contains(institution.id)
              ? tr(context, "Subscribed")
              : tr(context, "Not subscribed"),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: busy
                ? null
                : () => run(
                    () => app.follow(
                      institution.id,
                      !app.followed.contains(institution.id),
                    ),
                  ),
            icon: Icon(
              app.followed.contains(institution.id)
                  ? Icons.bookmark
                  : Icons.bookmark_border,
            ),
            tooltip: app.followed.contains(institution.id)
                ? tr(context, "Unsubscribe")
                : tr(context, "Subscribe"),
          ),
          PopupMenuButton<String>(
            tooltip: tr(context, "Manage subscription"),
            enabled: !busy,
            onSelected: (action) {
              if (action == 'category') {
                enter(
                  tr(context, "Channel category"),
                  tr(context, "Category"),
                  tr(context, "Save"),
                  (value) => app.setFeedCategory(institution.id, value),
                  initial: app.feedCategory(institution.id),
                );
              } else {
                run(() => app.unpin(institution.id));
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'category', child: LText("Change category")),
              PopupMenuItem(
                value: 'remove',
                child: LText("Remove trusted key"),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  List<Widget> institutions() => [
    intro(
      tr(context, "Subscriptions"),
      tr(
        context,
        "Only messages verified by your subscribed keys appear here.",
      ),
    ),
    TextField(
      key: const ValueKey('feed-search'),
      controller: feedSearch,
      onChanged: (_) => setState(() => feedLimit = 30),
      decoration: InputDecoration(
        hintText: tr(context, "Search channels and messages"),
        prefixIcon: const Icon(Icons.search),
        suffixIcon: feedSearch.text.isEmpty
            ? null
            : IconButton(
                tooltip: tr(context, "Clear search"),
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  feedSearch.clear();
                  feedLimit = 30;
                }),
              ),
      ),
    ),
    const SizedBox(height: 12),
    DropdownButtonFormField<String>(
      key: const ValueKey('feed-category'),
      initialValue: feedCategory ?? '',
      isExpanded: true,
      decoration: InputDecoration(labelText: tr(context, "Category")),
      items: [
        const DropdownMenuItem(value: '', child: LText("All categories")),
        for (final category in feedCategoryChoices)
          DropdownMenuItem(
            value: category,
            child: Text(displayCategory(context, category)),
          ),
      ],
      onChanged: (value) => setState(() {
        feedCategory = value == '' ? null : value;
        feedLimit = 30;
      }),
    ),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      children: [
        for (final scope in FeedScope.values)
          ChoiceChip(
            label: Text(
              tr(context, switch (scope) {
                FeedScope.all => 'All channels',
                FeedScope.subscribed => 'Subscribed',
                FeedScope.unread => 'Unread',
              }),
            ),
            selected: feedScope == scope,
            onSelected: (_) => setState(() {
              feedScope = scope;
              feedLimit = 30;
            }),
          ),
      ],
    ),
    if ((feedSearch.text.isNotEmpty ||
            feedCategory != null ||
            feedScope != FeedScope.all) &&
        matchingCandidates.isEmpty &&
        matchingTrusted.isEmpty)
      IslandNoData(
        title: tr(context, "No matching channels"),
        description: tr(context, "Try another search or category."),
        icon: Icons.search,
      ),
    if (const bool.fromEnvironment('MIOHERE_TEST_ENVIRONMENT'))
      const ListTile(
        leading: Icon(Icons.science_outlined),
        title: LText("Local test environment"),
        subtitle: LText(
          "Test issuer keys and demonstration institutions. Not production identity verification.",
        ),
      ),
    if (app.trusted.isEmpty && candidates.isEmpty)
      landscape(
        Icons.mark_email_read_outlined,
        tr(context, 'Nearby updates'),
        tr(
          context,
          'Subscribe to nearby schools, clubs and organisations. Receive their updates over radio.',
        ),
        const Color(0xffe3e6f0),
      ),
    ListTile(
      title: const LText('MioHere institutions'),
      trailing: IconButton(
        tooltip: tr(context, 'Refresh institutions'),
        onPressed: directoryLoading ? null : loadInstitutionDirectory,
        icon: const Icon(Icons.refresh),
      ),
    ),
    if (directoryLoading) const LinearProgressIndicator(),
    if (directoryUnavailable)
      card(
        ListTile(
          leading: const Icon(Icons.wifi_off),
          title: const LText('Institution list is temporarily unavailable'),
          subtitle: const LText(
            'Saved subscriptions and imported keys still work. Showing any available saved list.',
          ),
          trailing: TextButton(
            onPressed: loadInstitutionDirectory,
            child: const LText('Retry'),
          ),
        ),
      ),
    if (candidates.isNotEmpty)
      const ListTile(title: LText("Directory results")),
    if (directoryLoaded &&
        !directoryLoading &&
        !directoryUnavailable &&
        candidates.isEmpty)
      IslandNoData(
        title: tr(context, 'No institutions available yet'),
        description: tr(
          context,
          'You can still import an institution identity package or your own public key.',
        ),
        icon: Icons.search,
      ),
    ...categorySections(matchingCandidates, directory: true),
    if (app.trusted.isNotEmpty)
      const ListTile(title: LText("Subscription keys")),
    ...categorySections(matchingTrusted, directory: false),
    if (matchingCandidates.length > feedLimit ||
        matchingTrusted.length > feedLimit)
      TextButton(
        onPressed: () => setState(() => feedLimit += 30),
        child: const LText("Show more channels"),
      ),
    ListTile(
      title: const LText("Subscribed messages"),
      trailing: app.unreadBulletins == 0
          ? null
          : TextButton(
              onPressed: () => run(app.markAllBulletinsRead),
              child: const LText("Mark all as read"),
            ),
    ),
    if (!app.bulletins.any(
      (item) =>
          app.followed.contains(item.institution) &&
          app.trusted[item.institution]?.root == item.root,
    ))
      const ListTile(
        subtitle: LText(
          "Follow an institution to see its verified updates here.",
        ),
      ),
    for (final item in matchingBulletins.take(feedLimit))
      card(
        ListTile(
          leading: Icon(
            app.trusted[item.institution]!.identity.label == 'MioHere verified'
                ? Icons.verified_outlined
                : Icons.article_outlined,
          ),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => BulletinDetailsPage(app: app, item: item),
            ),
          ),
          trailing: app.bulletinUnread(item)
              ? const IslandUnreadBadge(
                  count: 1,
                  child: Icon(Icons.chevron_right),
                )
              : const Icon(Icons.chevron_right),
          title: Text(
            item.message.text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: LText(
            "{0} · {1}\n{2}",
            args: [
              app.trusted[item.institution]!.name,
              tr(context, app.trusted[item.institution]!.identity.label),
              item.phoneTime == null
                  ? tr(context, "Time unavailable · older history")
                  : formatPhoneTime(context, item.phoneTime!),
            ],
          ),
        ),
      ),
    const SizedBox(height: 16),
    if (matchingBulletins.length > feedLimit)
      TextButton(
        onPressed: () => setState(() => feedLimit += 30),
        child: const LText("Show more messages"),
      ),
    OutlinedButton.icon(
      icon: const Icon(Icons.outbox_outlined),
      label: const LText("Relay a signed bulletin"),
      onPressed: !app.online || app.trusted.isEmpty || busy
          ? null
          : () => enter(
              tr(context, "Relay a signed bulletin"),
              tr(context, "Signed announcement hex"),
              tr(context, "Validate and send"),
              (value) async {
                await app.publish(value);
                showFeedback("Radio accepted the bulletin");
              },
              lines: 5,
            ),
    ),
  ];

  void openAdvancedSettings() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AdvancedSettingsPage(
        app: app,
        radio: radio,
        onUpdate: () => run(updateFirmware),
        onRestart: restartManagedRadio,
      ),
    ),
  );

  Future<void> changeAdvancedMode(bool value) => run(() async {
    await app.setAdvancedMode(value);
    if (value && mounted) openAdvancedSettings();
  });

  Future<void> restartManagedRadio() => run(() async {
    final target = radio.updateTarget;
    if (target == null) throw StateError('Connect a radio first');
    final before = await radio.readDiagnostics();
    await radio.restartRadio();
    await radio.reconnectAfterUpdate(target.id);
    if (radio.updateTarget != target) {
      await radio.disconnect();
      throw StateError(
        'The radio identity could not be confirmed after restart. Select your radio again.',
      );
    }
    final after = await radio.readDiagnostics();
    if (before.uptimeSeconds >= 30 &&
        after.uptimeSeconds >= before.uptimeSeconds) {
      throw StateError(
        'The radio reconnected but restart could not be confirmed. Try again.',
      );
    }
    await finishConnection();
    if (mounted) setState(() => section = 0);
  });

  List<Widget> settings() => [
    if (!app.isDemo)
      TextButton.icon(
        onPressed: () => run(() async {
          final testBody = tr(context, 'This is a test message notification.');
          if (await messageNotifications.requestPermission(explicit: true)) {
            await messageNotifications.show(
              conversation: 'settings-test',
              body: testBody,
              unread: app.unreadChats + app.unreadPrivate + app.unreadBulletins,
            );
          } else {
            showFeedback(
              'Enable message notifications in your phone settings.',
            );
          }
        }),
        icon: const Icon(Icons.notifications_outlined),
        label: const LText('Test message notification'),
      ),
    if (!app.isDemo)
      card(
        ListTile(
          leading: const Icon(Icons.notifications_active_outlined),
          title: const LText('Message notifications'),
          subtitle: const LText(
            'Sound, vibration and banners are controlled by your phone notification settings.',
          ),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => run(() async {
            await messageNotifications.requestPermission(explicit: true);
            await messageNotifications.openSettings();
          }),
        ),
      ),
    card(
      ListTile(
        leading: const Icon(Icons.info_outline),
        title: const LText('App version'),
        subtitle: FutureBuilder<PackageInfo>(
          future: appVersionInfo,
          builder: (context, snapshot) => snapshot.hasData
              ? LText(
                  'Version {0} ({1})',
                  args: [snapshot.data!.version, snapshot.data!.buildNumber],
                )
              : const LText('Version information'),
        ),
      ),
    ),
    card(
      ListTile(
        leading: CircleAvatar(
          key: ValueKey('settings-avatar-${app.avatarId}'),
          backgroundColor: islandMint,
          child: app.avatarId == 0
              ? const Icon(Icons.radio_outlined, color: islandInk)
              : Text(
                  nodeAvatars[app.avatarId],
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(fontSize: 28),
                ),
        ),
        title: const LText('Emoji avatar'),
        subtitle: Text(
          app.avatarId == 0
              ? tr(context, 'Default avatar')
              : Localizations.localeOf(context).languageCode == 'fi'
              ? nodeAvatarNamesFi[app.avatarId]
              : nodeAvatarNamesEn[app.avatarId],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => run(() => chooseNodeAvatar(context, app)),
      ),
    ),
    card(
      ListTile(
        leading: const Icon(Icons.rule_outlined),
        title: const LText('Messaging rules'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => run(() async {
          await ensureMessagingRules(context, app.store, review: true);
        }),
      ),
    ),
    if (!app.isDemo)
      card(
        ListTile(
          leading: const Icon(Icons.key_outlined),
          title: const LText('Device recovery credentials'),
          subtitle: const LText(
            'Export or import an encrypted device recovery file.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  RecoveryCredentialsPage(credentials: recoveryCredentials),
            ),
          ),
        ),
      ),
    intro(
      tr(context, "Radio & preferences"),
      tr(context, "Local preferences and radio settings."),
    ),
    if (AppLanguage.of(context) case final language?)
      card(
        Padding(
          padding: const EdgeInsets.all(16),
          child: DropdownButtonFormField<String>(
            key: ValueKey('language-${language.value.languageCode}'),
            initialValue: language.value.languageCode,
            decoration: InputDecoration(labelText: tr(context, 'Language')),
            items: const [
              DropdownMenuItem(value: 'en', child: Text('English')),
              DropdownMenuItem(value: 'fi', child: Text('Suomi')),
            ],
            onChanged: (code) {
              if (code != null) run(() => language.select(code));
            },
          ),
        ),
      ),
    card(
      ListTile(
        leading: const Icon(Icons.privacy_tip_outlined),
        title: const LText("Tag heatmap privacy"),
        subtitle: const LText(
          "Optional approximate areas, 1 km or coarser. Contribution is off by default.",
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => OfflineMapPage(app: app, showPrivacy: true),
          ),
        ),
      ),
    ),
    card(
      ListTile(
        leading: const Icon(Icons.block_outlined),
        title: const LText('Local blacklist'),
        subtitle: LText('Ignored nodes: {0}', args: [app.ignoredNodes.length]),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => LocalBlacklistPage(app: app)),
        ),
      ),
    ),
    if (Platform.isAndroid && !app.isDemo)
      card(
        ListTile(
          leading: const Icon(Icons.notifications_outlined),
          title: const LText('Connection notification'),
          subtitle: const LText(
            'Choose whether Android shows the background connection notice. Reception can continue with this notice hidden.',
          ),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => run(BackgroundRadioSession.openNotificationSettings),
        ),
      ),
    if (!app.isDemo)
      card(
        IslandSwitchTile(
          title: const LText('Advanced mode'),
          subtitle: const LText(
            'Show mesh forwarding and diagnostics controls. Saved settings stay active when this is off.',
          ),
          value: app.advancedMode,
          onChanged: busy ? null : changeAdvancedMode,
        ),
      ),
    if (app.advancedMode && !app.isDemo)
      card(
        ListTile(
          leading: const IslandIcon('Settings'),
          title: const LText('Advanced settings'),
          subtitle: const LText(
            'Mesh forwarding, app timing, diagnostics and restart.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: openAdvancedSettings,
        ),
      ),
    card(
      IslandSwitchTile(
        title: const LText("Bulletin alerts"),
        subtitle: const LText(
          "Show an alert in MioHere for new verified bulletins from followed institutions.",
        ),
        value: app.alertOnBulletin,
        onChanged: busy
            ? null
            : (value) => run(() => app.toggleBulletinAlerts(value)),
      ),
    ),
    if (!app.isDemo)
      ListTile(
        leading: const Icon(Icons.science_outlined),
        title: const LText('Demo mode'),
        subtitle: const LText(
          'Explore with simulated messages. Your real data stays separate.',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => run(() async {
          await radio.disconnect();
          if (!mounted) return;
          await Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const DemoPage()));
        }),
      ),
    ListTile(
      leading: const Icon(Icons.privacy_tip_outlined),
      title: const LText('Privacy policy'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const PrivacyPage()),
      ),
    ),
    ListTile(
      leading: const Icon(Icons.info_outline),
      title: const LText("About MioHere"),
      subtitle: const LText("Copyright and company information"),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const AboutMioHerePage()),
      ),
    ),
    ListTile(
      leading: const Icon(Icons.description_outlined),
      title: const LText("Licenses & notices"),
      subtitle: const LText("Software and content acknowledgements"),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const LicensesAndNoticesPage()),
      ),
    ),
    const Padding(
      padding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Text(appCopyright, style: TextStyle(fontSize: 12)),
    ),
  ];
}

class _Conversation extends StatefulWidget {
  const _Conversation({
    required this.app,
    required this.radio,
    required this.id,
    required this.title,
    this.send,
  });
  final MioHere app;
  final String id;
  final String title;
  final Companion radio;
  final Future<void> Function(String)? send;

  @override
  State<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<_Conversation>
    with WidgetsBindingObserver {
  String? get channelTag => widget.id.startsWith('#miohere-tag-')
      ? widget.id.substring('#miohere-tag-'.length)
      : null;

  String? get sendBlockedReason {
    if (!widget.app.online) return 'Connect your radio to send';
    if (!widget.radio.supportsPrivateTags) {
      return 'Update your radio firmware to send';
    }
    if (!widget.radio.businessReady) {
      final authorization = widget.radio.issuance;
      if (authorization?.recoveryRequired == true) {
        return 'Restore device authorization in Device';
      }
      if (authorization != null &&
          (!authorization.clockReady ||
              authorization.state == DeviceIssuanceState.phoneTimeRequired)) {
        return 'Synchronize phone time to send';
      }
      return 'Checking radio authorization';
    }
    if (channelTag case final tag?) {
      if (!widget.app.joined.contains(tag)) {
        return 'Start listening to this channel to send';
      }
    }
    return widget.send == null
        ? 'Sending is not available in this channel'
        : null;
  }

  Future<void> resumeChannel() async {
    if (sending) return;
    setState(() => sending = true);
    try {
      if (sendBlockedReason == 'Synchronize phone time to send') {
        await widget.radio.synchronizePhoneTime();
        await widget.radio.refreshIssuance();
        if (widget.radio.businessReady) await widget.app.setupRadio();
      } else if (widget.app.online &&
          widget.radio.businessReady &&
          channelTag != null) {
        await widget.app.allowTag(channelTag!);
      }
    } catch (error) {
      if (mounted) setState(() => sendError = userError(error));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  final messages = ScrollController();
  Timer? _draftSave;
  bool _readScheduled = false;

  bool get _atLatest => !messages.hasClients || messages.offset < 64;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    messages.addListener(_scheduleRead);
    composer.text = widget.app.drafts[widget.id] ?? "";
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _scheduleRead();
  }

  void _scheduleRead() {
    if (_readScheduled || !mounted || !_atLatest) return;
    _readScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readScheduled = false;
      if (!mounted ||
          !_atLatest ||
          ModalRoute.of(context)?.isCurrent != true ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      unawaited(
        widget.app
            .markConversationRead(widget.id)
            .catchError(widget.app.report),
      );
    });
  }

  final composer = TextEditingController();
  bool sending = false;
  String? sendError;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftSave?.cancel();
    unawaited(
      widget.app.saveDraft(widget.id, composer.text).catchError((Object error) {
        if (mounted) widget.app.report(error);
      }),
    );
    messages.dispose();
    composer.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final text = composer.text.trim();
    if (text.isEmpty ||
        utf8.encode(text).length > 120 ||
        sending ||
        sendBlockedReason != null) {
      return;
    }
    setState(() {
      sending = true;
      sendError = null;
    });
    try {
      if (!await ensureMessagingRules(context, widget.app.store)) return;
      if (!mounted) return;
      await widget.send!(text);
      if (mounted && composer.text.trim() == text) {
        composer.clear();
        await widget.app.saveDraft(widget.id, '');
      }
    } catch (error) {
      if (mounted) {
        setState(() => sendError = userError(error));
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final app = widget.app;
      _scheduleRead();
      final entries = app.visibleChat(widget.id);
      final blockedReason = sendBlockedReason;
      final enabled = blockedReason == null;
      final usedBytes = utf8.encode(composer.text.trim()).length;
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            if (widget.id.startsWith('#miohere-tag-'))
              IconButton(
                tooltip: tr(context, 'Heard nodes'),
                icon: const Icon(Icons.people_outline),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ChannelNodesPage(
                      app: app,
                      tag: widget.id.substring('#miohere-tag-'.length),
                    ),
                  ),
                ),
              ),
            if (widget.id.startsWith('#miohere-tag-'))
              IconButton(
                tooltip: tr(context, "Channel settings"),
                icon: const Icon(Icons.router_outlined),
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => GroupDetailsPage(
                        app: app,
                        tag: widget.id.substring('#miohere-tag-'.length),
                      ),
                    ),
                  );
                  _scheduleRead();
                },
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (widget.id.startsWith('#'))
                const ListTile(
                  dense: true,
                  leading: Icon(Icons.public),
                  title: LText("Channel messages · Identified by Node ID"),
                ),
              if (app.unreadCount(widget.id) > 0 && !_atLatest)
                TextButton.icon(
                  icon: const Icon(Icons.arrow_downward),
                  label: Text(unreadLabel(context, app.unreadCount(widget.id))),
                  onPressed: () async {
                    await messages.animateTo(
                      0,
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                    );
                    _scheduleRead();
                  },
                ),
              Expanded(
                child: entries.isEmpty
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.radio_outlined,
                              size: 46,
                              color: islandTeal,
                            ),
                            SizedBox(height: 16),
                            LText(
                              "No channel messages yet.",
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 20,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        controller: messages,
                        reverse: true,
                        padding: const EdgeInsets.all(16),
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[entries.length - index - 1];
                          return MessageBubble(
                            outgoing: entry.outgoing,
                            avatar: NodeAvatar(
                              app: app,
                              node: entry.sender,
                              sourceTag: widget.id.startsWith('#miohere-tag-')
                                  ? widget.id.substring('#miohere-tag-'.length)
                                  : null,
                            ),
                            name: localizedNode(context, entry.sender),
                            text: entry.text,
                            onLongPress:
                                !app.isDemo &&
                                    configuredContentReports.configured &&
                                    !entry.outgoing &&
                                    entry.phoneTime != null
                                ? () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => ContentReportPage(
                                        node: entry.sender,
                                        text: entry.text,
                                        receivedAt: entry.phoneTime,
                                      ),
                                    ),
                                  )
                                : null,
                            footer: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (entry.phoneTime != null)
                                  Tooltip(
                                    message: formatPhoneTime(
                                      context,
                                      entry.phoneTime!,
                                    ),
                                    child: Text(
                                      shortMessageTime(
                                        context,
                                        entry.phoneTime!,
                                      ),
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: islandBody,
                                      ),
                                    ),
                                  )
                                else
                                  const LText(
                                    'Time unavailable · older history',
                                    style: TextStyle(fontSize: 10),
                                  ),
                                if (entry.outgoing) ...[
                                  const SizedBox(width: 5),
                                  Tooltip(
                                    message: tr(context, 'Sent to radio'),
                                    child: const Icon(
                                      Icons.done,
                                      size: 13,
                                      color: islandBody,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
              ),
              if (blockedReason == 'Start listening to this channel to send' ||
                  blockedReason == 'Synchronize phone time to send')
                TextButton.icon(
                  onPressed: sending ? null : resumeChannel,
                  icon: Icon(
                    blockedReason == 'Synchronize phone time to send'
                        ? Icons.sync
                        : Icons.radio,
                  ),
                  label: LText(
                    blockedReason == 'Synchronize phone time to send'
                        ? 'Synchronize phone time'
                        : 'Listen to channel',
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        enabled: enabled,
                        controller: composer,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => submit(),
                        minLines: 1,
                        maxLines: 4,
                        onChanged: (_) {
                          setState(() => sendError = null);
                          _draftSave?.cancel();
                          _draftSave = Timer(
                            const Duration(milliseconds: 400),
                            () {
                              unawaited(
                                widget.app
                                    .saveDraft(widget.id, composer.text)
                                    .catchError((Object error) {
                                      if (mounted) widget.app.report(error);
                                    }),
                              );
                            },
                          );
                        },
                        decoration: InputDecoration(
                          counterText: enabled ? '$usedBytes / 120 bytes' : '',
                          errorText: usedBytes > 120
                              ? tr(context, "Shorten your message to send it.")
                              : sendError == null
                              ? null
                              : tr(context, sendError!),
                          errorMaxLines: 3,
                          labelText: enabled
                              ? tr(context, "Message")
                              : tr(context, 'Sending unavailable'),
                          helperText: blockedReason == null
                              ? null
                              : tr(context, blockedReason),
                          helperMaxLines: 3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed:
                          enabled &&
                              !sending &&
                              usedBytes > 0 &&
                              usedBytes <= 120
                          ? submit
                          : null,
                      tooltip: sending
                          ? tr(context, "Sending…")
                          : sendError != null
                          ? tr(context, "Retry send")
                          : tr(context, "Send"),
                      icon: sending
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              sendError != null ? Icons.refresh : Icons.send,
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
