# Phase 8 map and route foundation

> The Expo MapLibre preview this page describes was removed
> ([ADR-066](../01-architecture/architecture-decisions/ADR-066-remove-expo-app.md)). The Flutter app draws saved routes
> with `flutter_map` and keeps the same default: a plain coordinate canvas with no tile or geocoding request. See
> [Map imagery](../../mobile/README.md#map-imagery) in the Flutter app guide.

Status: first P8 increment in review. See [ADR-029](../01-architecture/architecture-decisions/ADR-029-map-renderer-foundation.md), [ADR-005](../01-architecture/architecture-decisions/ADR-005-mapping.md), and the [roadmap checklist](project-roadmap.md#p8--maps-and-route-planning).

The Android development build renders saved route waypoints with MapLibre. The default background is a local coordinate canvas and makes no tile or geocoding request. Breakpoints appear in saved order and connect to the destination with a dotted straight line. This is not a road route. Current community members see the saved preview; managers may select a map point for a draft destination or append a breakpoint, then use the existing revision-checked Save route command. Text coordinates remain readable if map rendering is unavailable.

To test a licensed development style, set `EXPO_PUBLIC_GROUPIFY_MAP_STYLE_URL` to its public HTTPS style URL before building. The URL is bundled into the app. Never put a private server credential in it. A provider style may load further tile domains; obtain its terms, attribution, cache/offline rights, cost/quotas and Bangladesh coverage before configuration. There is no default provider. Expo Go cannot load the custom MapLibre native module; use an Android development build for native map testing. Web and iOS show a saved waypoint overview without invented road geometry.

The MapLibre plugin is installed by Expo, and a temporary `expo prebuild --platform android --no-install` succeeded with the checked-in config. The generated app manifest blocks the library's coarse/fine location permissions. Android JavaScript export verifies Metro resolution; it does not establish APK, native runtime, map rendering, accessibility or offline tile behavior. This environment has no Android SDK/device. Map imagery, routing, geocoding, caching and offline access remain incomplete; the tracker retains P8 In Progress.
