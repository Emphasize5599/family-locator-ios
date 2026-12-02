# Open work

Things decided or requested but not built yet. Add to this list rather than scattering notes; remove an item once it ships.

## New apps

- **Apple Watch app.** See friends at a glance and check whether someone made it home. Needs a watchOS target, and probably reads locations through the phone (WatchConnectivity) rather than holding its own Zood session.
- **Wear OS app.** The Android equivalent, with the same scope as the Apple Watch app. Keep it free of Google Play Services for the GitHub (libre) build.

## Features

- **Group “I’m here” check-in.** Send a one-tap check-in notification to the entire shared group after shared groups ship.

- **Shared groups and place alerts (geofences).** Designed in [GROUPS_PLACES_LAUNCH.md](GROUPS_PLACES_LAUNCH.md) and [CLIENT_EVENTS.md](CLIENT_EVENTS.md); not built.
- **Push relay** for friend-request alerts and waking iPhones for location requests (APNs Location Push Service Extension; FCM for the Play build only). Planned on the Sectorlink cPanel host under `amidst.sanzone.net`.
- **Universal Links / App Links** on `amidst.sanzone.net` (`apple-app-site-association`, `assetlinks.json`), replacing the GitHub Pages landing page.

## Store and release

- **Google Play phone screenshots:** made (Android repo, `fastlane/metadata/android/en-US/images/phoneScreenshots/`, from `tools/play-gallery.swift`); upload them in Play Console. Panel 3 is split from panel 4 for now and will be recombined once new features fill a panel.
- **TestFlight:** upload 1.1.74 (iPad, iPhone Duo and the Liquid Glass icon) when ready.
- **Icon on hardware:** the Liquid Glass icon (`Zood iOS/AppIcon.icon`) has been checked in Icon Composer's renderer and the compiled asset catalog, not on a device home screen.
- **Hardware checks:** iPad and iPhone Duo layouts have only been tested on simulators.
