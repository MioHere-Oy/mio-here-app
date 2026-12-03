import 'dart:math' as math;

/// A geographic area; raw phone coordinates are never stored in this object.
class HeatCell {
  const HeatCell(this.scale, this.row, this.column);
  static const scalesKm = [1, 5, 10, 20];
  final int scale, row, column;
  int get sizeKm => scalesKm[scale];
  static int rowsFor(int scale) => (180 * 110.574 / scalesKm[scale]).floor();
  static int columnsFor(int scale, int row) {
    final step = 180 / rowsFor(scale);
    final extreme = math.max(
      (-90 + row * step).abs(),
      (-90 + (row + 1) * step).abs(),
    );
    return math.max(
      1,
      (2 *
              math.pi *
              6356.7523 *
              math.cos(extreme * math.pi / 180) /
              scalesKm[scale])
          .floor(),
    );
  }

  factory HeatCell.fromPosition(
    double latitude,
    double longitude, {
    int scale = 0,
  }) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180 ||
        scale < 0 ||
        scale >= scalesKm.length) {
      throw const FormatException('Invalid heatmap area');
    }
    final rows = rowsFor(scale);
    final row = (((latitude + 90) / 180) * rows).floor().clamp(0, rows - 1);
    final columns = columnsFor(scale, row);
    final col = (((longitude + 180) / 360) * columns).floor().clamp(
      0,
      columns - 1,
    );
    return HeatCell(scale, row, col);
  }
  bool get valid =>
      scale >= 0 &&
      scale < scalesKm.length &&
      row >= 0 &&
      row < rowsFor(scale) &&
      column >= 0 &&
      column < columnsFor(scale, row);
  double get south => -90 + row * 180 / rowsFor(scale);
  double get north => -90 + (row + 1) * 180 / rowsFor(scale);
  double get west => -180 + column * 360 / columnsFor(scale, row);
  double get east => -180 + (column + 1) * 360 / columnsFor(scale, row);
  double get latitude => (south + north) / 2;
  double get longitude => (west + east) / 2;
  String get key => '$scale:$row:$column';
  @override
  bool operator ==(Object other) => other is HeatCell && other.key == key;
  @override
  int get hashCode => Object.hash(scale, row, column);
}

typedef HeatObservation = ({
  HeatCell? cell,
  List<String> tags,
  int sequence,
  DateTime received,
});
typedef HeatArea = ({HeatCell cell, int count, DateTime lastSeen});

class TagHeatmap {
  static const lifetime = Duration(minutes: 15);
  final _latest = <String, HeatObservation>{};
  bool observe(
    String sender,
    int sequence,
    HeatCell? cell,
    List<String> tags,
    DateTime phoneTime,
  ) {
    prune(phoneTime);
    final previous = _latest[sender];
    if (previous != null && previous.sequence >= sequence) return false;
    if (cell != null && (!cell.valid || tags.isEmpty)) return false;
    if (_latest.length >= 1024 && !_latest.containsKey(sender)) {
      final oldest = _latest.entries.reduce(
        (a, b) => a.value.received.isBefore(b.value.received) ? a : b,
      );
      _latest.remove(oldest.key);
    }
    _latest[sender] = (
      cell: cell,
      tags: List.unmodifiable(tags),
      sequence: sequence,
      received: phoneTime,
    );
    return true;
  }

  void prune(DateTime now) => _latest.removeWhere(
    (_, value) =>
        now.difference(value.received).isNegative ||
        now.difference(value.received) >= lifetime,
  );
  Set<String> tags(DateTime now) {
    prune(now);
    return {
      for (final item in _latest.values)
        if (item.cell != null) ...item.tags,
    };
  }

  List<HeatArea> areas(String tag, DateTime now) {
    prune(now);
    final result = <String, HeatArea>{};
    for (final item in _latest.values) {
      final cell = item.cell;
      if (cell == null || !item.tags.contains(tag)) continue;
      final previous = result[cell.key];
      result[cell.key] = (
        cell: cell,
        count: (previous?.count ?? 0) + 1,
        lastSeen: previous == null || item.received.isAfter(previous.lastSeen)
            ? item.received
            : previous.lastSeen,
      );
    }
    return result.values.toList();
  }
}
