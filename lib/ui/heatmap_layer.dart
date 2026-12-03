import '../l10n/ui_strings.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../domain/tag_heatmap.dart';

typedef HeatKernel = ({double x, double y, double sigma, double weight});
const heatGradient = [Color(0xff26b9ac), Color(0xffffd15b), Color(0xffee6454)];

/// Accumulate scalar activity first; colours never substitute for aggregation.
Float32List heatDensity(int width, int height, List<HeatKernel> kernels) {
  final field = Float32List(width * height);
  for (final k in kernels) {
    if (k.sigma <= 0 || k.weight <= 0) continue;
    final radius = 3 * k.sigma;
    final x0 = math.max(0, (k.x - radius).floor()),
        x1 = math.min(width - 1, (k.x + radius).ceil());
    final y0 = math.max(0, (k.y - radius).floor()),
        y1 = math.min(height - 1, (k.y + radius).ceil());
    final denominator = 2 * k.sigma * k.sigma;
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final distance = (x - k.x) * (x - k.x) + (y - k.y) * (y - k.y);
        if (distance <= radius * radius) {
          field[y * width + x] += k.weight * math.exp(-distance / denominator);
        }
      }
    }
  }
  return field;
}

Uint8List heatPixels(Float32List density) {
  final rgba = Uint8List(density.length * 4);
  for (var i = 0; i < density.length; i++) {
    if (density[i] < .01) continue;
    final t = (density[i] / 6).clamp(0.0, 1.0);
    final color = t < .5
        ? Color.lerp(heatGradient[0], heatGradient[1], t * 2)!
        : Color.lerp(heatGradient[1], heatGradient[2], (t - .5) * 2)!;
    final alpha = (math.min(1, density[i] / .65) * 170).round();
    // Flutter's RGBA8888 decoder requires premultiplied colour channels.
    rgba[i * 4] = (color.r * alpha).round();
    rgba[i * 4 + 1] = (color.g * alpha).round();
    rgba[i * 4 + 2] = (color.b * alpha).round();
    rgba[i * 4 + 3] = alpha;
  }
  return rgba;
}

class TagHeatLayer extends StatefulWidget {
  const TagHeatLayer({super.key, required this.areas});
  final List<HeatArea> areas;
  @override
  State<TagHeatLayer> createState() => _TagHeatLayerState();
}

class _TagHeatLayerState extends State<TagHeatLayer> {
  ui.Image? image;
  int? signature;
  int generation = 0;
  void render(MapCamera camera) {
    final token = ++generation;
    final size = camera.nonRotatedSize;
    if (size.isEmpty || widget.areas.isEmpty) return;
    final width = (size.width / 4).ceil().clamp(1, 256),
        height = (size.height / 4).ceil().clamp(1, 384);
    final scaleX = width / size.width, scaleY = height / size.height;
    final kernels = <HeatKernel>[];
    for (final area in widget.areas) {
      final cell = area.cell;
      final center = camera.latLngToScreenOffset(
        LatLng(cell.latitude, cell.longitude),
      );
      final west = camera.latLngToScreenOffset(
        LatLng(cell.latitude, cell.west),
      );
      final north = camera.latLngToScreenOffset(
        LatLng(cell.north.clamp(-85, 85), cell.longitude),
      );
      // Smoothing is derived entirely from the coarse cell, never a user's fix.
      final sigma = math.max(
        2.0,
        math.max((center - west).distance, (center - north).distance) *
            1.2 *
            math.min(scaleX, scaleY),
      );
      kernels.add((
        x: center.dx * scaleX,
        y: center.dy * scaleY,
        sigma: sigma,
        weight: area.count.toDouble(),
      ));
    }
    final pixels = heatPixels(heatDensity(width, height, kernels));
    ui.decodeImageFromPixels(pixels, width, height, ui.PixelFormat.rgba8888, (
      next,
    ) {
      if (!mounted || token != generation) {
        next.dispose();
        return;
      }
      final previous = image;
      setState(() => image = next);
      if (previous != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
      }
    });
  }

  @override
  void dispose() {
    generation++;
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final next = Object.hash(
      camera,
      Object.hashAll(widget.areas.map((a) => Object.hash(a.cell, a.count))),
    );
    if (signature != next) {
      signature = next;
      render(camera);
    }
    return IgnorePointer(
      child: Semantics(
        label: tr(context, "Smoothed Tag heatmap"),
        child: SizedBox.expand(
          child: widget.areas.isEmpty
              ? null
              : CustomPaint(painter: _HeatPainter(image)),
        ),
      ),
    );
  }
}

class _HeatPainter extends CustomPainter {
  const _HeatPainter(this.image);
  final ui.Image? image;
  @override
  void paint(Canvas canvas, Size size) {
    final current = image;
    if (current != null) {
      canvas.drawImageRect(
        current,
        Rect.fromLTWH(
          0,
          0,
          current.width.toDouble(),
          current.height.toDouble(),
        ),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.high,
      );
    }
  }

  @override
  bool shouldRepaint(_HeatPainter oldDelegate) => image != oldDelegate.image;
}

class HeatGradientLegend extends StatelessWidget {
  const HeatGradientLegend({super.key});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const LText("Low", style: TextStyle(fontSize: 10)),
      const SizedBox(width: 8),
      Expanded(
        child: Container(
          height: 8,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: const LinearGradient(colors: heatGradient),
          ),
        ),
      ),
      const SizedBox(width: 8),
      const LText("High", style: TextStyle(fontSize: 10)),
    ],
  );
}
