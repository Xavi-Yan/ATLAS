# ATLAS Design

## Principles

1. **The map is the home screen.** The trip is something you *see*. Trip, Friends and Footprints all use the same layout: a full-screen map with a content panel over it. The panel never fully hides the map, and the tab bar stays visible.
2. **One timeline.** Transport, stays, places and restaurants share one chronological list, grouped by local day. A stay is one record that shows up twice: as a check-in and as a check-out.
3. **Honest data.**
   - ATLAS never invents operational status such as delays or gates.
   - It never marks a journey "completed" just because time passed. Only the user confirms.
   - Approximate routes are drawn dashed. Straight-line fallbacks are drawn dotted.
   - Sample data is labelled as illustrative.
4. **Private by default.** Sharing is opt-in per trip and per category. Addresses, reservation references, notes, photos and real-time location are never shared. A friend's status line says "Maya's plan: Lisbon", not "Maya is in Lisbon".
5. **Native first.** The app uses system components where they fit: Form, List, `searchable`, PhotosPicker, `sensoryFeedback` and the `Tab` API. Custom components exist only where the system has no equivalent (the offline map, the always-visible panel) or where the Field Atlas look needs them (buttons, tabs, badges).

## Visual language

**Field Atlas**: parchment, ink and thin rules, like a printed atlas or a traveler's notebook. It fits the name, and it keeps the app quiet so the places stand out. Everything is defined in `DesignTokens.swift` and `StreetMapStyle`.

- **Map.** Pale sea, parchment land, soft green parks, with lines of latitude and longitude at world zoom. Routes are drawn in ink on top.
- **Paper and rules.** Pages are paper, cards are a lighter sheet with a thin outline, and the panel's top edge has the double rule of a printed map. No textures, no fake folds.
- **Light and dark.** Dark mode is the same atlas by lamplight: the map, the panel and every colour have a dark version. The map redraws when the appearance changes.
- **Category colours**:

  | Category | Colour |
  |---|---|
  | Flight | brick red |
  | Train | forest green |
  | Road | sepia |
  | Ferry | teal |
  | Stay | ochre |
  | Place | ink blue |
  | Dining | plum |

  The same colour is used on the map, in itinerary icons and in Footprints bars. Tests check that text in these colours has a contrast of at least 4.5 : 1 on paper and on cards, in both appearances.
- **Typography.** Names and titles are set in the system serif, details in the system sans serif. Both follow Dynamic Type. Section labels are written normally, not in capitals. Times use monospaced digits.
- **Buttons.** The main action is a solid brick-red block, others are outlined. Cancel and Done stay neutral, so red never suggests a warning there.
- **Status.**
  - Status badges look like small rubber stamps and are used sparingly. Completed rows show a small check on the icon.
  - Cancelled and skipped rows are muted.
  - "+1" or "−1" in amber flags an arrival on a different local day.
- **Time zones.** Every time is shown in the local zone of the event, with its abbreviation: "10:50 AM CST → 2:25 PM JST". A small table supplies the familiar abbreviations (JST, CET, BST…) where Foundation would print "GMT+9".

## Interaction

- **Tab bar.** Trip, Friends and Footprints share one bar. Add Trip is an action, not a place, so it sits apart in its own circle. It uses the system's `.prominent` tab role on iOS 27 and the search role's placement on iOS 26.
- **One frame, three pages.** Switching tabs changes only the content. The panel keeps its height, and the title, buttons and chips stay in the same places. Opening a friend or a past trip keeps the same frame too.
- **Scroll to expand.** Dragging up anywhere on the panel raises it before its content scrolls. Dragging down at the top of the content lowers it. A quick flick moves one height at a time.
- **Panel heights.**
  - *Compact*: the header only, so the whole map is visible.
  - *Medium*: the default.
  - *Large*: maximum list space.
- **Bidirectional selection.** Tapping a row selects its map object and scrolls the map to it. Tapping a marker or route selects its row and opens a callout.
- **Zoom-dependent detail.** At world zoom you see routes and city summaries. Zooming in reveals individual places, then labels.
- **Rapid add.** After saving, "Add Another" keeps the last date and city, so a whole day of restaurants and sights can be entered quickly.
- **Empty states always offer the next action.** A new trip shows four large add tiles. With no trip at all, the app offers Create Trip and past trips.

### Plans Changed

- **One set of controls.** What Apple Intelligence understood appears in the same delay and keep controls the traveler can set by hand. Mistakes are visible and easy to correct.
- **Preview before saving.** The map can't show "moved to another day", so the preview shows one day at a time with numbered stops. The plan that moves is faded and struck through on its old day and orange on its new one.
- **Honest labels.** Text written by the model says so. Suggestions mention what ATLAS doesn't know, such as opening hours.
- **No accidental apply.** "Apply to Trip" ignores taps for the first moment, because it appears where "See New Plan" was. Undo stays on the journey.

### Check My Plan

- **Show both sides.** A warning puts the two entries next to each other, so the traveler can see the problem and not just read about it.
- **Where the decision is made.** In a form, the warning sits directly above the dates, and disappears the moment they fit.
- **A suggestion, not an error.** Orange, never red. "This Is Fine" is always there, and saving is never blocked.
- **Paste Confirmation shows its sources.** Every detail has the line it came from under it and its own switch.

### Show This to Staff

- **Made to be read by someone else.** Black on white even in dark mode, the request largest, the local language first with English under it. The screen stays awake.
- **One tap.** The button sits beside the itinerary row, not inside it, so the row still opens the journey. The last request used comes back next time.
- **Text never breaks inside a word.** It shrinks to fit the longest word or phrase, then the card's height, and scrolls only when nothing fits.

## Accessibility

- Every icon-only control has an accessibility label. Map markers expose their name and category as buttons.
- The panel grabber is adjustable, so VoiceOver users can swipe up or down to change the detent.
- With Reduce Motion on, camera moves happen without animation and pan momentum is disabled.
- Colour is never the only signal: modes have distinct SF Symbols, and statuses have text.
- The rating control reports the selected star.

## Known design limitations

- **Street detail only where it's bundled.** Every place in the sample trips has streets and buildings. Elsewhere the map shows coastlines, land cover, borders and big cities, but no streets. Adding areas makes the app larger; see `Tools/street_map_areas.json`.

## Credits

The idea of a full-screen trip map with a panel over it comes from travel apps such as Flighty. The look, the offline map and the features are ATLAS's own.
