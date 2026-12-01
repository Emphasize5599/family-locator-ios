# Open work

Things decided or requested but not built yet. Add to this list rather than scattering notes; remove an item once it ships.

## New apps

- **Apple Watch app.** See friends at a glance and check whether someone made it home. Needs a watchOS target, and probably reads locations through the phone (WatchConnectivity) rather than holding its own Zood session.
- **Wear OS app.** The Android equivalent, with the same scope as the Apple Watch app. Keep it free of Google Play Services for the GitHub (libre) build.

## Features

- **Shared groups and place alerts (geofences).** Designed in [GROUPS_PLACES_LAUNCH.md](GROUPS_PLACES_LAUNCH.md) and [CLIENT_EVENTS.md](CLIENT_EVENTS.md); not built.
- **Push relay** for friend-request alerts and waking iPhones for location requests (APNs Location Push Service Extension; FCM for the Play build only). Planned on the Sectorlink cPanel host under `amidst.sanzone.net`.
- **Universal Links / App Links** on `amidst.sanzone.net` (`apple-app-site-association`, `assetlinks.json`), replacing the GitHub Pages landing page.

## Store and release

- **Google Play phone screenshots:** 4–8 at 9:16, at least 1080 px per side.
- **Icon Composer:** rebuild the app icon as a layered Liquid Glass icon (Default, Dark, Mono).
- **TestFlight:** upload 1.1.73 (iPad and iPhone Duo support) when ready.
- **Hardware checks:** iPad and iPhone Duo layouts have only been tested on simulators.
