# Groupify launch exports

`groupify-mark.svg` is the existing approved helmet-and-road mark. It remains
unchanged. The PNG files are size/format exports of its exact paths/colors:

| Asset | Format | Use in the Flutter app (`mobile/`) |
| --- | --- | --- |
| groupify-app-icon.png | 1024×1024 RGB, opaque white | Android legacy launcher icon, every iOS app icon size, web install icons |
| groupify-adaptive-foreground.png | 1024×1024 RGBA, transparent | Android adaptive foreground and its alpha-based monochrome layer, web maskable icons |
| groupify-splash-mark.png | 1024×1024 RGBA, transparent | Not used at the moment; the launch screens use the splash lockup |
| groupify-favicon.png | 48×48 RGB, opaque white | Web favicon |

The adaptive export renders the source's 128-unit canvas into 600 pixels centered
on a 1024-pixel canvas. Every visible alpha pixel is inside the conservative
central 66dp-diameter circle of Android's 108dp canvas; measured farthest pixel is
291.4px versus 312.89px safe radius. Android's themed layer uses the same artwork's
alpha, with system coloring rather than a different brand design. Actual launcher
masks, themed appearance and Android 12+ splash behavior still need device checks.
No app dark mode is enabled.

Regenerate with `node scripts/export-launch-assets.cjs` from the repository root.
Prerequisites are the pinned Node, Playwright with Chromium, and ImageMagick for
opaque PNG encoding. They are developer export tools, not new app dependencies;
checked-in exports require none of them to install/test/bundle the app. With an
existing external tool installation, set `GROUPIFY_PLAYWRIGHT_MODULE`,
`GROUPIFY_CHROMIUM_PATH` and optionally `GROUPIFY_IMAGE_CONVERTER`. In an isolated
container that requires Chromium's no-sandbox flag, opt in with
`GROUPIFY_EXPORT_NO_SANDBOX=1`; it is not the default.

The browser rasterizes the exact SVG. ImageMagick strips the already-opaque alpha
channel from icon/favicon PNGs so they are RGB; it does not need an SVG delegate.
The exporter checks image sizes, PNG color types and the adaptive safe circle.
Local toolchain: Node26.13.0, Playwright1.57.0, Chromium156.0.8078.79. Two exports
with this toolchain produced identical bytes for all four files; renderer/version
changes may produce different anti-aliasing. The source vector stays authoritative.

## Flutter launcher icons and launch screens

`scripts/export-flutter-launch-assets.sh` sizes these exports, and the app's splash lockup
(`mobile/assets/images/splash-lockup.png`), into the Flutter app: Android `mipmap-*` icons, the adaptive icon foreground,
and a 200dp launch lockup; every size in the iOS `AppIcon` set and a 200pt `LaunchImage`; and the web favicon and icons.
It only resizes; it draws nothing new. Run it from the repository root with ImageMagick (`convert`, or set
`GROUPIFY_IMAGE_CONVERTER=magick` for ImageMagick 7). Two runs produce identical bytes.

The launch screens show the lockup on the splash screen's ink colour (`#0B0B0D`), so the first Flutter frame follows
without a white flash. On Android 12 and later the system splash shows the app icon on that colour. The adaptive icon XML,
colours and launch theme live in `mobile/android/app/src/main/res`; the iOS launch colour is in `LaunchScreen.storyboard`.
Launcher masks, themed icons and the Android 12 splash still need checks on physical devices.

These exports were first used by the Expo app, which was removed once the Flutter app covered it
([ADR-066](../../docs/01-architecture/architecture-decisions/ADR-066-remove-expo-app.md)).
