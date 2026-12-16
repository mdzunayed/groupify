import { BadRequestException, ConflictException, Injectable, NotFoundException } from "@nestjs/common";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";
import { point, road, stopName, type RidePoint, type RoadRoute } from "./ride-route.service";

/** A route a rider keeps to plan a later ride on (ADR-078): its name, its stops and the road between them. */
export type SavedRoute = Readonly<{ id: string; name: string; destination: RidePoint | null; breakpoints: readonly RidePoint[];
  road: RoadRoute | null; createdAt: string }>;
type SavedRouteRow = { id: string; name: string; route_plan: { destination: RidePoint | null; breakpoints: RidePoint[] };
  route_road: RoadRoute | null; created_at: Date };

/** The most routes one rider keeps; the Saved Routes list stays one short scroll. */
export const savedRouteLimit = 50;
const columns = "id, name, route_plan, route_road, created_at";

function invalid(): never { throw new BadRequestException("Saved route is invalid"); }

function input(body: unknown) {
  if (!body || typeof body !== "object" || Array.isArray(body)) return invalid();
  const value = body as Record<string, unknown>;
  // `road` is optional: a route planned without the road line is saved with its stops alone.
  if (Object.keys(value).filter((key) => key !== "road").sort().join(",") !== "breakpoints,destination,name" ||
      !Array.isArray(value.breakpoints)) return invalid();
  let name: string;
  try { name = stopName(value.name); } catch { return invalid(); }
  // Array.from also visits sparse entries so an omitted point cannot become JSON null.
  const destination = value.destination === null ? null : point(value.destination);
  const breakpoints = Object.freeze(Array.from(value.breakpoints, point));
  if (destination === null && breakpoints.length === 0) return invalid();
  return { name, destination, breakpoints, road: road(value.road, breakpoints.length + (destination === null ? 0 : 1)) };
}

function routeId(value: unknown): string {
  if (typeof value !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)) {
    throw new BadRequestException("Saved route id is invalid");
  }
  return value.toLowerCase();
}

function result(row: SavedRouteRow): SavedRoute {
  // The database checks keep the stored shape; reads copy it as saved.
  const saved = row.route_road;
  return Object.freeze({ id: row.id, name: row.name,
    destination: row.route_plan.destination === null ? null : point(row.route_plan.destination),
    breakpoints: Object.freeze(Array.from(row.route_plan.breakpoints, point)),
    road: saved === null ? null : Object.freeze({ mode: saved.mode,
      legs: Object.freeze(saved.legs.map((leg) => Object.freeze({ distanceMeters: leg.distanceMeters, points: leg.points }))) }),
    createdAt: row.created_at.toISOString() });
}

@Injectable()
export class SavedRoutesService {
  constructor(private readonly accounts: AccountAuthorizationService) {}

  /** The rider's saved routes, newest first. */
  list(authorization: unknown): Promise<readonly SavedRoute[]> {
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      const rows = await client.query<SavedRouteRow>(`SELECT ${columns} FROM saved_routes WHERE account_id = $1
        ORDER BY created_at DESC, id DESC`, [account.id]);
      return Object.freeze(rows.rows.map(result));
    });
  }

  async save(authorization: unknown, body: unknown): Promise<SavedRoute> {
    const value = input(body);
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      // Saves by one rider take turns, so two saves at once cannot both pass the limit. The account row is only share
      // locked here, and raising that lock in two transactions at once would deadlock.
      await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [JSON.stringify(["saved_routes", account.id])]);
      const count = await client.query<{ count: number }>("SELECT count(*)::int AS count FROM saved_routes WHERE account_id = $1", [account.id]);
      if (count.rows[0].count >= savedRouteLimit) throw new ConflictException("Saved route limit reached");
      const inserted = await client.query<SavedRouteRow>(`INSERT INTO saved_routes (account_id, name, route_plan, route_road)
        VALUES ($1, $2, $3::jsonb, $4::jsonb) RETURNING ${columns}`,
      [account.id, value.name, JSON.stringify({ destination: value.destination, breakpoints: value.breakpoints }),
        value.road === null ? null : JSON.stringify(value.road)]);
      return result(inserted.rows[0]);
    });
  }

  async remove(authorization: unknown, id: unknown): Promise<void> {
    const selected = routeId(id);
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      const deleted = await client.query("DELETE FROM saved_routes WHERE id = $1 AND account_id = $2", [selected, account.id]);
      if (!deleted.rowCount) throw new NotFoundException("Saved route is unavailable");
    });
  }
}
