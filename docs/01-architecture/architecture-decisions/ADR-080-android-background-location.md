# ADR-080 — Location sharing in the background on Android

**Status:** In review, not yet tried on a phone. The owner approved background and screen-off GPS on 2026-11-11 (OD-23,
PR-21), subject to Android's constraints, and asked for it next on 2026-12-24. This changes the "foreground only" rule of
[ADR-064](ADR-064-flutter-location-outage-and-battery.md) and [ADR-035](ADR-035-adaptive-foreground-location-policy.md) for
Android. iOS and the web keep stopping when Groupify leaves the screen. No backend change and no outside service.

**Decision.** A rider on a ride keeps the phone in a pocket or a holder with the screen off, so sharing that stops when
the screen does is of little use to the group. On Android, sharing now carries on while Groupify is in the background or
the screen is off.

**How.** The location watch runs in geolocator's location foreground service (`foregroundServiceType="location"`, already
declared by the plugin) whenever the rider shares, on screen too. Android shows an ongoing notification for as long as it
runs: "Groupify is sharing your location · Riders on your ride can see where you are. Open Groupify to stop sharing.",
with the Groupify mark. The service holds a wake lock so readings keep coming with the screen off. Because the Flutter
engine keeps running with it, the existing queue, retries, spacing and battery saving carry on unchanged.

- **Permissions.** `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `WAKE_LOCK` and, for Android 13+,
  `POST_NOTIFICATIONS`. The app asks for the notification permission once location is allowed; sharing works without it,
  but then the notification only shows in the system's task manager. There is **no** `ACCESS_BACKGROUND_LOCATION`: a
  location service started while Groupify is on screen keeps the "while in use" permission, which also keeps Google
  Play's background-location review out of the way.
- **No restart in the background.** Android 12+ does not let an app start a foreground service from the background, and
  Android 14 only lets a location service start while the app is in use. So once Groupify leaves the screen, the running
  watch is kept as it is:
  - Battery saving still spaces the points sent (about one a minute when standing still), but the device keeps the
    accuracy profile it had when Groupify left the screen. Back on screen, the watch catches up.
  - During an outage, a watch that can run in the background is no longer cancelled while waiting locations are retried;
    its readings are ignored until everything waiting has been sent. This keeps Groupify running for the retries.
  - A rider who leaves the screen while standing still keeps the saving profile (one reading a minute) until they look at
    the screen again. Measuring how much each profile costs in the background is part of the device check.
- **What still stops.** Stop, leaving the live screen, Leave and End stop sharing and the service, as before. Rider
  positions, chat polling, ride polling and SOS retries still pause in the background. A ride that ends while Groupify is
  in the background stops sharing at the next point, when the server refuses it.
- **On return.** The live screen says "Your location kept being shared while Groupify was in the background."

**Not included.** Background sharing on iOS (it needs "Always" permission and background modes), restarting sharing after
Android or the rider kills Groupify, and PTT or chat in the background.

**Checks.** Unit tests cover the kept watch through an outage, battery saving that only spaces points in the background,
and the catch-up on return. A widget test covers the live screen keeping sharing in the background on Android, sending a
reading meanwhile, and the notice on return; the existing test still covers stopping elsewhere. A debug APK build checks
the Android code. The screen-off check on phones is in the [device validation plan](../device-validation-plan.md).
