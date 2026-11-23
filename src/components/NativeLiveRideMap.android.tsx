import { Camera, GeoJSONSource, Layer, Map } from "@maplibre/maplibre-react-native";
import type { FeatureCollection, Point } from "geojson";
import { StyleSheet, Text, View } from "react-native";

import type { RideLiveLocation } from "../lib/rides-api";
import { colors, spacing, typography } from "../theme/tokens";
import { configuredMapStyle } from "./map-style.android";

function camera(locations: readonly RideLiveLocation[]) {
  if (locations.length === 1) return { center: [locations[0].longitude, locations[0].latitude] as [number, number], zoom: 12 };
  let west = 180, east = -180, south = 90, north = -90;
  for (const point of locations) {
    west = Math.min(west, point.longitude); east = Math.max(east, point.longitude);
    south = Math.min(south, point.latitude); north = Math.max(north, point.latitude);
  }
  const latitudeMargin = Math.max((north - south) * 0.18, 0.005);
  const longitudeMargin = Math.max((east - west) * 0.18, 0.005);
  return { bounds: [Math.max(-180, west - longitudeMargin), Math.max(-90, south - latitudeMargin),
    Math.min(180, east + longitudeMargin), Math.min(90, north + latitudeMargin)] as [number, number, number, number] };
}
function markers(locations: readonly RideLiveLocation[]): FeatureCollection<Point> {
  return { type: "FeatureCollection", features: locations.map((point, index) => ({ type: "Feature", properties: { order: index + 1 },
    geometry: { type: "Point", coordinates: [point.longitude, point.latitude] } })) };
}

export function LiveRideMap({ locations }: { locations: readonly RideLiveLocation[] }) {
  const style = configuredMapStyle();
  const view = camera(locations);
  return <View style={styles.group}>
    <View style={styles.frame} accessibilityLabel="Recent rider location map">
      <Map mapStyle={style} style={styles.map} attribution>
        <Camera initialViewState={view} {...view} />
        <GeoJSONSource id="recent-riders" data={markers(locations)}>
          <Layer id="recent-rider-points" type="circle" paint={{ "circle-color": colors.brand, "circle-radius": 8,
            "circle-stroke-color": "#FFFFFF", "circle-stroke-width": 2 }} />
        </GeoJSONSource>
      </Map>
    </View>
    <Text style={styles.note}>{typeof style === "string"
      ? "Markers show recent rider points. Road imagery and offline tiles depend on the configured map provider."
      : "Coordinate preview only. Map imagery and offline tiles need a licensed provider."}</Text>
  </View>;
}

const styles = StyleSheet.create({
  group: { gap: spacing.sm },
  frame: { height: 300, borderRadius: 16, overflow: "hidden" },
  map: { flex: 1 },
  note: { ...typography.caption, color: colors.textMuted },
});
