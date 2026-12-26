import SwiftUI
import SwiftData

/// "Plans Changed": say what happened, check what ATLAS understood, then see the new plan.
struct PlansChangedView: View {
    @State private var session: RescueSession
    @State private var showsPlan = false
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss

    private static let presets = [30, 60, 120, 180]

    init(journey: Journey, trip: Trip) {
        self.init(session: RescueSession(journey: journey, trip: trip, reader: RescueAI.isReady ? OnDeviceRescueReader() : nil))
    }

    init(session: RescueSession) {
        _session = State(initialValue: session)
    }

    var body: some View {
        AtlasNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    journeyCard
                    if session.usesAppleIntelligence { messageCard } else { unavailableCard }
                    delayCard
                    if !session.choosableStops.isEmpty { keepCard }
                }
                .padding(Metrics.hPadding)
            }
            .atlasPage()
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                Button {
                    isTyping = false
                    session.makePlan()
                    showsPlan = true
                } label: {
                    Text("See New Plan").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.atlasProminent)
                .disabled(session.delayMinutes == 0 || session.isReading)
                .padding(.horizontal, Metrics.hPadding).padding(.bottom, 8)
            }
            .navigationTitle("Plans Changed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .navigationDestination(isPresented: $showsPlan) {
                RescuePlanView(session: session, onApplied: { dismiss() })
            }
        }
        .onAppear { OnDeviceRescueReader.prewarm() }
    }

    private var journeyCard: some View {
        let j = session.journey
        return HStack(spacing: 12) {
            CategoryIcon(symbol: j.mode.symbol, color: j.mode.color, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(j.title).font(.atlas(.headline))
                if let arrival = j.arrivalTime {
                    Text("Due in \(j.destination?.city ?? "") \(Format.day(arrival, in: j.arrivalTimeZone)) at \(Format.time(arrival, in: j.arrivalTimeZone))")
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Say it

    private var messageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("What happened?", systemImage: "apple.intelligence").font(.atlas(.headline))
            HStack(alignment: .bottom, spacing: 8) {
                TextField("My train gets in three hours late. Keep dinner.", text: $session.message, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($isTyping)
                    .submitLabel(.send)
                    .onSubmit(read)
                    .onChange(of: session.message) { _, text in
                        // Return adds a line in a multi-line field; here it means "send".
                        guard text.contains("\n") else { return }
                        session.message = text.replacingOccurrences(of: "\n", with: " ")
                        read()
                    }
                if session.isReading {
                    ProgressView().frame(width: 30, height: 30)
                } else {
                    Button("Read Message", systemImage: "arrow.up.circle.fill", action: read)
                        .foregroundStyle(session.message.trimmingCharacters(in: .whitespaces).isEmpty ? Palette.textTertiary : Palette.accent)
                        .labelStyle(.iconOnly)
                        .font(.title)
                        .disabled(session.message.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(12)
            .background(Palette.fill, in: .rect(cornerRadius: Metrics.rowCorner, style: .continuous))

            switch session.note {
            case .understood(let text):
                Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(Palette.success).font(.subheadline.weight(.semibold))
            case .question(let text):
                Label(text, systemImage: "questionmark.circle.fill").foregroundStyle(Palette.warning).font(.subheadline)
            case nil:
                Button("Try “3 hours late. Keep dinner.”") {
                    session.message = "3 hours late. Keep dinner."
                    read()
                }
                .foregroundStyle(.tint)
                .font(.subheadline)
                .disabled(session.isReading)
            }
            Text("Read by Apple Intelligence on this device. Nothing is sent anywhere.").font(.caption).foregroundStyle(Palette.textSecondary)
        }
        .padding(14)
        .cardBackground()
        .sensoryFeedback(.success, trigger: session.note) { _, new in if case .understood = new { true } else { false } }
        .onChange(of: session.note) { _, note in
            switch note {
            case .understood(let text): AccessibilityNotification.Announcement("Understood: \(text)").post()
            case .question(let text): AccessibilityNotification.Announcement(text).post()
            case nil: break
            }
        }
    }

    private var unavailableCard: some View {
        Label {
            Text("\(RescueAI.unavailableReason ?? "Apple Intelligence isn't available.") You can set everything below.")
        } icon: {
            Image(systemName: "apple.intelligence")
        }
        .font(.subheadline)
        .foregroundStyle(Palette.textSecondary)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private func read() {
        isTyping = false
        Task { await session.read() }
    }

    // MARK: Or set it

    private var delayCard: some View {
        DetailSection(title: "How late") {
            VStack(spacing: 14) {
                Stepper(value: $session.delayMinutes, in: 0...TripRescue.maxDelayMinutes, step: 15) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.delayMinutes == 0 ? "On time" : "\(Format.duration(TimeInterval(session.delayMinutes * 60))) late")
                            .font(.atlas(.title3).monospacedDigit())
                            .contentTransition(.numericText())
                        if session.delayMinutes > 0, let arrival = session.newArrival {
                            Text("New arrival \(Format.time(arrival, in: session.journey.arrivalTimeZone))").font(.subheadline).foregroundStyle(Palette.textSecondary)
                        }
                    }
                }
                .accessibilityValue(session.delayMinutes == 0 ? "On time" : "\(session.delayMinutes) minutes late")
                HStack(spacing: 8) {
                    ForEach(Self.presets, id: \.self) { minutes in
                        let isOn = session.delayMinutes == minutes
                        Button(Format.duration(TimeInterval(minutes * 60))) { session.delayMinutes = minutes }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .foregroundStyle(isOn ? AnyShapeStyle(Palette.onColor) : AnyShapeStyle(.primary))
                            .background(isOn ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.fill), in: .rect(cornerRadius: Metrics.rowCorner))
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .cardBackground()
            .animation(.snappy(duration: 0.2), value: session.delayMinutes)
            .sensoryFeedback(.selection, trigger: session.delayMinutes)
        }
    }

    private var keepCard: some View {
        DetailSection(title: "Keep as planned") {
            VStack(spacing: 0) {
                ForEach(session.choosableStops) { stop in
                    Toggle(isOn: Binding(get: { session.keep.contains(stop.ref) },
                                         set: { if $0 { session.keep.insert(stop.ref) } else { session.keep.remove(stop.ref) } })) {
                        HStack(spacing: 12) {
                            CategoryIcon(symbol: stop.symbol, color: stop.ref.category.color, size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(stop.name).font(.atlas(.subheadline))
                                Text([stop.timeText, stop.hasReservation ? "Reserved" : nil].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(Palette.textSecondary)
                            }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    if stop.id != session.choosableStops.last?.id { RuleLine().padding(.leading, 56) }
                }
            }
            .cardBackground()
            if session.choosableStops.contains(where: \.hasReservation) {
                Text("Reservations start out protected. ATLAS can't change a booking for you.")
                    .font(.caption).foregroundStyle(Palette.textSecondary).padding(.horizontal, 4)
            }
        }
    }
}

/// Shown on a journey: report a delay, or review and undo the last change.
struct PlansChangedSection: View {
    let journey: Journey
    let trip: Trip
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @State private var isPresented = false
    @State private var undoNote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let undo = journey.rescueUndo {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.triangle.branch").foregroundStyle(Palette.warning).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(undo.summary).font(.atlas(.subheadline))
                        Text("Changed because of the delay").font(.caption).foregroundStyle(Palette.textSecondary)
                    }
                    Spacer(minLength: 8)
                    Button("Undo") {
                        let restored = withAnimation(.snappy) { TripRescue.undo(journey: journey, trip: trip) }
                        try? context.save()
                        undoNote = restored ? nil : "The arrival is back to the original. You'd edited the moved stop since, so ATLAS left it alone."
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.atlas)
                }
                .padding(14)
                .cardBackground()
            }
            if let undoNote { Text(undoNote).font(.caption).foregroundStyle(Palette.textSecondary).padding(.horizontal, 4) }
            if journey.canReportDelay(today: app.today) && journey.arrivalTime != nil {
                let label = Label(journey.rescueUndo == nil ? "Plans Changed" : "Plans Changed Again", systemImage: "clock.badge.exclamationmark")
                    .fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 4)
                Group {
                    if journey.rescueUndo == nil {
                        Button { isPresented = true } label: { label }.buttonStyle(.atlasProminent)
                    } else {
                        Button { isPresented = true } label: { label }.buttonStyle(.atlas)
                    }
                }
                .accessibilityHint("Report a delay and see what it does to your trip")
            }
        }
        .sheet(isPresented: $isPresented) { PlansChangedView(journey: journey, trip: trip) }
    }
}
