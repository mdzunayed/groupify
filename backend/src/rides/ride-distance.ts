/** One shared location point, as stored in `ride_location_samples`. */
export type DistanceSample = Readonly<{ latitude: number; longitude: number; accuracyM: number; capturedAt: Date }>;

/** Points less certain than this are left out: in a city they can be a block away. */
export const maxAccuracyM = 100;
/** A move faster than this (300 km/h) between two points is a bad reading, not riding. */
export const maxSpeedMps = 300 / 3.6;

/** Great-circle distance in metres, on the same sphere as the app's straight-line distances. */
export function metresBetween(a: { latitude: number; longitude: number }, b: { latitude: number; longitude: number }) {
  const radius = 6371000;
  const rad = (degrees: number) => degrees * Math.PI / 180;
  const dLat = rad(b.latitude - a.latitude), dLon = rad(b.longitude - a.longitude);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.latitude)) * Math.cos(rad(b.latitude)) * Math.sin(dLon / 2) ** 2;
  return 2 * radius * Math.asin(Math.min(1, Math.sqrt(h)));
}

/**
 * How far a rider went, in whole metres, from the points they shared, oldest first (ADR-077). It follows the live
 * screen's "Covered" rule: movement counts only when it is larger than the two readings' combined uncertainty, so a
 * rider standing still collects nothing from GPS jitter. Points less certain than [maxAccuracyM] and jumps faster than
 * [maxSpeedMps] are skipped. Null when no point was usable, so "not measured" never reads as 0 km.
 */
export function riderDistanceMetres(samples: readonly DistanceSample[]): number | null {
  let anchor: DistanceSample | null = null;
  let total = 0;
  for (const sample of samples) {
    if (sample.accuracyM > maxAccuracyM) continue;
    if (!anchor) { anchor = sample; continue; }
    const moved = metresBetween(anchor, sample);
    if (moved <= anchor.accuracyM + sample.accuracyM) continue;
    const seconds = (sample.capturedAt.getTime() - anchor.capturedAt.getTime()) / 1000;
    if (seconds <= 0 || moved / seconds > maxSpeedMps) continue;
    total += moved;
    anchor = sample;
  }
  return anchor ? Math.round(total) : null;
}
