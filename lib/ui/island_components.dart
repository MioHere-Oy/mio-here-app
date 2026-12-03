import '../l10n/ui_strings.dart';
import 'package:flutter/material.dart';
import 'theme.dart';
import 'package:flutter_svg/flutter_svg.dart';

String unreadLabel(BuildContext context, int count) => tr(
  context,
  count == 1 ? '1 unread message' : '{0} unread messages',
  [count],
);

class IslandIcon extends StatelessWidget {
  const IslandIcon(this.name, {super.key, this.size = 24});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/icons/${name}Icon.svg',
    width: size,
    height: size,
    excludeFromSemantics: true,
  );
}

/// Native counterparts of Animal Island's component anatomy and state tokens.
class IslandTag extends StatelessWidget {
  const IslandTag(this.label, {super.key, this.icon, this.active = true});
  final String label;
  final IconData? icon;
  final bool active;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: active ? islandMint : islandContent,
      borderRadius: BorderRadius.circular(50),
      border: Border.all(
        color: active ? const Color(0xff82d5bb) : const Color(0xffc4b89e),
        width: 1.5,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 4)],
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class IslandAvatar extends StatelessWidget {
  const IslandAvatar({
    super.key,
    this.icon = Icons.person_outline,
    this.label,
    this.size = 40,
  });
  final IconData icon;
  final String? label;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: islandMint,
      shape: BoxShape.circle,
      border: Border.all(color: islandCream, width: 2),
    ),
    alignment: Alignment.center,
    child: label == null
        ? IslandIcon(
            icon == Icons.notifications_outlined ? 'Bell' : 'User',
            size: size * .6,
          )
        : Text(
            label!,
            style: TextStyle(
              color: islandTeal,
              fontWeight: FontWeight.w600,
              fontSize: size * .4,
            ),
          ),
  );
}

class IslandNoData extends StatelessWidget {
  const IslandNoData({
    super.key,
    required this.title,
    this.description,
    this.icon = Icons.inventory_2_outlined,
    this.action,
  });
  final String title;
  final String? description;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IslandIcon(icon == Icons.search ? 'Search' : 'NoData', size: 64),
        const SizedBox(height: 22),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        if (description != null) ...[
          const SizedBox(height: 8),
          Text(
            description!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              height: 1.8,
              color: Color(0xff7f6e57),
            ),
          ),
        ],
        if (action != null) ...[const SizedBox(height: 22), action!],
      ],
    ),
  );
}

class IslandSwitchTile extends StatelessWidget {
  const IslandSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });
  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => Semantics(
    toggled: value,
    enabled: onChanged != null,
    child: ListTile(
      title: title,
      subtitle: subtitle,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: Switch(
        value: value,
        onChanged: onChanged,
        thumbColor: const WidgetStatePropertyAll(islandContent),
        trackColor: WidgetStatePropertyAll(
          value ? const Color(0xff86d67a) : const Color(0xffd4c9b4),
        ),
        trackOutlineColor: WidgetStatePropertyAll(
          value ? const Color(0xff6fba2c) : const Color(0xffc4b89e),
        ),
        trackOutlineWidth: const WidgetStatePropertyAll(2.5),
      ),
    ),
  );
}

class IslandProgress extends StatelessWidget {
  const IslandProgress({super.key, this.value});
  final double? value;
  @override
  Widget build(BuildContext context) => Semantics(
    label: tr(context, "Progress"),
    value: value == null
        ? tr(context, "Working")
        : tr(context, "{0}%", [(value! * 100).round()]),
    child: Container(
      height: 24,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: islandCream,
        borderRadius: BorderRadius.circular(50),
        border: Border.all(color: const Color(0xffe2d6bd), width: 2),
      ),
      padding: const EdgeInsets.all(2),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(50),
        child: LinearProgressIndicator(
          value: value,
          minHeight: 16,
          color: islandTeal,
          backgroundColor: islandContent,
        ),
      ),
    ),
  );
}

