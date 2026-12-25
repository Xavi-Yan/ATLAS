import SwiftUI
import SwiftData

/// One warning: what doesn't add up, the entries behind it side by side, and what to do.
struct PlanWarningCard: View {
    let warning: PlanWarning
    /// The entry being edited, marked "This one".
    var current: ItineraryRef?
    var onOpen: ((ItineraryRef) -> Void)?
    var onFix: ((PlanWarning.Fix) -> Void)?
    var onAddStay: ((PlanWarning.Nights) -> Void)?
    let onHide: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Symbols differ in height; one height keeps the two titles level.
    @ScaledMetric(relativeTo: .caption) private var iconHeight = 16.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Label {
                    Text(warning.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                Text(warning.detail).font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)

            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                ForEach(warning.items) { item in
                    if let onOpen {
                        Button { onOpen(item.ref) } label: { tile(item) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens this entry")
                    } else {
                        tile(item)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            let buttons = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            buttons {
                if let fix = warning.fix, let onFix {
                    Button(fix.title) { onFix(fix) }.buttonStyle(.borderedProminent)
                } else if let nights = warning.nights, let onAddStay {
                    Button("Add Stay") { onAddStay(nights) }.buttonStyle(.borderedProminent)
                }
                Button("This Is Fine", action: onHide).buttonStyle(.bordered)
            }
            .font(.subheadline.weight(.semibold))
            .buttonBorderShape(.capsule)
        }
    }

    private func tile(_ item: PlanWarning.Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: item.symbol).foregroundStyle(item.ref.category.color).accessibilityHidden(true)
                if item.ref == current { Text("This one").foregroundStyle(.secondary) }
            }
            .font(.caption.weight(.semibold))
            .frame(minHeight: iconHeight)
            Text(item.title.isEmpty ? "New journey" : item.title).font(.footnote.weight(.semibold)).foregroundStyle(Color.primary)
            Text(item.detail).font(.caption).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 10, style: .continuous))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The warnings an unsaved entry would cause, inside its form. They never stop a save.
struct PlanWarningSections: View {
    let warnings: [PlanWarning]
    let current: ItineraryRef
    var onFix: ((PlanWarning.Fix) -> Void)?
    let onHide: (PlanWarning) -> Void

    var body: some View {
        ForEach(warnings) { warning in
            Section {
                // Only offer the fix when it changes the entry on screen.
                let canFix = warning.fix.map { .stay($0.stayID) == current } ?? false
                PlanWarningCard(warning: warning, current: current, onFix: canFix ? onFix : nil) { onHide(warning) }
                    .padding(.vertical, 4)
            }
        }
    }
}

/// On the trip page, when something needs a look.
struct PlanCheckBanner: View {
    let warnings: [PlanWarning]
    let onReview: () -> Void

    var body: some View {
        Button(action: onReview) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Format.count(warnings.count, "thing")) to check").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                    if let first = warnings.first { Text(first.title).font(.caption).foregroundStyle(.secondary) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .cardBackground()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// "Check My Plan": every warning in the trip.
struct PlanCheckView: View {
    let trip: Trip
    let onOpen: (ItineraryRef) -> Void
    let onAddStay: (PlanWarning.Nights) -> Void
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let all = trip.planWarnings(today: app.today)
        let shown = all.filter { !trip.hiddenWarnings.contains($0.id) }
        let hiddenCount = all.count - shown.count
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if shown.isEmpty {
                        ContentUnavailableView("Nothing to Check", systemImage: "checkmark.circle",
                                               description: Text("Your stays, journeys and timed plans fit together."))
                            .padding(.top, 40)
                    }
                    ForEach(shown) { warning in
                        PlanWarningCard(warning: warning, onOpen: onOpen, onFix: apply, onAddStay: onAddStay) { hide(warning) }
                            .padding(14)
                            .cardBackground()
                            .transition(.opacity)
                    }
                    if hiddenCount > 0 {
                        Button("Show \(Format.count(hiddenCount, "Hidden Warning"))") { save { trip.hiddenWarnings = [] } }
                            .font(.subheadline)
                            .frame(maxWidth: .infinity)
                    }
                    Text("ATLAS compares only what's in this trip. It can't see opening hours, availability or live times.")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
                }
                .padding(Metrics.hPadding)
            }
            .navigationTitle("Check My Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func hide(_ warning: PlanWarning) { save { trip.hiddenWarnings.insert(warning.id) } }

    private func apply(_ fix: PlanWarning.Fix) {
        guard let stay = trip.stays.first(where: { $0.id == fix.stayID }) else { return }
        save { stay.move(fix.edge, to: fix.day) }
    }

    private func save(_ change: () -> Void) {
        withAnimation(.snappy) { change() }
        trip.touch()
        try? context.save()
    }
}

extension Stay {
    /// Changes one date and keeps its local time.
    func move(_ edge: PlanWarning.Fix.Edge, to day: DayKey) {
        switch edge {
        case .checkIn:
            checkInDay = day
            if let time = checkInTime { checkInTime = TimeMath.combine(day, time: time, in: timeZone) }
        case .checkOut:
            checkOutDay = day
            if let time = checkOutTime { checkOutTime = TimeMath.combine(day, time: time, in: timeZone) }
        }
    }
}
