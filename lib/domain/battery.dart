/// Voltage-based estimate matching the current T9/T-Echo firmware UI.
/// MeshCore 81dbae5 examples/companion_radio/ui-new/UITask.cpp uses
/// BATT_MIN_MILLIVOLTS=3000 and BATT_MAX_MILLIVOLTS=4200 for these targets.
/// This is a single-cell Li-ion estimate, not a fuel-gauge measurement.
int? batteryPercentage(int? millivolts) {
  if (millivolts == null || millivolts <= 0 || millivolts > 4500) return null;
  return ((millivolts - 3000) * 100 ~/ 1200).clamp(0, 100);
}
