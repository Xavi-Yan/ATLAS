import SwiftUI

/// "Show This to Staff": a full-screen card to hold up to someone at a station, airport or pier.
struct StaffCardView: View {
    let journey: Journey
    @Environment(\.dismiss) private var dismiss
    @AppStorage("atlas.staffRequest") private var requestID = "elevator"
    @State private var side: StaffSide
    @State private var isChoosing = false

    init(journey: Journey) {
        self.journey = journey
        _side = State(initialValue: journey.staffSide())
    }

    private let book = StaffPhrasebook.shared

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let card = StaffCard.make(for: journey, side: side, requestID: requestID) {
                GeometryReader { space in
                    // The largest size that fits; past the smallest, the card scrolls.
                    ViewThatFits(in: .vertical) {
                        ForEach([1, 0.86, 0.74, 0.64, 0.55], id: \.self) { StaffCardText(card: card, scale: $0, width: space.size.width) }
                        ScrollView { StaffCardText(card: card, scale: 0.55, width: space.size.width) }
                    }
                }
                if let reason = card.englishOnlyReason {
                    Label(reason, systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24).padding(.top, 8)
                }
            } else {
                ContentUnavailableView("Nothing to show", systemImage: "person.text.rectangle",
                                       description: Text("Add a station to this journey first."))
            }
            Button { isChoosing = true } label: {
                Label("Change Request", systemImage: "text.bubble")
                    .fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.atlas)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // Leaves the room to the card.
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        // Black on white even in dark mode: the easiest to read at arm's length.
        .background(Color.white.ignoresSafeArea())
        .preferredColorScheme(.light)
        .sheet(isPresented: $isChoosing) { requestList }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var topBar: some View {
        HStack(spacing: 16) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(Color(.secondarySystemBackground), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            if journey.origin != nil && journey.destination != nil {
                Picker("Which station", selection: $side) {
                    ForEach(StaffSide.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }

    private var requestList: some View {
        let selected = book.request(id: requestID, side: side)?.id
        return AtlasNavigationStack {
            List(book.requests(for: side)) { request in
                Button {
                    requestID = request.id
                    isChoosing = false
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: request.symbol).font(.title3).foregroundStyle(Palette.accent)
                            .frame(width: 32).accessibilityHidden(true)
                        Text(request.text(in: "en", mode: journey.mode, side: side) ?? "").foregroundStyle(Palette.text)
                        Spacer(minLength: 8)
                        if request.id == selected {
                            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Palette.accent).accessibilityHidden(true)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .accessibilityAddTraits(request.id == selected ? .isSelected : [])
                .listRowBackground(Palette.card)
                .listRowSeparatorTint(Palette.rule)
            }
            .scrollContentBackground(.hidden)
            .paperBackground()
            .navigationTitle("What do you need?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { isChoosing = false } } }
        }
        .presentationDetents([.large])
    }
}

/// The part staff read. The staff's language is large; English sits under it for the traveler.
private struct StaffCardText: View {
    let card: StaffCard
    let scale: CGFloat
    let width: CGFloat
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .title) private var textScale: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 28 * scale) {
            VStack(alignment: .leading, spacing: 10 * scale) {
                line(card.place, size: 36, weight: .heavy)
                if let journey = card.journey { line(journey, size: 26, weight: .semibold) }
                if let time = card.time { line(time, size: 22, weight: .medium) }
            }
            Rectangle().fill(.black).frame(height: 3).accessibilityHidden(true)
            line(card.request, size: 44, weight: .bold, englishSize: 24)
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, margin).padding(.vertical, 24 * scale)
    }

    private func line(_ line: StaffCard.Line, size: CGFloat, weight: Font.Weight, englishSize: CGFloat = 18) -> some View {
        VStack(alignment: .leading, spacing: 4 * scale) {
            if line.local != nil {
                Text(marked(line)).font(font(size, weight, fitting: line.localPhrases))
                    .typesettingLanguage(.init(identifier: card.languageCode ?? "en"))
                Text(line.english).font(font(englishSize, .regular, fitting: line.english.split(separator: " "))).foregroundStyle(Color(white: 0.3))
            } else {
                Text(line.english).font(font(size, weight, fitting: line.english.split(separator: " ")))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken(line)))
    }

    /// The scaled size, or smaller if the longest piece wouldn't fit on one line, so large print
    /// never breaks inside a word.
    private func font(_ size: CGFloat, _ weight: Font.Weight, fitting pieces: [some StringProtocol]) -> Font {
        let wanted = size * scale * textScale
        // Measured in the heaviest weight, which is the widest.
        let measure = UIFont.systemFont(ofSize: wanted, weight: .heavy)
        let longest = pieces.map { (String($0) as NSString).size(withAttributes: [.font: measure]).width }.max() ?? 0
        let available = max(1, width - 2 * margin)
        return .system(size: longest > available ? wanted * available / longest : wanted, weight: weight)
    }

    /// Tagged with its language, so Japanese gets Japanese character shapes on a phone set to English.
    /// Word joiners keep each phrase on one line; a zero-width space lets the line break between them.
    private func marked(_ line: StaffCard.Line) -> AttributedString {
        let phrases = line.localPhrases.map { $0.map(String.init).joined(separator: "\u{2060}") }
        var result = AttributedString(phrases.isEmpty ? line.local ?? "" : phrases.joined(separator: "\u{200B}"))
        result.languageIdentifier = card.languageCode
        return result
    }

    /// What VoiceOver says: English for the traveler, then the local wording in its own voice.
    private func spoken(_ line: StaffCard.Line) -> AttributedString {
        var result = AttributedString(line.english)
        if let local = line.local {
            var tail = AttributedString((line.english.last?.isPunctuation == true ? " " : ". ") + local)
            tail.languageIdentifier = card.languageCode
            result += tail
        }
        return result
    }
}

/// Opens the card from the journey's own page.
struct StaffCardButton: View {
    let journey: Journey
    @Environment(AppState.self) private var app
    @State private var isPresented = false

    var body: some View {
        if journey.canShowToStaff(today: app.today) {
            Button { isPresented = true } label: {
                Label("Show This to Staff", systemImage: "person.text.rectangle")
                    .fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.atlas)
            .accessibilityHint("Shows a large-print card with this journey and a request")
            .fullScreenCover(isPresented: $isPresented) { StaffCardView(journey: journey) }
        }
    }
}
