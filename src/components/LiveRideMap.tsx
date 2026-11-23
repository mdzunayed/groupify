import { StateNotice } from "./StateNotice";
import type { RideLiveLocation } from "../lib/rides-api";

export function LiveRideMap({ locations }: { locations: readonly RideLiveLocation[] }) {
  return <StateNotice title="Location map" message={`${locations.length} recent points are listed below. The map requires an Android development build.`} />;
}
