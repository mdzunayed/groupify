import type { StyleSpecification } from "@maplibre/maplibre-react-native";

const emptyStyle: StyleSpecification = { version: 8, name: "Groupify coordinate preview", sources: {},
  layers: [{ id: "background", type: "background", paint: { "background-color": "#E8F0EC" } }] };

export function configuredMapStyle(): string | StyleSpecification {
  const raw = process.env.EXPO_PUBLIC_GROUPIFY_MAP_STYLE_URL?.trim();
  if (!raw) return emptyStyle;
  try {
    const url = new URL(raw);
    if (url.protocol === "https:" && url.hostname && !url.username && !url.password && !url.hash) return url.toString();
  } catch { /* Unconfigured styles use the bundled coordinate preview. */ }
  return emptyStyle;
}
