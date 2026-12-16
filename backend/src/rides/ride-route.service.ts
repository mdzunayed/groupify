import { BadRequestException, ConflictException, Injectable, NotFoundException } from "@nestjs/common";
import type { Client } from "pg";

import { CommunityAuthorizationService, type AuthorizedCommunity } from "../communities/community-authorization.service";

/** A route stop. `name` is its optional place name, such as "Riverside Cafe"; an unnamed stop has no `name` key at all. */
export type RidePoint = Readonly<{ latitude: number; longitude: number; name?: string }>;
type RoutePlan = Readonly<{ destination: RidePoint | null; breakpoints: readonly RidePoint[] }>;
/** The road between two consecutive stops: its length and its line as an encoded polyline with six decimal places. */
export type RoadLeg = Readonly<{ distanceMeters: number; points: string }>;
/** The road route the leader's phone got from Geoapify for the saved stops: one leg per pair of consecutive stops. */
export type RoadRoute = Readonly<{ mode: "motorcycle" | "bicycle"; legs: readonly RoadLeg[] }>;
export type RideRoute = RoutePlan & Readonly<{ id: string; communityId: string; revision: number; road: RoadRoute | null }>;
type RouteRow = { id: string; community_id: string; state: "draft" | "active" | "completed"; route_revision: number; route_plan: RoutePlan;
  route_road: RoadRoute | null };

const stopNameMaxLength = 80;

/** Optional stop name, the ride title rule: NFC, trimmed, 1-80 code points and no control or lone surrogate characters. */
export function stopName(value: unknown): string {
  if (typeof value !== "string") throw new BadRequestException("Ride point is invalid");
  const normalized = value.normalize("NFC").trim();
  if (!normalized || Array.from(normalized).length > stopNameMaxLength || /[\p{Cc}\p{Cs}]/u.test(normalized)) {
    throw new BadRequestException("Ride point is invalid");
  }
  return normalized;
}

export function point(input: unknown): RidePoint {
  if (!input || typeof input !== "object" || Array.isArray(input)) throw new BadRequestException("Ride point is invalid");
  const value = input as Record<string, unknown>;
  if (Object.keys(value).filter((key) => key !== "name").sort().join(",") !== "latitude,longitude" ||
      typeof value.latitude !== "number" || !Number.isFinite(value.latitude) || value.latitude < -90 || value.latitude > 90 ||
      typeof value.longitude !== "number" || !Number.isFinite(value.longitude) || value.longitude < -180 || value.longitude > 180) {
    throw new BadRequestException("Ride point is invalid");
  }
  // A null or omitted name means none, and none is stored as no key, so unnamed points keep their original shape.
  if (value.name === undefined || value.name === null) return Object.freeze({ latitude: value.latitude, longitude: value.longitude });
  return Object.freeze({ latitude: value.latitude, longitude: value.longitude, name: stopName(value.name) });
}

// A whole road route stays well inside the 100 kB request limit.
const roadPointLimit = 5000;
const roadCharacterLimit = 60000;
const roadLegMaxMeters = 20000000;

/**
 * The number of points in an encoded polyline with six decimal places (latitude first), or null when the text is
 * malformed or a point leaves WGS84. Plain arithmetic keeps large deltas exact.
 */
export function polylinePoints(text: string): number | null {
  let index = 0, latitude = 0, longitude = 0, count = 0;
  const delta = (): number | null => {
    let value = 0;
    for (let shift = 0; ; shift += 5) {
      if (index >= text.length || shift > 30) return null;
      const chunk = text.charCodeAt(index++) - 63;
      if (chunk < 0 || chunk > 63) return null;
      value += (chunk & 31) * 2 ** shift;
      if (chunk < 32) return value % 2 === 1 ? -(value + 1) / 2 : value / 2;
    }
  };
  while (index < text.length) {
    const north = delta();
    const east = north === null ? null : delta();
    if (north === null || east === null) return null;
    latitude += north; longitude += east;
    if (Math.abs(latitude) > 90e6 || Math.abs(longitude) > 180e6) return null;
    count++;
  }
  return count;
}

export function road(input: unknown, stops: number): RoadRoute | null {
  if (input === undefined || input === null) return null;
  if (typeof input !== "object" || Array.isArray(input)) throw new BadRequestException("Road route is invalid");
  const value = input as Record<string, unknown>;
  if (Object.keys(value).sort().join(",") !== "legs,mode" || (value.mode !== "motorcycle" && value.mode !== "bicycle") ||
      !Array.isArray(value.legs) || stops < 2 || value.legs.length !== stops - 1) {
    throw new BadRequestException("Road route is invalid");
  }
  let points = 0, characters = 0;
  const legs = Array.from(value.legs, (input: unknown): RoadLeg => {
    if (!input || typeof input !== "object" || Array.isArray(input)) throw new BadRequestException("Road route is invalid");
    const leg = input as Record<string, unknown>;
    if (Object.keys(leg).sort().join(",") !== "distanceMeters,points" || typeof leg.distanceMeters !== "number" ||
        !Number.isInteger(leg.distanceMeters) || leg.distanceMeters < 0 || leg.distanceMeters > roadLegMaxMeters ||
        typeof leg.points !== "string") {
      throw new BadRequestException("Road route is invalid");
    }
    const count = polylinePoints(leg.points);
    if (count === null || count < 2) throw new BadRequestException("Road route is invalid");
    points += count;
    characters += leg.points.length;
    return Object.freeze({ distanceMeters: leg.distanceMeters, points: leg.points });
  });
  if (points > roadPointLimit || characters > roadCharacterLimit) throw new BadRequestException("Road route is invalid");
  return Object.freeze({ mode: value.mode, legs: Object.freeze(legs) });
}

