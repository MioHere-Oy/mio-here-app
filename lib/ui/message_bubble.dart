import 'package:flutter/material.dart';
import 'theme.dart';

String shortMessageTime(BuildContext context, int milliseconds) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(milliseconds)),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.outgoing,
    required this.avatar,
    required this.name,
    required this.text,
    required this.footer,
    this.onLongPress,
  });
  final bool outgoing;
  final Widget avatar;
  final String name;
  final String text;
  final Widget footer;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      mainAxisAlignment: outgoing
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!outgoing) ...[avatar, const SizedBox(width: 6)],
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width < 600
                  ? (MediaQuery.sizeOf(context).width - 32) * .72
                  : 420,
            ),
            child: Column(
              crossAxisAlignment: outgoing
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                  child: Text(
                    name,
                    style: const TextStyle(fontSize: 11, color: islandBody),
                  ),
                ),
                GestureDetector(
                  onLongPress: onLongPress,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: outgoing ? const Color(0xffd6eee6) : Colors.white,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(outgoing ? 16 : 4),
                        topRight: Radius.circular(outgoing ? 4 : 16),
                        bottomLeft: const Radius.circular(16),
                        bottomRight: const Radius.circular(16),
                      ),
                    ),
                    child: Text(
                      text,
                      style: const TextStyle(
                        fontSize: 16,
                        height: 1.35,
                        color: Color(0xff3f403b),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: footer,
                ),
              ],
            ),
          ),
        ),
        if (outgoing) ...[const SizedBox(width: 6), avatar],
      ],
    ),
  );
}
