# ATLAS

**Your World, Your Story.**

ATLAS is a native iOS travel companion built entirely with SwiftUI and SwiftData. It keeps every part of a trip in one place: flights, trains, buses, drives, ferries, stays, places and restaurants. Everything appears on one offline map and in one chronological timeline, and over time it builds a record of your travel footprints.

It is designed to run completely offline, which makes it suitable for the Swift Student Challenge.

## Requirements

- Xcode 26 or later (developed with Xcode 27.2)
- iOS 26 SDK or later. The app uses Liquid Glass (`glassEffect`), the `Tab` API and `searchFocused`.
- No third-party dependencies, and no network access at runtime.

## Run it

1. Open `ATLAS.xcodeproj`.
2. Select the **ATLAS** scheme and an iPhone simulator, then press Run.
3. On first launch, ATLAS seeds illustrative sample data. That includes an upcoming Japan trip (May 19–28, 2027), a New York trip after it, past trips and three fictional friends.

Launch arguments, useful for testing:

| Argument | Effect |
|---|---|
| `-ATLASInMemory` | Uses a throwaway in-memory store |
| `-ATLASNoSampleData` | Starts with no sample data (empty state) |

Japan and New York have fixed dates, after Swift Student Challenge judging, so everyone sees the same trip still ahead. To move them, change `japanStart` in `SampleDataSeeder.swift`. If ATLAS is first opened on or after May 19, 2027, the same plans move about a year later. Past trips and friends' trips are set relative to the first launch. **Footprints → ⓘ → Reset Sample Data** recreates the samples and keeps your own trips.

## Run the tests

```bash
xcodebuild test -project ATLAS.xcodeproj -scheme ATLAS -destination 'platform=iOS Simulator,name=iPhone 17'
```

See [TESTING.md](TESTING.md) for what is covered and the latest results.

## Tour

| Tab | What it does |
|---|---|
| **Trip** | Offline map with a three-state itinerary sheet. Picks the current trip automatically, or the next one. Tapping a row or a marker highlights the matching item on the other. Supports filters, focus on a city, and fit-to-trip. |
| **Plans Changed** (on an upcoming journey) | Say what happened in your own words. Apple Intelligence reads it on the device, ATLAS finds what no longer fits, and you preview the new day on the map before applying it. Works with manual controls where Apple Intelligence isn't available. |
| **Show This to Staff** (the card button on an upcoming flight, train, bus or ferry) | One tap opens a full-screen, large-print card to hold up at a station: the station, the train and one request, such as "Could you point me to the elevator?" In Japan it is in Japanese and English. Every phrase is bundled, so it works offline. |
| **Check My Plan** (the orange row on a trip, or its ••• menu) | Finds entries that don't fit together: a night with no stay, two stays on one night, no transport between hotels, journeys that clash. The same warnings appear while you add or edit an entry, with both entries side by side. Plain Swift, no AI. |
| **Paste Confirmation** (when adding or editing a stay) | Paste a hotel's message. Apple Intelligence reads it on the device, and you compare every detail with the line it came from before it fills in the form. Everything can also be typed by hand. |
| **Friends** | The same map-and-panel layout, showing fictional friends' shared trips, sharing permissions, and a privacy explainer. |
| **Add Trip** (the separate + button) | A native sheet with destination search, validated dates and an automatic name. |
| **Footprints** | The same layout: every route and visited country on the map, with a panel of statistics for transport, stays, places and dining, with a year filter. Everything is computed from saved records. |

## Swift Student Challenge package

```bash
sh Tools/make_swiftpm.sh
```

This generates `Submission/ATLAS.swiftpm` and `Submission/ATLAS.zip` (about 67 MB) from this project. See [ROADMAP.md](ROADMAP.md).

## Documentation

- [ARCHITECTURE.md](ARCHITECTURE.md): modules, data model, key algorithms
- [DESIGN.md](DESIGN.md): visual and interaction design decisions
- [ROADMAP.md](ROADMAP.md): what's next, including Swift Student Challenge packaging
- [PROGRESS.md](PROGRESS.md): what is done and what was verified
- [TESTING.md](TESTING.md): test plan and results

## Data and credits

- Country shapes come from [Natural Earth](https://www.naturalearthdata.com/) (1:50m admin-0 countries, public domain). They are preprocessed by `Tools/build_world_map.py` into a compact 308 KB binary file, `world.atlasmap`.
- Street maps contain data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, available under the [Open Database License](https://opendatacommons.org/licenses/odbl/). They were prepared from the [Protomaps](https://protomaps.com) basemap into `streets.atlasmap`. The whole world has coastlines, land cover and big cities; every place in the sample trips has streets and buildings. The sample drives and train rides follow OpenStreetMap roads and tracks. The app shows the credit on the map and under **Footprints → ⓘ**.
- The place catalog (`catalog.json`, 435 entries) is hand-curated sample data with approximate coordinates. `Tools/build_catalog.py` generates it.
- The app icon is drawn with Core Graphics by `Tools/make_app_icon.swift`.
- All flight numbers, schedules, reservations and people in the sample data are **illustrative**. They are not live or verified information.
