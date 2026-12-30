import '../l10n/ui_strings.dart';
import 'heatmap_layer.dart';
import '../application/miohere.dart';
import '../domain/tag_heatmap.dart';
import '../application/user_error.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import '../platform/tmap.dart';
import '../platform/companion.dart';
import '../protocol/handheld_map.dart';
import 'island_components.dart';
import 'poi_search.dart';
import 'map_poi_layout.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../platform/offline_map.dart';

class _LocalTiles extends TileProvider {
  _LocalTiles(this.map);
  final LocalMap map;
  static final empty = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYGBgAAAABQABpfZFQAAAAABJRU5ErkJggg==',
  );
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _MapImage(map, coordinates.x, coordinates.y, coordinates.z);
}

class _MapImage extends ImageProvider<_MapImage> {
  const _MapImage(this.map, this.x, this.y, this.z);
  final LocalMap map;
  final int x, y, z;
  @override
  Future<_MapImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(_MapImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: () async {
          final bytes = await map.readTile(x, y, z) ?? _LocalTiles.empty;
          return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
        }(),
        scale: 1,
      );
  @override
  bool operator ==(Object other) =>
      other is _MapImage &&
      identical(other.map, map) &&
      other.x == x &&
      other.y == y &&
      other.z == z;
  @override
  int get hashCode => Object.hash(map, x, y, z);
}

class OfflineMapPage extends StatefulWidget {
  const OfflineMapPage({
    super.key,
    this.radioPosition,
    this.maps,
    this.app,
    this.showPrivacy = false,
  });
  final MioHere? app;
  final bool showPrivacy;
  final LatLng? radioPosition;
  final OfflineMaps? maps;
  @override
  State<OfflineMapPage> createState() => _OfflineMapPageState();
}

class _OfflineMapPageState extends State<OfflineMapPage> {
  late final OfflineMaps repository;
  var controller = MapController();
  LocalMap? map;
  LatLng? phone;
  String? positionLabel;
  String? error;
  bool busy = true;
  double zoom = 12;
  int generation = 0;
  List<MapPoi> pois = [];
  Timer? poiDebounce;
  int poiRequest = 0;
  String? heatTag;
  HeatCell? previewArea;
  Timer? heatRefresh;

  @override
  void initState() {
    super.initState();
    widget.app?.addListener(refreshHeatmap);
    heatRefresh = Timer.periodic(
      const Duration(seconds: 30),
      (_) => refreshHeatmap(),
    );
    repository = widget.maps ?? OfflineMaps();
    unawaited(
      load(repository.open).then((_) async {
        if (widget.showPrivacy && widget.app != null && mounted) {
          await heatmapSettings();
        }
      }),
    );
  }

  @override
  void dispose() {
    widget.app?.removeListener(refreshHeatmap);
    heatRefresh?.cancel();
    poiDebounce?.cancel();
    controller.dispose();
    map?.dispose();
    super.dispose();
  }

  void refreshHeatmap() {
    if (mounted) setState(() {});
  }

