import { StateNotice } from "./StateNotice";
import type { RideLiveLocation } from "../lib/rides-api";

export function LiveRideMap({ locations }: { locations: readonly RideLiveLocation[] }) {
  return <StateNotice title="Recent rider positions" message={`${locations.length} recent points are listed below. Map view is unavailable on this device.`} />;
}
