import type { Ride } from "./rides-api";

/** Rides have no name yet, so the title describes the ride itself. */
export function rideTitle(ride: Ride) {
  if (ride.state === "active") return "Live ride";
  if (ride.state === "completed") return ride.mode === "scheduled" ? "Scheduled ride" : "Immediate ride";
  return ride.mode === "scheduled" ? "Scheduled ride" : "Immediate ride";
}

/** "Sun, Jan 26 · 7:00 AM" in the rider's locale and timezone. */
export function rideWhen(iso: string) {
  const date = new Date(iso);
  return `${date.toLocaleDateString(undefined, { weekday: "short", month: "short", day: "numeric" })} · ${date.toLocaleTimeString(undefined, { hour: "numeric", minute: "2-digit" })}`;
}

/** The instant a ride is about: when it started, else when it is scheduled, else when it was created. */
export function rideInstant(ride: Ride) {
  return ride.startedAt ?? ride.scheduledFor ?? ride.createdAt;
}

export function rideStatus(ride: Ride): { label: string; tone: "live" | "planned" | "done" } {
  if (ride.state === "active") return { label: "Live", tone: "live" };
  if (ride.state === "completed") return { label: "Completed", tone: "done" };
  return { label: "Planned", tone: "planned" };
}

export function greeting(now = new Date()) {
  const hour = now.getHours();
  return hour < 5 ? "Good evening," : hour < 12 ? "Good morning," : hour < 17 ? "Good afternoon," : "Good evening,";
}
