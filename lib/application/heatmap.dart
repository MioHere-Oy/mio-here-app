part of 'miohere.dart';

extension HeatmapContribution on MioHere {
  bool get heatmapRadioReady =>
      radio is HeatmapRadio && (radio as HeatmapRadio).supportsHeatmap;
  bool get heatmapHasFreshArea =>
      _heatCell != null &&
      _heatFix != null &&
      !DateTime.now().difference(_heatFix!).isNegative &&
      DateTime.now().difference(_heatFix!) < TagHeatmap.lifetime;
  Future<void> setHeatmapContribution(bool enabled) async {
    if (enabled && online && !heatmapRadioReady) {
      throw StateError('Update the radio firmware to use the Tag heatmap');
    }
    contributeHeatmap = enabled;
    if (!enabled) {
      _heatCell = null;
      _heatFix = null;
      _heatWithdrawPending = true;
    }
    if (_heatWithdrawPending) await store.setInt('heatmap-withdraw', 1);
    await store.setInt('heatmap-contribute', enabled ? 1 : 0);
    notifyInboxState();
    if (online && (discovering || _heatWithdrawPending)) {
      final slot = await _channel(discoveryChannel);
      await _announceHeatmap(slot, discovering);
    }
  }

  Future<void> setHeatmapScale(int scale) async {
    if (scale < 0 || scale >= HeatCell.scalesKm.length) {
      throw const FormatException('Choose a heatmap area of at least 1 km');
    }
    if (heatmapScale == scale) return;
    heatmapScale = scale;
    _heatCell = null;
    _heatFix = null;
    _heatWithdrawPending = true;
    await store.setInt('heatmap-withdraw', 1);
    await store.setInt('heatmap-scale', scale);
    notifyInboxState();
    if (online) await _announceHeatmap(await _channel(discoveryChannel), false);
  }

  Future<void> updateHeatmapArea(double latitude, double longitude) async {
    // Quantize immediately. Neither raw coordinate is retained or written to storage.
    _heatCell = HeatCell.fromPosition(latitude, longitude, scale: heatmapScale);
    _heatFix = DateTime.now();
    notifyInboxState();
    if (contributeHeatmap && discovering && online) {
      await _announceHeatmap(await _channel(discoveryChannel), true);
    }
  }

  Future<void> _announceHeatmap(int slot, bool active) async {
    final tags = selectedTags
        .where((tag) => joined.contains(tag) && !exited.contains(tag))
        .toList();
    final cell =
        active && contributeHeatmap && heatmapHasFreshArea && tags.isNotEmpty
        ? _heatCell
        : null;
    if (cell == null && !_heatWithdrawPending && !contributeHeatmap) return;
    if (cell != null && !heatmapRadioReady) {
      throw StateError('Update the radio firmware to use the Tag heatmap');
    }
    final identity = await _next();
    final packet = HeatContribution(
      identity.sender,
      identity.sequence,
      cell,
      cell == null ? const [] : tags,
    );
    await radio.sendGroup(slot, packet.encode());
    _heatWithdrawPending = false;
    await store.setInt('heatmap-withdraw', 0);
    heatmap.observe(
      identity.sender,
      identity.sequence,
      cell,
      packet.tags,
      DateTime.now(),
    );
    notifyInboxState();
  }
}
