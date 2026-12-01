import Constants from "expo-constants";
import { lazy, Suspense } from "react";

import type { RideLiveLocation } from "../lib/rides-api";
import { StateNotice } from "./StateNotice";

const NativeLiveRideMap = lazy(() => import("./NativeLiveRideMap.android").then((module) => ({ default: module.LiveRideMap })));

export function LiveRideMap(props: { locations: readonly RideLiveLocation[] }) {
  if (Constants.appOwnership === "expo") return <StateNotice title="Location map unavailable" message="Recent rider points remain available below." />;
  return <Suspense fallback={<StateNotice title="Location map" message="Opening rider markers…" />}>
    <NativeLiveRideMap {...props} />
  </Suspense>;
}
