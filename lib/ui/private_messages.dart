import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../application/miohere.dart';
import '../application/user_error.dart';
import '../domain/mesh.dart';
import '../l10n/ui_strings.dart';
import '../protocol/wire.dart';
import 'island_components.dart';
import 'local_blacklist_page.dart';
import 'theme.dart';
import 'content_report_page.dart';
import 'messaging_rules.dart';
import 'message_bubble.dart';
import '../domain/node_avatar.dart';
import 'node_avatar_picker.dart';
import '../platform/content_report_server.dart';

class NodeAvatar extends StatelessWidget {
  const NodeAvatar({
    super.key,
    required this.app,
    required this.node,
    this.sourceTag,
    this.compact = false,
  });
  final MioHere app;
  final String node;
  final String? sourceTag;
  final bool compact;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tr(context, 'Node details'),
    child: Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                NodeDetailsPage(app: app, node: node, sourceTag: sourceTag),
          ),
        ),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: compact ? 30 : 44,
              height: compact ? 30 : 44,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: islandMint,
                shape: BoxShape.circle,
              ),
              child: Text(
                validNodeAvatar(app.nodeAvatarId(node)) &&
                        app.nodeAvatarId(node) != 0
                    ? nodeAvatars[app.nodeAvatarId(node)]
                    : node.length >= 4
                    ? node.substring(0, 4).toUpperCase()
                    : '·',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: app.nodeAvatarId(node) != 0
                      ? (compact ? 22 : 28)
                      : compact
                      ? 10
                      : 12,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class ChannelNodesPage extends StatelessWidget {
  const ChannelNodesPage({super.key, required this.app, required this.tag});
  final MioHere app;
  final String tag;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: LText('#{0} · Heard nodes', args: [tag])),
    body: ListenableBuilder(
      listenable: app,
      builder: (context, _) => ListView(
        children: [
          const Padding(
            padding: EdgeInsets.all(20),
            child: LText(
              'Nodes heard by your radio on this channel. This is not a complete participant list or an online status.',
            ),
          ),
          if (app.channelNodes(tag).isEmpty)
            const ListTile(title: LText('No nodes heard yet')),
          for (final node in app.channelNodes(tag))
            ListTile(
              leading: NodeAvatar(app: app, node: node.id, sourceTag: tag),
              title: Text(localizedNode(context, node.id)),
              subtitle: Text(
                node.memoTags.isNotEmpty
                    ? node.memoTags.join(' · ')
                    : node.lastSeen == 0
                    ? tr(context, 'Last heard time unavailable')
                    : formatPhoneTime(context, node.lastSeen),
              ),
              trailing: app.ignoredNodes.containsKey(node.id)
                  ? const Icon(Icons.block)
                  : const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      NodeDetailsPage(app: app, node: node.id, sourceTag: tag),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class NodeDetailsPage extends StatefulWidget {
  const NodeDetailsPage({
    super.key,
    required this.app,
    required this.node,
    this.sourceTag,
  });
  final MioHere app;
  final String node;
  final String? sourceTag;
  @override
  State<NodeDetailsPage> createState() => _NodeDetailsPageState();
}

class _NodeDetailsPageState extends State<NodeDetailsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          widget.app
              .refreshNodeRoute(widget.node)
              .catchError(widget.app.report),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => _NodeDetailsBody(
    app: widget.app,
    node: widget.node,
    sourceTag: widget.sourceTag,
  );
}

class _NodeDetailsBody extends StatelessWidget {
  const _NodeDetailsBody({
    required this.app,
    required this.node,
    this.sourceTag,
  });
  final MioHere app;
  final String node;
  final String? sourceTag;
  Future<void> editMemos(BuildContext context) async {
    final controller = TextEditingController(
      text: app.nodeProfiles[node]?.memoTags.join('\n') ?? '',
    );
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => IslandDialog(
        title: const LText('Local memo tags'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LText(
              'Only you can see these labels. One per line, up to 16 labels of 32 characters.',
            ),
            TextField(
              controller: controller,
              minLines: 3,
              maxLines: 8,
              maxLength: 527,
              decoration: InputDecoration(
                labelText: tr(context, 'Memo tags (one per line)'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const LText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, controller.text),
            child: const LText('Save'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    controller.dispose();
    if (result == null) return;
    try {
      await app.setNodeMemoTags(node, result.split('\n'));
    } catch (e) {
      if (context.mounted) islandNotify(context, tr(context, userError(e)));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const LText('Node details')),
    body: ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final profile = app.nodeProfiles[node];
        final own =
            app.radio.publicKey != null &&
            hex(digestPrefix(app.radio.publicKey!, 8)) == node;
        final ignored = app.ignoredNodes.containsKey(node);
        final publicKey = own ? hex(app.radio.publicKey!) : profile?.publicKey;
        final routeMatchesRadio =
            profile?.routeOwner != null &&
            profile!.routeOwner == app.privateOwner;
        final relays = routeMatchesRadio ? profile.outboundRelays : null;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            IslandCard(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: islandMint,
                          child: app.nodeAvatarId(node) == 0
                              ? Text(
                                  (node.length > 4
                                          ? node.substring(0, 4)
                                          : node)
                                      .toUpperCase(),
                                )
                              : Text(
                                  nodeAvatars[app.nodeAvatarId(node)],
                                  textScaler: TextScaler.noScaling,
                                  style: const TextStyle(fontSize: 36),
                                ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            localizedNode(context, node),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ],
                    ),
                    if (own) const LText('Your radio'),
                    const SizedBox(height: 12),
                    const LText('Full Node ID'),
                    SelectableText(node),
                    if (sourceTag != null)
                      LText('From #{0}', args: [sourceTag!]),
                    if (profile != null && profile.lastSeen > 0)
                      LText(
                        'Last heard: {0}',
                        args: [formatPhoneTime(context, profile.lastSeen)],
                      ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final label in profile?.memoTags ?? <String>[])
                          Chip(label: Text(label)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (!own)
              IslandCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const LText(
                        'Known sending route',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      LText(
                        relays == null
                            ? 'Route not yet known'
                            : relays == 0
                            ? 'No relay nodes in the saved route'
                            : '{0} relay nodes',
                        args: [relays],
                      ),
                      const LText(
                        'Read from your radio. This is a learned outbound route, not the hop count of every received message or a distance.',
                      ),
                      if (routeMatchesRadio && profile.routeObservedAt > 0)
                        LText(
                          'Checked: {0}',
                          args: [
                            formatPhoneTime(context, profile.routeObservedAt),
                          ],
                        ),
                      TextButton.icon(
                        onPressed:
                            !app.online ||
                                publicKey == null ||
                                app.radio is! NodeRouteRadio
                            ? null
                            : () async {
                                try {
                                  await app.refreshNodeRoute(node);
                                } catch (error) {
                                  if (context.mounted) {
                                    islandNotify(
                                      context,
                                      tr(context, userError(error)),
                                    );
                                  }
                                }
                              },
                        icon: const Icon(Icons.refresh),
                        label: const LText('Refresh route'),
                      ),
                    ],
                  ),
                ),
              ),
            if (!own && profile != null)
              TextButton.icon(
                onPressed: () => editMemos(context),
                icon: const Icon(Icons.label_outline),
                label: const LText('Edit memo tags'),
              ),
            if (own)
              TextButton.icon(
                onPressed: () => chooseNodeAvatar(context, app),
                icon: const Icon(Icons.emoji_emotions_outlined),
                label: const LText('Emoji avatar'),
              ),
            if (!own) ...[
              if (profile?.publicKey == null)
                const LText(
                  'This node has not shared private messaging details yet',
                ),
              if (!app.privateMessagingReady)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: LText(
                    'Connect an updated MioHere radio to send private messages.',
                  ),
                ),
              if (ignored)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: LText(
                    'Messages from this node are ignored on this phone.',
                  ),
                ),
              FilledButton.icon(
                onPressed:
                    profile?.publicKey == null ||
                        !app.privateMessagingReady ||
                        ignored
                    ? null
                    : () async {
                        try {
                          final c = await app.openPrivateConversation(
                            node,
                            sourceTag: sourceTag,
                          );
                          if (context.mounted) {
                            await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => PrivateConversationPage(
                                  app: app,
                                  conversation: c,
                                ),
                              ),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            islandNotify(context, tr(context, userError(e)));
                          }
                        }
                      },
                icon: const Icon(Icons.chat_bubble_outline),
                label: const LText('Start private chat'),
              ),
              TextButton.icon(
                onPressed: () => editIgnoredNode(context, app, node),
                icon: const Icon(Icons.block_outlined),
                label: LText(ignored ? 'Edit ignored node' : 'Ignore sender'),
              ),
              if (!app.isDemo && configuredContentReports.configured)
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ContentReportPage(node: node),
                    ),
                  ),
                  icon: const Icon(Icons.flag_outlined),
                  label: const LText('Report node'),
                ),
            ],
            if (publicKey != null)
              IslandCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const LText(
                        'Node public key',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      const LText(
                        'Identifies this node and is used for encrypted private messages. This is public information, not a private key.',
                      ),
                      const SizedBox(height: 12),
                      SelectableText(publicKey),
                      TextButton.icon(
                        onPressed: () =>
                            Clipboard.setData(ClipboardData(text: publicKey)),
                        icon: const Icon(Icons.copy),
                        label: const LText('Copy public key'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class PrivateInbox extends StatelessWidget {
  const PrivateInbox({super.key, required this.app});
  final MioHere app;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.all(16),
          child: LText('Private chats'),
        ),
        if (app.privateConversations.isEmpty)
          const IslandCard(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: LText(
                'Open a node from a channel message or its heard-node list to start a private chat.',
              ),
            ),
          ),
        for (final c in app.privateConversations)
          IslandCard(
            child: ListTile(
              leading: NodeAvatar(
                app: app,
                node: c.peer,
                sourceTag: c.sourceTag,
              ),
              title: Text(
                localizedNode(context, c.peer),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (app.nodeProfiles[c.peer]?.memoTags.isNotEmpty ?? false)
                    Text(
                      app.nodeProfiles[c.peer]!.memoTags.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  c.sourceTag == null
                      ? const LText('Direct contact')
                      : LText('From #{0}', args: [c.sourceTag!]),
                  if (app.ignoredNodes.containsKey(c.peer))
                    const LText(
                      'Messages from this node are ignored on this phone.',
                    )
                  else if (c.messages.lastOrNull case final message?)
                    Text(
                      message.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
              trailing: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (c.messages.lastOrNull case final message?)
                    Tooltip(
                      message: formatPhoneTime(context, message.phoneTime),
                      child: Text(
                        formatPhoneTime(
                          context,
                          message.phoneTime,
                        ).split(' ').last.substring(0, 5),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  if (app.privateUnread(c) > 0)
                    Badge(label: Text('${app.privateUnread(c)}')),
                ],
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      PrivateConversationPage(app: app, conversation: c),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class PrivateConversationPage extends StatefulWidget {
  const PrivateConversationPage({
    super.key,
    required this.app,
    required this.conversation,
  });
  final MioHere app;
  final DirectConversation conversation;
  @override
  State<PrivateConversationPage> createState() => _PrivateConversationState();
}

class _PrivateConversationState extends State<PrivateConversationPage>
    with WidgetsBindingObserver {
  final composer = TextEditingController(), scroll = ScrollController();
  bool sending = false, readScheduled = false;
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    composer.text = widget.app.drafts[widget.conversation.id] ?? '';
    scroll.addListener(markRead);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    composer.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) markRead();
  }

  void markRead() {
    if (readScheduled) return;
    readScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      readScheduled = false;
      if (!mounted ||
          ModalRoute.of(context)?.isCurrent != true ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          (scroll.hasClients && scroll.offset > 64)) {
        return;
      }
      unawaited(
        widget.app
            .markPrivateRead(widget.conversation)
            .catchError(widget.app.report),
      );
    });
  }

  Future<void> send() async {
    if (sending) return;
    final text = composer.text.trim();
    if (text.isEmpty || utf8.encode(text).length > 160) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      if (!await ensureMessagingRules(context, widget.app.store)) return;
      if (!mounted) return;
      await widget.app.sendPrivate(widget.conversation, text);
      if (mounted && composer.text.trim() == text) {
        composer.clear();
        await widget.app.saveDraft(widget.conversation.id, '');
      }
    } catch (e) {
      if (mounted) setState(() => error = userError(e));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  String status(DirectDelivery d) => switch (d) {
    DirectDelivery.sending => 'Sending…',
    DirectDelivery.awaitingAck => 'Waiting for delivery confirmation',
    DirectDelivery.delivered => 'Received by the other radio',
    DirectDelivery.unconfirmed =>
      'Delivery not confirmed · it may have arrived',
    DirectDelivery.failed => 'Not sent',
  };
  IconData statusIcon(DirectDelivery d) => switch (d) {
    DirectDelivery.sending || DirectDelivery.awaitingAck => Icons.schedule,
    DirectDelivery.delivered => Icons.check_circle_outline,
    DirectDelivery.unconfirmed => Icons.help_outline,
    DirectDelivery.failed => Icons.error_outline,
  };
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final app = widget.app, c = widget.conversation;
      markRead();
      final ignored = app.ignoredNodes.containsKey(c.peer),
          enabled =
              app.privateMessagingReady &&
              app.privateOwner == c.owner &&
              !app.ignoredNodes.containsKey(c.peer);
      final rows = c.messages.where((m) => m.outgoing || !ignored).toList();
      return Scaffold(
        appBar: AppBar(
          title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(localizedNode(context, c.peer)),
          ),
          actions: [
            IconButton(
              tooltip: tr(context, 'About delivery'),
              icon: const Icon(Icons.help_outline),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (dialog) => IslandDialog(
                  title: const LText('About delivery'),
                  content: const LText(
                    'Delivery confirmation means the other radio received the message. It does not mean the person has read it.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const LText('Close'),
                    ),
                  ],
                ),
              ),
            ),
            NodeAvatar(app: app, node: c.peer, sourceTag: c.sourceTag),
            const SizedBox(width: 12),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    c.sourceTag == null
                        ? const LText('Direct contact')
                        : LText('From #{0}', args: [c.sourceTag!]),
                    if (app.nodeProfiles[c.peer]?.memoTags.isNotEmpty ?? false)
                      Text(
                        app.nodeProfiles[c.peer]!.memoTags.join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              if (ignored)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: LText(
                    'Messages from this node are ignored on this phone.',
                  ),
                ),
              Expanded(
                child: rows.isEmpty
                    ? const Center(child: LText('No private messages yet'))
                    : ListView.builder(
                        controller: scroll,
                        reverse: true,
                        padding: const EdgeInsets.all(16),
                        itemCount: rows.length,
                        itemBuilder: (context, index) {
                          final message = rows[rows.length - index - 1];
                          return MessageBubble(
                            outgoing: message.outgoing,
                            avatar: NodeAvatar(
                              app: app,
                              node: message.outgoing
                                  ? hex(digestPrefix(fromHex(c.owner, 32), 8))
                                  : c.peer,
                              sourceTag: c.sourceTag,
                            ),
                            name: message.outgoing
                                ? tr(context, 'Local radio')
                                : localizedNode(context, c.peer),
                            text: message.text,
                            onLongPress:
                                !message.outgoing &&
                                    !app.isDemo &&
                                    configuredContentReports.configured
                                ? () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => ContentReportPage(
                                        node: c.peer,
                                        text: message.text,
                                        receivedAt: message.phoneTime,
                                      ),
                                    ),
                                  )
                                : null,
                            footer: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Tooltip(
                                  message: formatPhoneTime(
                                    context,
                                    message.phoneTime,
                                  ),
                                  child: Text(
                                    shortMessageTime(
                                      context,
                                      message.phoneTime,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: islandBody,
                                    ),
                                  ),
                                ),
                                if (message.outgoing) ...[
                                  const SizedBox(height: 8),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        statusIcon(message.delivery),
                                        size: 18,
                                        color: switch (message.delivery) {
                                          DirectDelivery.delivered =>
                                            const Color(0xff257c66),
                                          DirectDelivery.unconfirmed =>
                                            const Color(0xff916516),
                                          DirectDelivery.failed => Theme.of(
                                            context,
                                          ).colorScheme.error,
                                          _ => islandBody,
                                        },
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: LText(
                                          status(message.delivery),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if ([
                                    DirectDelivery.unconfirmed,
                                    DirectDelivery.failed,
                                  ].contains(message.delivery))
                                    TextButton.icon(
                                      onPressed: enabled
                                          ? () async {
                                              try {
                                                if (!await ensureMessagingRules(
                                                  context,
                                                  app.store,
                                                )) {
                                                  return;
                                                }
                                                await app.retryPrivate(
                                                  c,
                                                  message,
                                                );
                                              } catch (e) {
                                                if (context.mounted) {
                                                  islandNotify(
                                                    context,
                                                    tr(context, userError(e)),
                                                  );
                                                }
                                              }
                                            }
                                          : null,
                                      icon: const Icon(Icons.refresh),
                                      label: const LText('Retry'),
                                    ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
              ),
              if (!enabled && !ignored)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: LText(
                    'Connect the radio used for this private conversation',
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(tr(context, error!)),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: composer,
                        minLines: 1,
                        maxLines: 5,
                        enabled: enabled,
                        onChanged: (value) {
                          setState(() {});
                          unawaited(
                            app.saveDraft(c.id, value).catchError(app.report),
                          );
                        },
                        decoration: InputDecoration(
                          labelText: tr(context, 'Private message'),
                          counterText:
                              '${utf8.encode(composer.text.trim()).length}/160',
                          errorText:
                              utf8.encode(composer.text.trim()).length > 160
                              ? tr(context, 'Message exceeds 160 UTF-8 bytes')
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed:
                          enabled &&
                              !sending &&
                              composer.text.trim().isNotEmpty &&
                              utf8.encode(composer.text.trim()).length <= 160
                          ? send
                          : null,
                      tooltip: tr(context, 'Send private message'),
                      icon: const Icon(Icons.send),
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
