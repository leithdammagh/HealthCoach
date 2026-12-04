# Leith Bracelet (v0.3)

Personal iPhone app: hydration, caffeine, creatine and training fuelling, plus a
read-only Bluetooth inspector for the ViiV GX17 bracelet.

## What is real in this version

| Area | Source of the data |
|---|---|
| Water and other drinks | Logged by hand (app or notification buttons) |
| Caffeine total | Logged by hand; preset amounts are typical values |
| Active caffeine curve | ESTIMATE (exponential decay, adjustable half-life) |
| Fluid loss in training | ESTIMATE (weight before/after plus fluid drunk) |
| Creatine | Logged by hand |
| Bracelet tab | Real GATT services, characteristics and raw packets from the device |

Not built yet, because the bracelet protocol must be verified first: sleep,
stress, heart rate, readiness, AI coach on sensor data, cloud sync.

## Build without a Mac

Pushing to `main` runs `.github/workflows/build.yml` on a GitHub macOS runner.
It generates the Xcode project with XcodeGen, builds an unsigned app and
uploads `HealthCoach.ipa` as an artifact. Install it with Sideloadly and a free
Apple ID; re-install every 7 days (data is kept if you do not delete the app).

## Layout

- `project.yml` - XcodeGen project definition (bundle id, permissions)
- `Sources/Models.swift` - data types
- `Sources/Store.swift` - storage, calculations, coach rules
- `Sources/Notifier.swift` - local notification scheduling
- `Sources/BLEManager.swift` - CoreBluetooth scan / connect / GATT dump
- `Sources/*View.swift` - screens