class IslandTabs extends StatelessWidget {
  const IslandTabs({
    super.key,
    required this.selected,
    required this.labels,
    required this.icons,
    required this.onChanged,
    this.unread = const {},
  });
  final Map<int, int> unread;
  final int selected;
  final List<String> labels;
  final List<IconData> icons;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Container(
      margin: const EdgeInsets.fromLTRB(8, 2, 8, 4),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: islandContent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xffc4b89e), width: 1.5),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final widths = [
            for (final label in labels) _labelWidth(context, label),
          ];
          final total = widths.fold<double>(0, (sum, w) => sum + w);
          final spare = box.maxWidth > total
              ? (box.maxWidth - total) / labels.length
              : 0.0;
          final items = <Widget>[
            for (var i = 0; i < labels.length; i++)
              SizedBox(
                width: widths[i] + spare,
                child: Semantics(
                  selected: i == selected,
                  button: true,
                  label: (unread[i] ?? 0) > 0
                      ? tr(context, "{0}, {1}", [
                          labels[i],
                          unreadLabel(context, unread[i]!),
                        ])
                      : labels[i],
                  excludeSemantics: true,
                  child: Tooltip(
                    message: labels[i],
                    child: InkWell(
                      key: ValueKey('island-tab-$i'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onChanged(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeInOut,
                              width: 36,
                              height: 28,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: i == selected
                                    ? const Color(0xffbcebe2)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: IslandUnreadBadge(
                                count: unread[i] ?? 0,
                                child: IslandIcon(switch (icons[i]) {
                                  Icons.bluetooth => 'Bluetooth',
                                  Icons.tag => 'Tag',
                                  Icons.chat_bubble_outline => 'Chat',
                                  Icons.forum_outlined => 'RadioTower',
                                  Icons.campaign_outlined => 'Bell',
                                  _ => 'Settings',
                                }, size: 21),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              labels[i],
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: i == selected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: i == selected ? islandInk : islandBody,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ];
          return total <= box.maxWidth
              ? Row(children: items)
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: items),
                );
        },
      ),
    ),
  );
  double _labelWidth(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          fontFamily: 'Nunito',
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return (painter.width + 10).clamp(48, double.infinity);
  }
}

class IslandCollapse extends StatelessWidget {
  const IslandCollapse({
    super.key,
    required this.title,
    required this.children,
    this.initiallyExpanded = false,
    this.unread = 0,
  });
  final String title;
  final int unread;
  final List<Widget> children;
  final bool initiallyExpanded;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(vertical: 8),
    decoration: BoxDecoration(
      color: islandContent,
      borderRadius: BorderRadius.circular(20),
    ),
    child: ExpansionTile(
      initiallyExpanded: initiallyExpanded,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      collapsedShape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          if (unread > 0)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: IslandUnreadBadge(
                count: unread,
                child: const SizedBox(width: 8, height: 8),
              ),
            ),
        ],
      ),
      children: children,
    ),
  );
}

class IslandCard extends StatelessWidget {
  const IslandCard({super.key, required this.child, this.pattern = false});
  final Widget child;
  final bool pattern;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: pattern ? const Color(0xffe6f9f6) : islandContent,
      borderRadius: BorderRadius.circular(20),
      border: pattern
          ? Border.all(color: const Color(0xff82d5bb), width: 1.5)
          : null,
    ),
    child: CustomPaint(painter: pattern ? const _Dots() : null, child: child),
  );
}

/// Animal Island Divider's dashed-brown rhythm, with an optional section label.
class IslandSectionDivider extends StatelessWidget {
  const IslandSectionDivider(this.title, {super.key, this.count});
  final String title;
  final int? count;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 14),
      child: Row(
        children: [
          Flexible(
            child: Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 8),
            IslandTag(tr(context, '{0}', [count])),
          ],
          const SizedBox(width: 12),
          Expanded(
            child: CustomPaint(
              size: const Size(double.infinity, 2),
              painter: _IslandDashedRule(),
            ),
          ),
        ],
      ),
    ),
  );
}

class _IslandDashedRule extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xffc4b89e)
      ..strokeWidth = 2;
    for (double x = 0; x < size.width; x += 12) {
      canvas.drawLine(
        Offset(x, 1),
        Offset((x + 6).clamp(0, size.width), 1),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_IslandDashedRule oldDelegate) => false;
}

