import '../l10n/ui_strings.dart';
import '../application/user_error.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../platform/tmap.dart';
import 'island_components.dart';

class PoiSearch extends StatefulWidget {
  const PoiSearch({
    super.key,
    required this.native,
    required this.bounds,
    required this.onSelect,
  });
  final TmapFile native;
  final List<double> bounds;
  final ValueChanged<MapPoi> onSelect;
  @override
  State<PoiSearch> createState() => _PoiSearchState();
}

class _PoiSearchState extends State<PoiSearch> {
  List<MapPoi> results = [];
  bool busy = false;
  String? error;
  Timer? debounce;
  int request = 0;
  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  void search(String query) {
    debounce?.cancel();
    final version = ++request;
    if (query.trim().isEmpty) {
      setState(() {
        results = [];
        busy = false;
      });
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final found = await widget.native.pois(
          widget.bounds,
          query: query.trim(),
        );
        if (mounted && version == request) setState(() => results = found);
      } catch (e) {
        if (mounted && version == request) setState(() => error = userError(e));
      } finally {
        if (mounted && version == request) setState(() => busy = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      12,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 16,
    ),
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .65,
      child: Column(
        children: [
          TextField(
            autofocus: true,
            onChanged: search,
            decoration: InputDecoration(
              labelText: tr(context, "Search offline places"),
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 12),
          if (busy) const IslandProgress(),
          if (error != null) Text(tr(context, error!)),
          Expanded(
            child: results.isEmpty
                ? IslandNoData(
                    title: tr(context, "Find a saved place"),
                    description: tr(
                      context,
                      "Search names in the TMAP package. No internet connection is needed.",
                    ),
                    icon: Icons.search,
                  )
                : ListView(
                    children: [
                      for (final poi in results)
                        ListTile(
                          leading: const Icon(Icons.place_outlined),
                          title: Text(poi.name),
                          subtitle: LText(
                            "{0}, {1}",
                            args: [
                              poi.point.latitude.toStringAsFixed(5),
                              poi.point.longitude.toStringAsFixed(5),
                            ],
                          ),
                          onTap: () => widget.onSelect(poi),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    ),
  );
}
