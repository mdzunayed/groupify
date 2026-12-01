import Constants from "expo-constants";
import { lazy, Suspense } from "react";

import type { RidePoint, RoutePlan } from "../lib/rides-api";
import { StateNotice } from "./StateNotice";

const NativeRideMap = lazy(() => import("./NativeRideMap.android").then((module) => ({ default: module.RideMap })));

export function RideMap(props: { plan: RoutePlan; onPick?: (point: RidePoint) => void }) {
  // The renderer is a custom native module and cannot run inside Expo Go.
  if (Constants.appOwnership === "expo") {
    return <StateNotice title="Map unavailable in this version" message="Saved coordinates remain available below." />;
  }
  return <Suspense fallback={<StateNotice title="Map preview" message="Opening the waypoint map…" />}>
    <NativeRideMap {...props} />
  </Suspense>;
}
