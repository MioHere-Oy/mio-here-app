import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../application/miohere.dart';
import '../domain/node_avatar.dart';
import '../l10n/ui_strings.dart';
import 'island_components.dart';

Future<void> chooseNodeAvatar(BuildContext context, MioHere app) async {
  final selected = await showDialog<int>(
    context: context,
    builder: (_) => _AvatarPicker(selected: app.avatarId),
  );
  if (selected != null) await app.setNodeAvatar(selected);
}

class _AvatarPicker extends StatefulWidget {
  const _AvatarPicker({required this.selected});
  final int selected;
  @override
  State<_AvatarPicker> createState() => _AvatarPickerState();
}

class _AvatarPickerState extends State<_AvatarPicker> {
  String query = '', category = '';
  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final finnish = Localizations.localeOf(context).languageCode == 'fi';
    final matches = <int>[
      for (var i = 0; i < nodeAvatars.length; i++)
        if ((category.isEmpty || nodeAvatarGroups[i] == category) &&
            (query.isEmpty ||
                '${nodeAvatars[i]} ${nodeAvatarNamesEn[i]} ${nodeAvatarNamesFi[i]} ${nodeAvatarKeywordsFi[i]}'
                    .toLowerCase()
                    .contains(query)))
          i,
    ];
    return IslandDialog(
      title: const LText('Emoji avatar'),
      content: SizedBox(
        width: 360,
        height: math.min(MediaQuery.sizeOf(context).height * .55, 480),
        child: Column(
          children: [
            TextField(
              controller: search,
              decoration: InputDecoration(
                labelText: tr(context, 'Search emoji'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (value) =>
                  setState(() => query = value.trim().toLowerCase()),
            ),
            DropdownButtonFormField<String>(
              initialValue: category,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr(context, 'Category')),
              items: [
                DropdownMenuItem(value: '', child: LText('All emoji')),
                for (final group in nodeAvatarGroups.toSet())
                  DropdownMenuItem(value: group, child: LText(group)),
              ],
              onChanged: (value) => setState(() => category = value!),
            ),
            const SizedBox(height: 8),
            LText('Avatars: {0}', args: [matches.length]),
            const SizedBox(height: 8),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: LText('No matching emoji'))
                  : GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 54,
                            mainAxisSpacing: 2,
                            crossAxisSpacing: 2,
                          ),
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final id = matches[index],
                            name = finnish
                                ? nodeAvatarNamesFi[matches[index]]
                                : nodeAvatarNamesEn[matches[index]];
                        return Semantics(
                          selected: widget.selected == id,
                          label: name,
                          child: Tooltip(
                            message: name,
                            child: IconButton(
                              onPressed: () => Navigator.pop(context, id),
                              style: IconButton.styleFrom(
                                backgroundColor: widget.selected == id
                                    ? Theme.of(
                                        context,
                                      ).colorScheme.primaryContainer
                                    : null,
                              ),
                              icon: id == 0
                                  ? const Icon(Icons.radio_outlined)
                                  : Text(
                                      nodeAvatars[id],
                                      textScaler: TextScaler.noScaling,
                                      style: const TextStyle(fontSize: 26),
                                    ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const LText('Cancel'),
        ),
      ],
    );
  }
}
