export type LocationMode = "moving" | "stationary";
export type AdaptiveLocationState = Readonly<{
  mode: LocationMode;
  stationaryReads: number;
  movingReads: number;
  lastChangeAt: number;
}>;

export function initialLocationState(): AdaptiveLocationState {
  return { mode: "moving", stationaryReads: 0, movingReads: 0, lastChangeAt: 0 };
}

export function shouldProbeMoving(state: AdaptiveLocationState, now: number): boolean {
  return state.mode === "stationary" && Number.isFinite(now) && now - state.lastChangeAt >= 180000;
}

// Native update intervals are hints. Require credible, repeated speed readings
// before lowering accuracy; return to the moving profile quickly when needed.
export function nextLocationState(
  state: AdaptiveLocationState, speedMps: number | null, accuracyM: number | null, now: number,
): AdaptiveLocationState {
  if (speedMps === null || accuracyM === null || !Number.isFinite(speedMps) || !Number.isFinite(accuracyM) ||
      speedMps < 0 || accuracyM < 0 || accuracyM > 200 || !Number.isFinite(now)) {
    return { ...state, stationaryReads: 0, movingReads: 0 };
  }
  const stationaryReads = speedMps <= 0.5 && accuracyM <= 50 ? state.stationaryReads + 1 : 0;
  const movingReads = speedMps >= 2 ? state.movingReads + 1 : 0;
  if (state.mode === "moving" && stationaryReads >= 3 && now - state.lastChangeAt >= 60000) {
    return { mode: "stationary", stationaryReads: 0, movingReads: 0, lastChangeAt: now };
  }
  if (state.mode === "stationary" && (speedMps >= 3 || movingReads >= 2)) {
    return { mode: "moving", stationaryReads: 0, movingReads: 0, lastChangeAt: now };
  }
  return { ...state, stationaryReads, movingReads };
}
