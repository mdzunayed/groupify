/// Battery saving while sharing a location ([ADR-035](../../../docs/01-architecture/architecture-decisions/ADR-035-adaptive-foreground-location-policy.md)).
///
/// Sharing starts at full accuracy. Three credible readings in a row at 0.5 m/s or slower switch to the saving profile:
/// balanced accuracy and about one reading a minute. One credible reading of 3 m/s or more, or two in a row of 2 m/s or
/// more, switch back at once. After three minutes of saving, a full-accuracy watch checks for movement even if no reading
/// arrived, and a 60-second guard stops it from dropping straight back. Missing, negative or very uncertain readings
/// never lower accuracy. The values are review defaults, not measured battery results.
class AdaptiveLocation {
  const AdaptiveLocation._(this.saving, this._slow, this._fast, this._changedAt);

  /// Full accuracy, as at every explicit start.
  static const initial = AdaptiveLocation._(false, 0, 0, null);

  /// Whether the battery-saving profile is on.
  final bool saving;
  final int _slow;
  final int _fast;
  final DateTime? _changedAt;

  static const probeAfter = Duration(minutes: 3);
  static const guard = Duration(seconds: 60);

  /// Whether it is time to check for movement at full accuracy.
  bool shouldProbe(DateTime now) => saving && _changedAt != null && now.difference(_changedAt) >= probeAfter;

  /// Full accuracy again, after a probe, with the guard running from [now].
  static AdaptiveLocation probing(DateTime now) => AdaptiveLocation._(false, 0, 0, now);

  /// The state after a reading with [speedMps] (null when the device gave none) and [accuracyM].
  AdaptiveLocation next(double? speedMps, double accuracyM, DateTime now) {
    if (speedMps == null || !speedMps.isFinite || speedMps < 0 || !accuracyM.isFinite || accuracyM < 0 || accuracyM > 200) {
      return AdaptiveLocation._(saving, 0, 0, _changedAt);
    }
    final slow = speedMps <= 0.5 && accuracyM <= 50 ? _slow + 1 : 0;
    final fast = speedMps >= 2 ? _fast + 1 : 0;
    final settled = _changedAt == null || now.difference(_changedAt) >= guard;
    if (!saving && slow >= 3 && settled) return AdaptiveLocation._(true, 0, 0, now);
    if (saving && (speedMps >= 3 || fast >= 2)) return AdaptiveLocation._(false, 0, 0, now);
    return AdaptiveLocation._(saving, slow, fast, _changedAt);
  }
}
