# ATLAS Roadmap

## Swift Student Challenge packaging

What Apple's Swift Student Challenge pages said when this was written (December 2026). **Re-check the official [eligibility](https://developer.apple.com/swift-student-challenge/eligibility/) and [terms](https://developer.apple.com/swift-student-challenge/policy/) pages before submitting.** Rules change every year.

- **Format.** Submit as a ZIP containing an **app playground (`.swiftpm`)** that opens in Swift Playground or Xcode. Some years also allow an Xcode app project. Package projects and command-line tools are not eligible.
- **Size.** Recent rounds list a ZIP limit far above ATLAS's size. Older rounds (around 2022) used a **25 MB** limit, which is the figure in the original brief. The 2027 terms allow **500 MB**. ATLAS is about 70 MB, nearly all of it the offline map, so it fits the 2027 limit but not the old 25 MB one.
- **Offline.** Judging happens offline, and every resource must be inside the ZIP. ATLAS already uses no network APIs at all.
- **No sign-in.** The app must work immediately. ATLAS seeds sample data on first launch, so a judge lands on the Japan trip. Its dates are fixed at May 19–28, 2027, so it is still ahead for every judge. Apple hasn't published a results date for 2027; if judging looks likely to run past mid-May, move `japanStart` in `SampleDataSeeder.swift`.
- **Three minutes.** The experience should be understandable in about three minutes. A suggested demo path:
  1. On the **Trip** tab, tap **Transport**, then the card button on the Tokyo → Kyoto train (May 23): **Show This to Staff**, in Japanese and English.
  2. Close the card, open the same train and tap **Plans Changed**.
  3. Say "My train gets in three hours late. Keep dinner." Preview both days on the map, then apply and undo.
  4. Back on **Trip**, tap **1 thing to check**: Osaka has no hotel. Tap **Add Stay**, **Paste Confirmation**, **Try a Sample**, **Read Message**, **Use These**. The booking starts a day late, so tap **Change check-in to May 25** and save.
  5. Open **Footprints** for the world map and statistics of past trips.
  6. Tap the trip name on **Trip**, choose **London & Paris**, and open Dishoom to see its memory and illustration.
  7. Open **Friends** to see privacy-first sharing.
- **English only.** All UI and docs are in English.

### Building the submission (done)

The app playground is generated from this Xcode project, so there is only one copy of the code:

```bash
sh Tools/make_swiftpm.sh
```

This writes `Submission/ATLAS.swiftpm` and `Submission/ATLAS.zip` (about 67 MB). The script:

1. Copies `App`, `Models`, `Persistence`, `Services`, `Components` and `Features` into the package.
2. Copies the `.atlasmap` files and `catalog.json` into `Resources/` (`.process`), plus `Assets.xcassets` for the icon and accent colour.
3. Writes a `Package.swift` with an `.iOSApplication` product (iOS 26, iPhone and iPad, travel category). It uses the same compiler settings as the Xcode project: default `MainActor` isolation and approachable concurrency.

Resources load through `ResourceBundle.current`, which is `Bundle.module` inside a package and `Bundle.main` in the Xcode project. No source edits are needed between the two formats.

Re-run the script after any code change. Unit tests stay in the Xcode project, because app playgrounds can't host test targets.

**Still to check by hand:**

- Open the ZIP in the **Swift Playground app on iPad or Mac**. It has only been built and run through Xcode. The package uses `swift-tools-version: 6.2` (needed for `.defaultIsolation`), so it requires a Swift Playground version with a Swift 6.2 or later toolchain.
- Run it once with Wi-Fi off on a physical device.
- Have a **fluent Japanese speaker check** `staff_phrases.json`, then put their name in `checkedBy`. The wording is a draft.
- Try **Plans Changed** and **Paste Confirmation** on a real iPhone or iPad with Apple Intelligence on. Both work with the real model in the iPhone 17 simulator.
- Paste a few **real hotel confirmations**. Every message tested so far was made up.
- Time the demo path. With step 4 it may be longer than three minutes; step 6 or 7 can go.

## Next features

- **Check My Plan**
  - Read flight and train tickets, not only hotel bookings.
  - Suggest times for flexible plans around fixed bookings.
- **Show This to Staff**
  - More languages, French and Korean first, each checked by a fluent speaker.
  - Read the card aloud with a built-in voice.
  - Type your own request; Apple Intelligence picks the closest checked phrase and never writes one.
- **Map**
  - Street maps for more cities, or a download-a-city option, so trips people add themselves get streets too.
  - Optional MapKit mode for street-level detail when online, with the offline map kept as the default and fallback.
  - A dark-styled itinerary sheet to match the map.
- **Data entry**
  - Import a boarding pass (PKPass), or extract text from a confirmation photo with Vision.
  - A real `PlaceSearchProvider` backed by MapKit's `MKLocalSearch`, behind the existing protocol.
- **Platform**
  - Live Activities and widgets for the next journey and today's plan.
  - iPad layout: a sidebar plus the map, with the itinerary as an inspector.
- **Sharing**
  - Real sharing with friends (CloudKit shared zones), keeping the same per-category permissions.
- **Footprints**
  - Year-in-review summary cards, and exporting Footprints as an image.
- **Accessibility**
  - Audio graph descriptions for Footprints charts.
  - A VoiceOver rotor for itinerary days.

## Known limitations

- **No live status.** Flight and train status is never fetched. Users confirm completion themselves.
- **Approximate geometry.** Rail, road and ferry routes in the sample data are approximate, and are marked as such on the map.
- **Small catalog.** The catalog has 435 hand-curated places. Anything else must be added manually, and is positioned at its city.