/// Warm Skeleton paragraph from the library, for pending radio discovery.
class IslandRadioSkeleton extends StatefulWidget {
  const IslandRadioSkeleton({super.key});
  @override
  State<IslandRadioSkeleton> createState() => _IslandRadioSkeletonState();
}

class _IslandRadioSkeletonState extends State<IslandRadioSkeleton>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      controller.stop();
    } else {
      controller.repeat();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AnimatedBuilder(
      animation: controller,
      builder: (context, _) => ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(-3 + controller.value * 6, 0),
            end: Alignment(-1 + controller.value * 6, 0),
            colors: const [
              Color(0x00fffcf2),
              Color(0x8cfffcf2),
              Color(0x00fffcf2),
            ],
          ).createShader(bounds),
          child: Container(
            color: const Color(0xffeae5db),
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(
                    color: Color(0xffdfd9ce),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 16,
                        decoration: BoxDecoration(
                          color: const Color(0xffdfd9ce),
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      const SizedBox(height: 10),
                      FractionallySizedBox(
                        widthFactor: .6,
                        child: Container(
                          height: 16,
                          decoration: BoxDecoration(
                            color: const Color(0xffdfd9ce),
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Dots extends CustomPainter {
  const _Dots();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0x2e82d5bb);
    for (double y = 0; y < size.height; y += 28) {
      for (double x = 0; x < size.width; x += 28) {
        canvas.drawCircle(Offset(x, y), 1.5, paint);
      }
    }
    paint.color = const Color(0x1f82d5bb);
    for (double y = 7; y < size.height; y += 14) {
      for (double x = 7; x < size.width; x += 14) {
        canvas.drawCircle(Offset(x, y), 1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dots oldDelegate) => false;
}

class IslandUpload extends StatelessWidget {
  const IslandUpload({
    super.key,
    required this.label,
    required this.description,
    required this.onPressed,
  });
  final String label, description;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: const Color(0xfffffdf7),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xffd4c9b4), width: 1.5),
    ),
    child: Column(
      children: [
        const IslandIcon('Upload', size: 40),
        const SizedBox(height: 10),
        Text(description, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.file_open_outlined),
          label: Text(label),
        ),
      ],
    ),
  );
}

void islandNotify(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      backgroundColor: const Color(0xfffffdf7),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isError ? const Color(0xffc94444) : const Color(0xff82d5bb),
          width: 2,
        ),
      ),
      content: Row(
        children: [
          const IslandAvatar(icon: Icons.notifications_outlined, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: islandInk,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Text and actions stay inside the safe area of the curved modal outline.
class IslandDialog extends StatelessWidget {
  const IslandDialog({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
    this.scrollable = true,
  });
  final Widget title, content;
  final List<Widget> actions;
  final bool scrollable;

  @override
  Widget build(BuildContext context) => AlertDialog(
    constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    scrollable: scrollable,
    titlePadding: const EdgeInsets.fromLTRB(36, 34, 36, 18),
    contentPadding: const EdgeInsets.fromLTRB(32, 0, 32, 20),
    actionsPadding: const EdgeInsets.fromLTRB(32, 0, 32, 30),
    title: DefaultTextStyle.merge(
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        height: 1.2,
      ),
      child: SizedBox(width: double.infinity, child: title),
    ),
    contentTextStyle: Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(height: 1.5),
    content: content,
    actionsAlignment: MainAxisAlignment.center,
    actionsOverflowAlignment: OverflowBarAlignment.center,
    actionsOverflowButtonSpacing: 8,
    actions: actions,
  );
}

class IslandUnreadBadge extends StatelessWidget {
  const IslandUnreadBadge({
    super.key,
    required this.count,
    required this.child,
  });
  final int count;
  final Widget child;
  @override
  Widget build(BuildContext context) => Badge(
    isLabelVisible: count > 0,
    label: Text(count > 99 ? tr(context, "99+") : tr(context, "{0}", [count])),
    backgroundColor: const Color(0xffb84c45),
    textColor: Colors.white,
    textStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
    child: child,
  );
}