/** A stop as the API returns it: `name` is always present, and null when the stop has none. */
export function stopResponse(point: RidePoint) {
  return { latitude: point.latitude, longitude: point.longitude, name: point.name ?? null };
}

function replacement(input: unknown): RoutePlan & { expectedRevision: number; road: RoadRoute | null } {
  if (!input || typeof input !== "object" || Array.isArray(input)) throw new BadRequestException("Ride route is invalid");
  const value = input as Record<string, unknown>;
  // `road` is optional, so clients from before road routes keep working; their saves clear the road route.
  if (Object.keys(value).filter((key) => key !== "road").sort().join(",") !== "breakpoints,destination,expectedRevision" ||
      typeof value.expectedRevision !== "number" || !Number.isInteger(value.expectedRevision) || value.expectedRevision < 0 ||
      value.expectedRevision > 2147483647 || !Array.isArray(value.breakpoints)) {
    throw new BadRequestException("Ride route is invalid");
  }
  // Array.from also visits sparse entries so an omitted point cannot become JSON null.
  const destination = value.destination === null ? null : point(value.destination);
  const breakpoints = Object.freeze(Array.from(value.breakpoints, point));
  return { expectedRevision: value.expectedRevision, destination, breakpoints,
    road: road(value.road, breakpoints.length + (destination === null ? 0 : 1)) };
}

function result(ride: RouteRow): RideRoute {
  // The database check keeps a stored road route's shape and leg count; reads copy it as saved.
  const saved = ride.route_road;
  return Object.freeze({ id: ride.id, communityId: ride.community_id, revision: ride.route_revision,
    destination: ride.route_plan.destination === null ? null : point(ride.route_plan.destination),
    breakpoints: Object.freeze(Array.from(ride.route_plan.breakpoints, point)),
    road: saved === null ? null : Object.freeze({ mode: saved.mode,
      legs: Object.freeze(saved.legs.map((leg) => Object.freeze({ distanceMeters: leg.distanceMeters, points: leg.points }))) }) });
}

@Injectable()
export class RideRouteService {
  constructor(private readonly communities: CommunityAuthorizationService) {}

  get(authorization: unknown, communityId: unknown, rideId: unknown): Promise<RideRoute> {
    return this.withRide(authorization, communityId, rideId, false, async (_client, ride) => result(ride));
  }

  async replace(authorization: unknown, communityId: unknown, rideId: unknown, input: unknown): Promise<RideRoute> {
    const value = replacement(input);
    return this.withRide(authorization, communityId, rideId, true, async (client, ride) => {
      if (ride.state !== "draft") throw new ConflictException("Only a draft ride route can be changed");
      if (ride.route_revision !== value.expectedRevision || ride.route_revision === 2147483647) {
        throw new ConflictException("Ride route revision has changed");
      }
      const plan: RoutePlan = { destination: value.destination, breakpoints: value.breakpoints };
      const updated = await client.query<RouteRow>(`
        UPDATE rides SET route_plan = $2::jsonb, route_road = $3::jsonb, route_revision = route_revision + 1
        WHERE id = $1 RETURNING id, community_id, state, route_plan, route_road, route_revision
      `, [ride.id, JSON.stringify(plan), value.road === null ? null : JSON.stringify(value.road)]);
      return result(updated.rows[0]);
    });
  }

  private withRide<T>(authorization: unknown, communityId: unknown, rideId: unknown, editing: boolean,
    operation: (client: Client, ride: RouteRow) => Promise<T>): Promise<T> {
    const selectedRide = async (client: Client, context: AuthorizedCommunity) => {
      if (typeof rideId !== "string" || rideId.length !== 36 || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(rideId)) {
        throw new BadRequestException("Ride id is invalid");
      }
      // Lifecycle commands lock this same row, serializing route replacement with start/end.
      const selected = await client.query<RouteRow>(`
        SELECT id, community_id, state, route_plan, route_road, route_revision FROM rides
        WHERE id = $1 AND community_id = $2 FOR UPDATE
      `, [rideId, context.communityId]);
      if (!selected.rows[0]) throw new NotFoundException("Ride is unavailable");
      return operation(client, selected.rows[0]);
    };
    return editing
      ? this.communities.withManagementCapability(authorization, communityId, "manage_rides", selectedRide)
      : this.communities.withMembership(authorization, communityId, selectedRide);
  }
}
