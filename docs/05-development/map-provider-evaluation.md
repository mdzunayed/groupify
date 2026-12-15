# Phase 8 map provider evaluation

Status: blocked at provider verification on 2026-11-23. The owner approved an OpenStreetMap-based ecosystem and a BDT 2,000–3,000 monthly planning allowance. Individual tile, routing and geocoding providers, any payment, and offline data rights remain unselected. The source tracker requires legal, affordable map use and documented offline routes.

| Component | Current evidence | Decision still needed |
| --- | --- | --- |
| Renderer | The Flutter app renders with `flutter_map` (BSD-3-Clause), which takes any XYZ raster tile template. The earlier Expo app's MapLibre React Native 11.5.1 was removed with it ([ADR-066](../01-architecture/architecture-decisions/ADR-066-remove-expo-app.md)). | Physical Android rendering and accessibility proof. |
| Tiles | No tile service is configured. The local map style contains no tile source. ADR-005's older MapTiler Flex price cited US$30/month, above the BDT planning allowance before tax; current terms could not be reached. | Current price, commercial permission, Bangladesh coverage, attribution, cache/offline rights and quota. |
| Routing | The app currently connects saved waypoints by a dotted straight line. It never claims a road route. Openrouteservice was a proposal in ADR-005 only. | Current public/commercial plan, coverage, request limits, data transmission terms and offline geometry rights. |
| Geocoding | No geocoding request or provider is configured. | Service choice, current commercial terms, query quotas, localization, rate limits, caching and offline result rights. |
| Offline | No tiles or provider-derived route geometry are cached. | Provider/license permission, cache bounds, device privacy and erasure behavior. |

The current cloud proxy rejects CONNECT to `maplibre.org`, `maptiler.com`, `openrouteservice.org`, `operations.osmfoundation.org`, `openstreetmap.org`, `geoapify.com` and the editable `drive.google.com` folder with HTTP 403. The environment onboarding draft from the earlier setup was reported as saved but is presently unavailable to the onboarding tool, so no new domain change can be verified or published here. Official Expo SDK58 source documentation and the MapLibre npm package were available through allowed sources; these establish integration behavior, not current service contracts.

Before connecting a production provider, obtain current authoritative terms and cost evidence for tiles, routing and geocoding, confirm Bangladesh coverage with a representative route, record data/attribution requirements, and select a cache/offline policy. Keep provider access behind bounded adapters and do not place a private key in `EXPO_PUBLIC_` config. A public style URL should be set only after its referenced tile domains and attribution terms are reviewed. Public OSM tile/Nominatim endpoints are not assumed to be a production backend. No provider purchase or API account was created in this increment.
