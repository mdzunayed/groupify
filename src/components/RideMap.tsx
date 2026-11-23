import { StateNotice } from "./StateNotice";
import type { RidePoint, RoutePlan } from "../lib/rides-api";

// Android uses RideMap.android.tsx. Other platforms keep the route text usable.
export function RideMap({ plan }: { plan: RoutePlan; onPick?: (point: RidePoint) => void }) {
  return <StateNotice title="Map preview" message={plan.destination || plan.breakpoints.length
    ? "The saved waypoints are listed below. Map rendering is available in the Android development build."
    : "Add a destination or breakpoint to preview the saved route on an Android development build."} />;
}
