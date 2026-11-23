import { Camera, GeoJSONSource, Layer, Map, type StyleSpecification } from "@maplibre/maplibre-react-native";
import type { FeatureCollection, LineString, Point } from "geojson";
import { StyleSheet, Text, View } from "react-native";

import type { RidePoint, RoutePlan } from "../lib/rides-api";
import { colors, spacing, typography } from "../theme/tokens";

const emptyStyle: StyleSpecification = {
  version: 8,
  name: "Groupify waypoint preview",
  sources: {},
  layers: [{ id: "background", type: "background", paint: { "background-color": "#E8F0EC" } }],
};
function configuredStyle(): string | StyleSpecification {
  const raw = process.env.EXPO_PUBLIC_GROUPIFY_MAP_STYLE_URL?.trim();
  if (!raw) return emptyStyle;
  try {
    const url = new URL(raw);
    if (url.protocol === "https:" && url.hostname && !url.username && !url.password && !url.hash) return url.toString();
  } catch { /* Unconfigured styles use the bundled coordinate preview. */ }
  return emptyStyle;
}
function coordinate(point: RidePoint): [number, number] { return [point.longitude, point.latitude]; }
function points(plan: RoutePlan): RidePoint[] { return [...plan.breakpoints, ...(plan.destination ? [plan.destination] : [])]; }
function camera(plan: RoutePlan) {
  const route = points(plan);
  if (!route.length) return { center: [90.4, 23.8] as [number, number], zoom: 6 };
  if (route.length === 1) return { center: coordinate(route[0]), zoom: 12 };
  let west = 180, east = -180, south = 90, north = -90;
  for (const point of route) {
    west = Math.min(west, point.longitude); east = Math.max(east, point.longitude);
    south = Math.min(south, point.latitude); north = Math.max(north, point.latitude);
  }
  const latitudeMargin = Math.max((north - south) * 0.18, 0.005);
  const longitudeMargin = Math.max((east - west) * 0.18, 0.005);
  return { bounds: [Math.max(-180, west - longitudeMargin), Math.max(-90, south - latitudeMargin),
    Math.min(180, east + longitudeMargin), Math.min(90, north + latitudeMargin)] as [number, number, number, number] };
}
function line(plan: RoutePlan): FeatureCollection<LineString> {
  const route = points(plan);
  return { type: "FeatureCollection", features: route.length > 1
    ? [{ type: "Feature", properties: {}, geometry: { type: "LineString", coordinates: route.map(coordinate) } }] : [] };
}
function markers(values: RidePoint[]): FeatureCollection<Point> {
  return { type: "FeatureCollection", features: values.map((point, index) => ({ type: "Feature", properties: { order: index + 1 },
    geometry: { type: "Point", coordinates: coordinate(point) } })) };
}

export function RideMap({ plan, onPick }: { plan: RoutePlan; onPick?: (point: RidePoint) => void }) {
  const style = configuredStyle();
  const view = camera(plan);
  return <View style={styles.group}>
    <View style={styles.frame} accessibilityLabel="Saved ride waypoint map">
      <Map mapStyle={style} style={styles.map} attribution onPress={onPick ? (event) => {
        const [longitude, latitude] = event.nativeEvent.lngLat;
        if (Number.isFinite(latitude) && Number.isFinite(longitude) && Math.abs(latitude) <= 90 && Math.abs(longitude) <= 180) {
          onPick({ latitude, longitude });
        }
      } : undefined}>
        <Camera initialViewState={view} />
        <GeoJSONSource id="planned-links" data={line(plan)}>
          <Layer id="planned-links-line" type="line" paint={{ "line-color": colors.brand, "line-width": 3, "line-dasharray": [2, 2] }} />
        </GeoJSONSource>
        <GeoJSONSource id="planned-breakpoints" data={markers([...plan.breakpoints])}>
          <Layer id="planned-breakpoints-points" type="circle" paint={{ "circle-color": colors.brand, "circle-radius": 6,
            "circle-stroke-color": "#FFFFFF", "circle-stroke-width": 2 }} />
        </GeoJSONSource>
        <GeoJSONSource id="planned-destination" data={markers(plan.destination ? [plan.destination] : [])}>
          <Layer id="planned-destination-point" type="circle" paint={{ "circle-color": "#B45309", "circle-radius": 8,
            "circle-stroke-color": "#FFFFFF", "circle-stroke-width": 2 }} />
        </GeoJSONSource>
      </Map>
    </View>
    <Text style={styles.note}>{typeof style === "string"
      ? "Saved waypoints are connected by straight lines. Road routing and offline tiles are still being configured."
      : "Coordinate preview only. Map imagery, road routing and offline tiles need a licensed provider."}</Text>
  </View>;
}

const styles = StyleSheet.create({
  group: { gap: spacing.sm },
  frame: { height: 300, borderRadius: 16, overflow: "hidden" },
  map: { flex: 1 },
  note: { ...typography.caption, color: colors.textMuted },
});
