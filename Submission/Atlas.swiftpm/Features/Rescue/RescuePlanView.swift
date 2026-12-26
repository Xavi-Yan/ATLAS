import SwiftUI
import SwiftData

/// The proposed plan: what happened, the affected day on the map and as a list, and the choice.
/// Nothing is saved until the traveler applies it.
struct RescuePlanView: View {
    @Bindable var session: RescueSession
    let onApplied: () -> Void
    @Environment(\.modelContext) private var context
    @State private var day: DayKey?
    @State private var applied = 0
    /// Apply sits where "See New Plan" was, so a double tap must not reach it.
    @State private var canApply = false

    var body: some View {
        ScrollView {
            if let plan = session.plan {
                let days = TripRescue.previewDays(plan, option: session.option)
                let shownDay = day.flatMap { days.contains($0) ? $0 : nil } ?? days[0]
                let stops = TripRescue.preview(plan, option: session.option, day: shownDay, trip: session.snapshot)
                VStack(alignment: .leading, spacing: 20) {
                    explanation
                    VStack(alignment: .leading, spacing: 10) {
                        if days.count > 1 {
                            Picker("Day", selection: Binding(get: { shownDay }, set: { day = $0 })) {
                                ForEach(days, id: \.self) { Text($0.weekdayText).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        } else {
                            Text(shownDay.weekdayText).sectionLabelStyle().padding(.horizontal, 4)
                        }
                        map(stops, plan: plan)
                        list(stops)
                    }
                    if let stop = plan.flexible { choices(plan, stop: stop) }
                    if !plan.needsAttention.isEmpty || !plan.lateArrivals.isEmpty { attention(plan) }
                }
                .padding(Metrics.hPadding)
            }
        }
        .atlasPage()
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                Button(action: apply) {
                    Text(session.plan?.flexible == nil || session.option == nil ? "Update Arrival Only" : "Apply to Trip")
                        .fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.atlasProminent)
                .disabled(!canApply)
            }
            .padding(.horizontal, Metrics.hPadding).padding(.bottom, 8)
        }
        .navigationTitle("New Plan")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: applied)
        .task {
            try? await Task.sleep(for: .seconds(0.8))
            canApply = true
        }
        .onChange(of: session.option) { _, option in
            // Show the day the plan moves to, so the choice is visible straight away.
            guard let option, let plan = session.plan else { return }
            withAnimation(.snappy) { day = option.kind == .skip ? plan.newArrivalDay : option.day }
        }
    }

    private func apply() {
        session.apply()
        try? context.save()
        applied += 1
        onApplied()
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(session.explanation)
                .font(.body)
                .contentTransition(.opacity)
            if session.explanationIsGenerated {
                Label("Written by Apple Intelligence, checked against your plans", systemImage: "apple.intelligence")
                    .font(.caption).foregroundStyle(Palette.textSecondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .animation(.smooth, value: session.explanation)
    }

    // MARK: Preview

    private func map(_ stops: [TripRescue.PreviewStop], plan: RescuePlan) -> some View {
        let content = Self.mapContent(stops, journey: session.journey, showsRoute: stops.contains { $0.state == .arrival })
        return MiniMapView(content: content, focusPoints: content.markers.map(\.point), maxZoom: 14, height: 230)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            // A new identity fits the camera again when the day or choice changes.
            .id(stops.map(\.id).joined() + (session.option?.id.rawValue ?? ""))
            .overlay(alignment: .bottomTrailing) {
                Text("© OpenStreetMap").font(.system(size: 9)).foregroundStyle(Palette.textSecondary).padding(8)
            }
    }

    static func mapContent(_ stops: [TripRescue.PreviewStop], journey: Journey, showsRoute: Bool) -> MapContent {
        var content = showsRoute ? MapContentBuilder.content(journey: journey) : MapContent()
        content.markers = stops.compactMap { stop in
            guard let c = stop.coordinate else { return nil }
            return MapMarker(id: stop.id, target: nil, kind: .poi, point: MapProjection.project(c), coordinate: c, symbol: stop.symbol,
                             color: stop.state == .added ? Palette.warning : stop.state == .arrival ? journey.mode.color : stop.category.color,
                             title: stop.name.replacingOccurrences(of: "Check in · ", with: ""), subtitle: stop.timeText,
                             isMuted: stop.number == nil, badge: stop.number.map(String.init) ?? "–")
        }
        return content
    }

    private func list(_ stops: [TripRescue.PreviewStop]) -> some View {
        VStack(spacing: 0) {
            ForEach(stops) { stop in
                PreviewRow(stop: stop)
                if stop.id != stops.last?.id { RuleLine().padding(.leading, 56) }
            }
        }
        .cardBackground()
    }

    // MARK: Choice

    private func choices(_ plan: RescuePlan, stop: RescueStop) -> some View {
        DetailSection(title: "What about \(stop.name)?") {
            VStack(spacing: 0) {
                ForEach(plan.options) { option in
                    let isOn = session.option == option
                    Button { session.option = option } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isOn ? Palette.accent : Palette.textSecondary)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(option.title).font(.atlas(.subheadline))
                                    if option == plan.recommended { StatusBadge(text: "Suggested", color: Palette.accent) }
                                }
                                Text(option.detail).font(.caption).foregroundStyle(Palette.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
                    if option.id != plan.options.last?.id { RuleLine().padding(.leading, 48) }
                }
            }
            .cardBackground()
            .sensoryFeedback(.selection, trigger: session.option)
            if session.usesAppleIntelligence { replyField }
        }
    }

    private var replyField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "apple.intelligence").foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
                TextField("Or say it: “same day, before dinner”", text: $session.reply)
                    .submitLabel(.send)
                    .onSubmit { Task { await session.choose() } }
                if session.isChoosing { ProgressView() }
            }
            .padding(12)
            .cardBackground()
            if let note = session.replyNote { Text(note).font(.caption).foregroundStyle(Palette.textSecondary).padding(.horizontal, 4) }
        }
    }

    private func attention(_ plan: RescuePlan) -> some View {
        DetailSection(title: "Needs you") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(plan.lateArrivals) { stop in
                    if let rule = stop.arrivalRule {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("You'll arrive after \(Format.time(rule.cutoff(on: stop.day, in: stop.timeZone), in: stop.timeZone)). Tell \(stop.name) you'll be late.")
                                if !rule.line.isEmpty { Text("Their message says: “\(rule.line)”").font(.caption).foregroundStyle(Palette.textSecondary) }
                            }
                        } icon: {
                            Image(systemName: "bed.double.fill").foregroundStyle(Palette.warning)
                        }
                        .font(.subheadline)
                    }
                }
                ForEach(plan.needsAttention) { stop in
                    Label {
                        Text(stop.hasReservation
                             ? "\(stop.name) at \(stop.timeText ?? "") is booked. Contact them to change it."
                             : "\(stop.name) at \(stop.timeText ?? "") no longer fits either. You can edit it in your trip.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warning)
                    }
                    .font(.subheadline)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground()
        }
    }
}

