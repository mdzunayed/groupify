import { Image } from "expo-image";
import { StyleSheet, type ImageStyle, type StyleProp } from "react-native";

import { colors, radius } from "../theme/tokens";

const communityArt = [
  require("../../assets/images/design/thumb-mountain.jpg"),
  require("../../assets/images/design/thumb-city.jpg"),
  require("../../assets/images/design/thumb-hills.jpg"),
  require("../../assets/images/design/thumb-crew.jpg"),
];
const rideArt = [
  require("../../assets/images/design/ride-lake.jpg"),
  require("../../assets/images/design/ride-sunset.jpg"),
  require("../../assets/images/design/ride-cycle.jpg"),
];
export const sceneArt = require("../../assets/images/design/onboarding-ride.jpg");

/** Stable, non-random choice so an item keeps its artwork between visits. */
function pick<T>(items: T[], seed: string) {
  let hash = 0;
  for (let index = 0; index < seed.length; index++) hash = (hash * 31 + seed.charCodeAt(index)) | 0;
  return items[Math.abs(hash) % items.length];
}

/** Decorative illustration for a community or ride. It carries no information, so it is hidden from assistive tech. */
export function Artwork({ seed, kind, size, width, height, style }:
  { seed: string; kind: "community" | "ride"; size?: number; width?: number; height?: number; style?: StyleProp<ImageStyle> }) {
  return <Image source={pick(kind === "community" ? communityArt : rideArt, seed)} contentFit="cover" accessible={false}
    style={[styles.image, { width: width ?? size, height: height ?? size }, style]} />;
}

const styles = StyleSheet.create({
  image: { borderRadius: radius.lg, backgroundColor: colors.surfaceMuted },
});
