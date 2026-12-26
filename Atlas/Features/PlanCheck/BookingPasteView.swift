import SwiftUI

/// Paste a hotel confirmation; Apple Intelligence labels it, Swift checks it, and the traveler
/// sees every fact beside the line it came from before it fills in the form.
struct BookingPasteView: View {
    @State private var session: BookingSession
    let onUse: (BookingFacts) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var left: Set<Row> = []
    @State private var reading: Task<Void, Never>?
    @FocusState private var isTyping: Bool

    enum Row: Hashable { case hotel, checkIn, checkOut, checkInTime, checkOutTime, rule }

    init(session: BookingSession, onUse: @escaping (BookingFacts) -> Void) {
        _session = State(initialValue: session)
        self.onUse = onUse
    }

    var body: some View {
        AtlasNavigationStack {
            AtlasForm {
                switch session.stage {
                case .facts: facts
                default: input
                }
            }
            .navigationTitle(session.stage == .facts ? "Is This Right?" : "Paste Confirmation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if session.stage == .facts { Button("Back") { session.startOver() } } else { Button("Cancel") { dismiss() } }
                }
                if session.stage == .facts {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Use These") {
                            onUse(chosen)
                            dismiss()
                        }
                        .fontWeight(.semibold)
                        .disabled(session.needsDateOrder || chosen.isEmpty)
                    }
                }
            }
            .animation(.snappy, value: session.stage)
        }
        .onDisappear { reading?.cancel() }
        .onChange(of: session.message) {
            // The old answer was about the old text.
            if case .declined = session.stage { session.startOver() }
        }
        .onChange(of: session.stage) { _, stage in
            switch stage {
            case .facts: AccessibilityNotification.Announcement("Booking read. Check the details.").post()
            case .declined(let reason): AccessibilityNotification.Announcement(reason).post()
            default: break
            }
        }
    }

    // MARK: The message

    @ViewBuilder private var input: some View {
        let isReading = session.stage == .reading
        Section {
            TextField("Paste or type the hotel's message", text: $session.message, axis: .vertical)
                .lineLimit(6...12)
                .focused($isTyping)
                .disabled(isReading)
            HStack {
                PasteButton(payloadType: String.self) { strings in
                    guard let text = strings.first else { return }
                    session.message = text
                    isTyping = false
                }
                .buttonBorderShape(.capsule)
                Spacer()
                Button("Try a Sample") {
                    session.message = BookingSession.sample(for: session.trip)
                    isTyping = false
                }
                .buttonStyle(.borderless)
            }
            .disabled(isReading)
        } footer: {
            Text("Read on this device by Apple Intelligence. The message isn't kept: only the details you use are saved.")
        }
        if case .declined(let reason) = session.stage {
            Section { Label(reason, systemImage: "questionmark.circle.fill").foregroundStyle(Palette.warning).font(.subheadline) }
        }
        Section {
            Button {
                isTyping = false
                left = []
                reading = Task { await session.read() }
            } label: {
                HStack {
                    if isReading { ProgressView() } else { Image(systemName: "apple.intelligence") }
                    Text(isReading ? "Reading…" : "Read Message").fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(isReading || session.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    // MARK: What it says

    @ViewBuilder private var facts: some View {
        let f = session.facts
        if let date = session.ambiguousDate {
            Section("How is \(date.text) written?") {
                Picker("Date order", selection: $session.dayFirst) {
                    ForEach([true, false], id: \.self) { first in
                        Text(date.readings[first ? 0 : 1].mediumText).tag(Bool?.some(first))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
        if !session.needsDateOrder {
            if !f.problems.isEmpty {
                Section {
                    ForEach(f.problems, id: \.self) { problem in
                        Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Palette.warning).font(.subheadline)
                    }
                }
            }
            Section {
                if let hotel = f.hotel { row(.hotel, "Hotel", hotel.value.name, hotel.line) }
                if let day = f.checkIn { row(.checkIn, "Check-in", day.value.fullText, day.line) }
                if let time = f.checkInTime { row(.checkInTime, "Check-in time", clock(time.value), time.line) }
                if let day = f.checkOut { row(.checkOut, "Check-out", day.value.fullText, day.line) }
                if let time = f.checkOutTime { row(.checkOutTime, "Check-out time", clock(time.value), time.line) }
                if let rule = f.arrivalRule { row(.rule, "Arriving late", "After \(clock(rule.minutes))", rule.line) }
            } footer: {
                Text("Compare each detail with the line it came from. Turn off anything that's wrong. Nothing is saved until you save the stay.")
            }
        }
    }

    private func row(_ row: Row, _ label: String, _ value: String, _ line: String) -> some View {
        Toggle(isOn: Binding(get: { !left.contains(row) }, set: { if $0 { left.remove(row) } else { left.insert(row) } })) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(Palette.textSecondary)
                Text(value).font(.body.weight(.semibold))
                Text("“\(line)”").font(.caption).foregroundStyle(Palette.textSecondary)
            }
        }
    }

    private func clock(_ minutes: Int) -> String {
        Format.time(TimeMath.clock(minutes / 60 % 24, minutes % 60, in: .current), in: .current)
    }

    private var chosen: BookingFacts {
        var f = session.facts
        if left.contains(.hotel) { f.hotel = nil }
        if left.contains(.checkIn) { f.checkIn = nil }
        if left.contains(.checkOut) { f.checkOut = nil }
        if left.contains(.checkInTime) { f.checkInTime = nil }
        if left.contains(.checkOutTime) { f.checkOutTime = nil }
        if left.contains(.rule) { f.arrivalRule = nil }
        return f
    }
}