private struct PreviewRow: View {
    let stop: TripRescue.PreviewStop

    private var isGone: Bool { stop.number == nil }

    private var note: (text: String, color: Color)? {
        switch stop.state {
        case .arrival: ("New arrival", Palette.warning)
        case .lateCheckIn: ("Later than planned", Palette.warning)
        case .added: ("Moved here", Palette.warning)
        case .removed(let text): (text, Palette.textSecondary)
        case .missed: ("Starts before you arrive", .red)
        case .tight(let minutes): (minutes < 5 ? "Starts as you arrive" : "\(minutes) min after you arrive", Palette.warning)
        case .unchanged: nil
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(stop.number.map(String.init) ?? "–")
                .font(.footnote.weight(.bold).monospacedDigit())
                .foregroundStyle(isGone ? AnyShapeStyle(Palette.textSecondary) : AnyShapeStyle(Palette.onColor))
                .frame(width: 26, height: 26)
                .background(isGone ? AnyShapeStyle(Palette.fill) : AnyShapeStyle((stop.state == .added ? Palette.warning : stop.state == .arrival ? Palette.train : stop.category.color)), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(stop.name).font(.atlas(.subheadline)).strikethrough(isGone)
                if let note { Text(note.text).font(.caption.weight(.medium)).foregroundStyle(note.color) }
            }
            Spacer(minLength: 8)
            Text(stop.timeText)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(isGone ? Palette.textSecondary : Palette.text)
                .strikethrough(isGone)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .opacity(isGone ? 0.75 : 1)
        .accessibilityElement(children: .combine)
    }
}