  Future<void> heatmapSettings() async {
    final app = widget.app!;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ListenableBuilder(
          listenable: app,
          builder: (_, _) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: LText(
                    "Heatmap privacy",
                    style: Theme.of(sheet).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                if (app.online && !app.heatmapRadioReady)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: LText(
                      "Update your radio firmware to receive and contribute Tag heatmap areas.",
                    ),
                  ),
                const LText(
                  "This is an approximate location used for the Tag heatmap to protect your privacy. Others see an area at least 1 km across, not your accurate position.",
                ),
                const SizedBox(height: 12),
                const LText(
                  "Contributing is off by default. Only a coarse area and your public tags are sent. No precise coordinates or individual location markers are shared.",
                ),
                const SizedBox(height: 12),
                IslandSwitchTile(
                  title: const LText("Contribute to Tag heatmap"),
                  value: app.contributeHeatmap,
                  onChanged: (enabled) async {
                    try {
                      await app.setHeatmapContribution(enabled);
                      if (enabled && sheet.mounted) {
                        Navigator.pop(sheet);
                        await locate();
                      }
                    } catch (e) {
                      if (mounted) setState(() => error = userError(e));
                    }
                  },
                ),
                DropdownButtonFormField<int>(
                  initialValue: app.heatmapScale,
                  decoration: InputDecoration(
                    labelText: tr(context, "Approximate area size"),
                  ),
                  items: [
                    for (var i = 0; i < HeatCell.scalesKm.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: LText(
                          "{0} km areas",
                          args: [HeatCell.scalesKm[i]],
                        ),
                      ),
                  ],
                  onChanged: (value) async {
                    if (value == null) return;
                    try {
                      await app.setHeatmapScale(value);
                    } catch (e) {
                      if (mounted) setState(() => error = userError(e));
                    }
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  app.heatmapHasFreshArea
                      ? tr(
                          context,
                          "Approximate area ready. Contribution runs while Tag discovery is on.",
                        )
                      : tr(
                          context,
                          "Refresh your approximate area before contributing. A location expires after 15 minutes.",
                        ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.my_location),
                  label: const LText("Refresh approximate area"),
                  onPressed: () {
                    Navigator.pop(sheet);
                    locate();
                  },
                ),
                if (!app.discovering)
                  TextButton(
                    onPressed: !app.online || app.selectedTags.isEmpty
                        ? null
                        : () async {
                            try {
                              await app.toggleDiscovery();
                            } catch (e) {
                              if (mounted) setState(() => error = userError(e));
                            }
                          },
                    child: const LText("Start Tag discovery"),
                  ),
                const SizedBox(height: 12),
                const LText(
                  "Turning contribution off withdraws your previous area when the radio is connected. Unrefreshed contributions expire after 15 minutes.",
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> load(Future<LocalMap> Function() operation) async {
    if (mounted) {
      setState(() {
        busy = true;
        error = null;
      });
    }
    try {
      final next = await operation();
      if (!mounted) {
        next.dispose();
        return;
      }
      final previous = map;
      final previousController = controller;
      setState(() {
        controller = MapController();
        map = next;
        zoom = 12.clamp(next.minZoom, next.maxZoom).toDouble();
        generation++;
        pois = [];
        poiRequest++;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        previous?.dispose();
        previousController.dispose();
      });
    } catch (e) {
      if (mounted) {
        setState(() => error = userError(e));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> manageMaps() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LText(
                "Offline map library",
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              IslandCard(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IslandTag(
                        map?.tmap != null
                            ? tr(context, "TMAP package")
                            : tr(context, "Saved map"),
                        icon: Icons.map_outlined,
                      ),
                      const SizedBox(height: 10),
                      Text(map?.name ?? tr(context, "No active map")),
                      if (map?.tmap != null)
                        LText(
                          "{0} saved places · Offline name search",
                          args: [map!.tmap!.metadata[6].toInt()],
                        ),
                      const SizedBox(height: 8),
                      const LText(
                        "Helsinki region z10–14. Central Helsinki z15–16; other areas use the saved overview at higher zoom.",
                      ),
                    ],
                  ),
                ),
              ),
              IslandUpload(
                label: tr(context, "Choose offline map"),
                description: tr(
                  context,
                  "TMAP · a single package with the map and searchable places. Raster MBTiles and legacy JSON are also supported.",
                ),
                onPressed: () {
                  Navigator.pop(sheetContext);
                  importMap();
                },
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  load(repository.useBundled);
                },
                child: const LText("Use bundled Helsinki map"),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> importMap() async {
    final selected = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['tmap', 'mbtiles', 'json'],
      allowMultiple: false,
    );
    if (selected == null || !mounted) return;
    final path = selected.files.single.path;
    if (path != null) await load(() => repository.import(path));
  }

  Future<void> locate() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError(
          'Enable phone location services to show your position',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError(
          'Location permission is needed to calculate your approximate heatmap area',
        );
      }
      final cached =
          await Geolocator.getLastKnownPosition() ??
          (Platform.isAndroid
              ? await Geolocator.getLastKnownPosition(
                  forceAndroidLocationManager: true,
                )
              : null);
      void display(Position p, bool lastKnown) {
        if (!mounted) return;
        final area = HeatCell.fromPosition(
          p.latitude,
          p.longitude,
          scale: widget.app?.heatmapScale ?? 0,
        );
        final point = widget.app == null
            ? LatLng(p.latitude, p.longitude)
            : LatLng(area.latitude, area.longitude);
        if (!lastKnown && widget.app?.contributeHeatmap == true) {
          unawaited(
            widget.app!.updateHeatmapArea(p.latitude, p.longitude).catchError((
              Object e,
            ) {
              if (mounted) setState(() => error = userError(e));
            }),
          );
        }
        final timestamp = formatPhoneTime(
          context,
          p.timestamp.millisecondsSinceEpoch,
        );
        setState(() {
          phone = point;
          previewArea = area;
          positionLabel = widget.app == null
              ? tr(
                  context,
                  lastKnown
                      ? 'Last known position · {0} · ±{1} m'
                      : 'GPS fix · {0} · ±{1} m',
                  [timestamp, p.accuracy.round()],
                )
              : tr(
                  context,
                  'Approximate {0} km area · protects your privacy · {1}',
                  [area.sizeKm, timestamp],
                );
        });
        controller.move(point, zoom);
      }

      if (cached != null) display(cached, true);
      try {
        final position = await Geolocator.getCurrentPosition(
          locationSettings: Platform.isAndroid
              ? AndroidSettings(
                  forceLocationManager: true,
                  accuracy: LocationAccuracy.low,
                  timeLimit: const Duration(seconds: 20),
                )
              : const LocationSettings(
                  accuracy: LocationAccuracy.low,
                  timeLimit: Duration(seconds: 20),
                ),
        );
        display(position, false);
      } on TimeoutException {
        if (cached == null) {
          throw StateError(
            'No location fix yet. Try again outdoors; the offline map remains available.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = userError(e));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void refreshPois(MapCamera camera) {
    poiDebounce?.cancel();
    final request = ++poiRequest;
    final native = map?.tmap;
    if (native == null) return;
    final b = camera.visibleBounds;
    poiDebounce = Timer(const Duration(milliseconds: 200), () async {
      try {
        final found = await native.pois([b.west, b.south, b.east, b.north]);
        if (mounted && request == poiRequest) {
          setState(() => pois = arrangeMapPois(found, camera));
        }
      } catch (e) {
        if (mounted && request == poiRequest) {
          setState(() => error = userError(e));
        }
      }
    });
  }

  void showPoi(MapPoi poi) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IslandTag(
              poi.categoryName.isEmpty
                  ? tr(context, "Saved POI")
                  : poi.categoryName,
              icon: Icons.place_outlined,
            ),
            const SizedBox(height: 12),
            Text(
              poi.name.isEmpty ? tr(context, "Unnamed place") : poi.name,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            LText(
              "{0}, {1}",
              args: [
                poi.point.latitude.toStringAsFixed(6),
                poi.point.longitude.toStringAsFixed(6),
              ],
            ),
            const SizedBox(height: 8),
            const LText("From the offline map package · OpenStreetMap"),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                controller.move(
                  poi.point,
                  16.clamp(map!.minZoom, map!.maxZoom).toDouble(),
                );
              },
              child: const LText("Show on map"),
            ),
          ],
        ),
      ),
    ),
  );
  bool transferring = false;
  Future<void> copySheet(Companion radio) async {
    final source = map?.tmap;
    if (source == null || transferring || busy) return;
    final centre = controller.camera.center;
    final sheet = HandheldMap(centre, detail: controller.camera.zoom >= 14);
    var confirmed = false;
    setState(() => transferring = true);
    try {
      await radio.copyMapSheet(() async {
        confirmed =
            await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const LText(
                  'Copy area to T9',
                  textAlign: TextAlign.center,
                ),
                content: const LText(
                  'Copy a map around the screen centre and up to 32 public places to your paired T9? This replaces the previous map. It stays in memory until power off. No GPS fix or messages are copied.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const LText('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const LText('Copy area to T9'),
                  ),
                ],
              ),
            ) ??
            false;
        if (!confirmed || !mounted || map?.tmap != source) return null;
        final data = await sheet.fromTmap(source);
        if (!mounted || map?.tmap != source) {
          throw StateError('Map changed');
        }
        return data;
      });
      if (mounted && confirmed && map?.tmap == source) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: LText('Map copied. Open Offline map on the T9.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: LText(
              'Map not confirmed. Check Bluetooth and choose an area inside the saved map.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => transferring = false);
    }
  }

  Future<void> searchPois() async {
    final native = map?.tmap;
    if (native == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PoiSearch(
        native: native,
        bounds: map!.bounds,
        onSelect: (poi) {
          Navigator.pop(context);
          controller.move(
            poi.point,
            16.clamp(map!.minZoom, map!.maxZoom).toDouble(),
          );
          showPoi(poi);
        },
      ),
    );
  }

  Color roadColor(String kind) => switch (kind) {
    'motorway' || 'trunk' => const Color(0xffd9a25b),
    'primary' || 'secondary' => const Color(0xffedc87d),
    _ => const Color(0xffffffff),
  };
  double roadWidth(String kind) => switch (kind) {
    'motorway' || 'trunk' => 4,
    'primary' || 'secondary' => 3,
    _ => 1.5,
  };

  @override
  Widget build(BuildContext context) {
    final data = map;
    final app = widget.app;
    final radio = app?.radio;
    final mapRadio =
        radio is Companion &&
            radio.supportsHandheldMap &&
            app?.isDemo == false &&
            data?.tmap != null
        ? radio
        : null;
    final heatTags = ({
      ...app?.tags ?? <String>{},
      ...app?.heatmap.tags(DateTime.now()) ?? <String>{},
    }.toList()..sort());
    final selectedTag = heatTags.contains(heatTag)
        ? heatTag
        : heatTags.firstOrNull;
    final heatAreas = selectedTag == null || app == null
        ? <HeatArea>[]
        : app.heatmap.areas(selectedTag, DateTime.now());
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.app == null
              ? tr(context, "Offline map")
              : tr(context, "Tag heatmap"),
        ),
        actions: [
          if (widget.app != null)
            IconButton(
              onPressed: heatmapSettings,
              icon: const Icon(Icons.privacy_tip_outlined),
              tooltip: tr(context, "Heatmap privacy"),
            ),
          if (map?.tmap != null)
            IconButton(
              onPressed: searchPois,
              icon: const Icon(Icons.search),
              tooltip: tr(context, "Search offline places"),
            ),
          if (app != null)
            PopupMenuButton<String>(
              tooltip: tr(context, "Map tools"),
              enabled: !busy && !transferring,
              onSelected: (value) {
                if (value == 't9' && mapRadio != null) {
                  copySheet(mapRadio);
                  return;
                }
                if (value == 'import') {
                  manageMaps();
                } else if (value == 'bundled') {
                  load(repository.useBundled);
                } else if (heatAreas.isNotEmpty) {
                  final points = [
                    for (final area in heatAreas) ...[
                      LatLng(area.cell.south, area.cell.west),
                      LatLng(area.cell.north, area.cell.east),
                    ],
                  ];
                  controller.fitCamera(
                    CameraFit.bounds(
                      bounds: LatLngBounds.fromPoints(points),
                      padding: const EdgeInsets.all(48),
                    ),
                  );
                }
              },
              itemBuilder: (_) => [
                if (mapRadio != null)
                  const PopupMenuItem(
                    value: 't9',
                    child: LText('Copy area to T9'),
                  ),
                const PopupMenuItem(
                  value: 'import',
                  child: LText("Import offline map"),
                ),
                const PopupMenuItem(
                  value: 'bundled',
                  child: LText("Use bundled Helsinki map"),
                ),
                if (heatAreas.isNotEmpty)
                  const PopupMenuItem(
                    value: 'heat',
                    child: LText("Show tag heat areas"),
                  ),
              ],
            )
          else ...[
            IconButton(
              onPressed: busy ? null : manageMaps,
              icon: const Icon(Icons.file_open_outlined),
              tooltip: tr(context, "Import offline map"),
            ),
            IconButton(
              onPressed: busy ? null : () => load(repository.useBundled),
              icon: const Icon(Icons.map_outlined),
              tooltip: tr(context, "Use bundled Helsinki map"),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          if (app != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(selectedTag),
                    initialValue: selectedTag,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr(context, "Tag")),
                    hint: const LText("Add or discover a tag"),
                    items: [
                      for (final tag in heatTags)
                        DropdownMenuItem(
                          value: tag,
                          child: LText("#{0}", args: [tag]),
                        ),
                    ],
                    onChanged: (value) => setState(() => heatTag = value),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    heatAreas.isEmpty
                        ? tr(context, "No recent heat · last 15 minutes")
                        : tr(
                            context,
                            heatAreas.length == 1
                                ? '1 active area · last 15 minutes'
                                : '{0} active areas · last 15 minutes',
                            [heatAreas.length],
                          ),
                  ),
                  const SizedBox(height: 4),
                  const LText(
                    "Approximate areas · not accurate positions · 1 km minimum",
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          if (busy || transferring) const IslandProgress(),
          if (error != null)
            MaterialBanner(
              content: Text(tr(context, error!)),
              actions: [
                TextButton(
                  onPressed: () => setState(() => error = null),
                  child: const LText("Dismiss"),
                ),
              ],
            ),
          if (data != null && app == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: LText(
                "{0} · Saved on this phone · No network needed",
                args: [data.name],
              ),
            ),
          Expanded(
            child: data == null
                ? Center(
                    child: busy
                        ? const LText("Loading offline map…")
                        : FilledButton(
                            onPressed: () => load(repository.useBundled),
                            child: const LText("Open bundled map"),
                          ),
                  )
                : Stack(
                    children: [
                      FlutterMap(
                        key: ValueKey(generation),
                        mapController: controller,
                        options: MapOptions(
                          initialCenter: data.center,
                          initialZoom: zoom,
                          minZoom: data.minZoom,
                          maxZoom: data.maxZoom,
                          backgroundColor: const Color(0xffe8ecdf),
                          onMapReady: () => refreshPois(controller.camera),
                          onPositionChanged: (camera, gesture) {
                            refreshPois(camera);
                            if (gesture) zoom = camera.zoom;
                          },
                        ),
                        children: [
                          if (data.raster)
                            TileLayer(
                              tileProvider: _LocalTiles(data),
                              minNativeZoom: data.minZoom.toInt(),
                              maxNativeZoom: data.maxZoom.toInt(),
                            )
                          else ...[
                            PolygonLayer(
                              polygons: [
                                for (final f in data.features)
                                  if ((f.kind == 'water' || f.kind == 'park') &&
                                      f.points.length >= 4)
                                    Polygon(
                                      points: f.points,
                                      color: f.kind == 'water'
                                          ? const Color(0xffa9d5e2)
                                          : const Color(0xffbed4ae),
                                      borderStrokeWidth: 0,
                                    ),
                              ],
                            ),
                            PolylineLayer(
                              polylines: [
                                for (final f in data.features)
                                  if (f.kind != 'water' &&
                                      f.kind != 'park' &&
                                      f.kind != 'place' &&
                                      f.points.length >= 2)
                                    Polyline(
                                      points: f.points,
                                      strokeWidth: roadWidth(f.kind),
                                      color: roadColor(f.kind),
                                      borderStrokeWidth: 0.4,
                                      borderColor: const Color(0xffb9b8ab),
                                    ),
                              ],
                            ),
                            MarkerLayer(
                              markers: [
                                for (final f in data.features)
                                  if (f.kind == 'place' && f.name.isNotEmpty)
                                    Marker(
                                      point: f.points.first,
                                      width: 110,
                                      height: 30,
                                      child: Center(
                                        child: Text(
                                          f.name,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            shadows: [
                                              Shadow(
                                                color: Colors.white,
                                                blurRadius: 3,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                              ],
                            ),
                          ],
                          if (app != null && previewArea != null)
                            PolygonLayer(
                              polygons: [
                                Polygon(
                                  points: [
                                    LatLng(
                                      previewArea!.south,
                                      previewArea!.west,
                                    ),
                                    LatLng(
                                      previewArea!.north,
                                      previewArea!.west,
                                    ),
                                    LatLng(
                                      previewArea!.north,
                                      previewArea!.east,
                                    ),
                                    LatLng(
                                      previewArea!.south,
                                      previewArea!.east,
                                    ),
                                  ],
                                  color: Colors.transparent,
                                  borderColor: const Color(0xff16887b),
                                  borderStrokeWidth: 2,
                                ),
                              ],
                            ),
                          if (app != null) TagHeatLayer(areas: heatAreas),
                          MarkerLayer(
                            markers: [
                              for (final poi in pois)
                                Marker(
                                  point: poi.point,
                                  width: 150,
                                  height: 44,
                                  child: GestureDetector(
                                    onTap: () => showPoi(poi),
                                    child: Semantics(
                                      button: true,
                                      label: tr(context, "Place: {0}", [
                                        poi.name,
                                      ]),
                                      child: Column(
                                        children: [
                                          const Icon(
                                            Icons.place,
                                            size: 18,
                                            color: Color(0xff794f27),
                                          ),
                                          if (poi.name.isNotEmpty)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xfffffdf7),
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: Text(
                                                poi.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (widget.app == null &&
                                  widget.radioPosition != null) ...[
                                for (final p in [widget.radioPosition!])
                                  Marker(
                                    point: p,
                                    width: 42,
                                    height: 42,
                                    child: Tooltip(
                                      message: tr(
                                        context,
                                        "Stored radio position",
                                      ),
                                      child: Icon(
                                        Icons.radio,
                                        color: Colors.deepOrange,
                                        size: 32,
                                      ),
                                    ),
                                  ),
                              ],
                              if (widget.app == null && phone != null)
                                Marker(
                                  point: phone!,
                                  width: 42,
                                  height: 42,
                                  child: Tooltip(
                                    message: tr(
                                      context,
                                      "Phone position · local only",
                                    ),
                                    child: Icon(
                                      Icons.my_location,
                                      color: Colors.blue,
                                      size: 32,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                      Positioned(
                        right: 12,
                        top: 12,
                        child: Column(
                          children: [
                            FloatingActionButton.small(
                              heroTag: 'zoom-in',
                              onPressed: () {
                                zoom = (controller.camera.zoom + 1).clamp(
                                  data.minZoom,
                                  data.maxZoom,
                                );
                                controller.move(controller.camera.center, zoom);
                              },
                              tooltip: tr(context, "Zoom in"),
                              child: const Icon(Icons.add),
                            ),
                            const SizedBox(height: 8),
                            FloatingActionButton.small(
                              heroTag: 'zoom-out',
                              onPressed: () {
                                zoom = (controller.camera.zoom - 1).clamp(
                                  data.minZoom,
                                  data.maxZoom,
                                );
                                controller.move(controller.camera.center, zoom);
                              },
                              tooltip: tr(context, "Zoom out"),
                              child: const Icon(Icons.remove),
                            ),
                            const SizedBox(height: 8),
                            FloatingActionButton.small(
                              heroTag: 'coverage',
                              onPressed: () => controller.fitCamera(
                                CameraFit.bounds(
                                  bounds: LatLngBounds(
                                    LatLng(data.bounds[1], data.bounds[0]),
                                    LatLng(data.bounds[3], data.bounds[2]),
                                  ),
                                  padding: const EdgeInsets.all(32),
                                ),
                              ),
                              tooltip: tr(context, "Show map coverage"),
                              child: const Icon(Icons.crop_free),
                            ),
                            const SizedBox(height: 8),
                            FloatingActionButton.small(
                              heroTag: 'locate',
                              onPressed: busy ? null : locate,
                              tooltip: widget.app == null
                                  ? tr(context, "Show phone position")
                                  : tr(context, "Show approximate area"),
                              child: const Icon(Icons.my_location),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: Material(
                          color: Colors.white.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (app != null)
                                  const Padding(
                                    padding: EdgeInsets.only(bottom: 6),
                                    child: HeatGradientLegend(),
                                  ),
                                LText(
                                  "{0}{1}{2}",
                                  args: [
                                    data.attribution,
                                    app == null
                                        ? tr(
                                            context,
                                            "\nWGS84 · Outside saved coverage has no map detail",
                                          )
                                        : tr(context, ""),
                                    positionLabel == null
                                        ? tr(context, "")
                                        : tr(context, "\n{0}", [positionLabel]),
                                  ],
                                  style: const TextStyle(fontSize: 10),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
