import SwiftUI

/// Presents the right add/edit flow for a request; all flows return to the originating trip.
struct EditorSheet: View {
    let request: EditorRequest
    let trip: Trip
    let session: AddSession
    let onSaved: (ItineraryRef?) -> Void

    var body: some View {
        AtlasNavigationStack {
            switch request {
            case .add(let kind):
                switch kind {
                case .flight, .train, .bus, .drive, .ferry:
                    JourneyFormView(trip: trip, mode: kind.travelMode ?? .flight, existing: nil, session: session, onSaved: onSaved)
                case .stay:
                    StayFormView(trip: trip, existing: nil, session: session, onSaved: onSaved)
                case .place:
                    VisitFormView(trip: trip, existing: nil, session: session, onSaved: onSaved)
                case .restaurant:
                    DiningFormView(trip: trip, existing: nil, session: session, onSaved: onSaved)
                }
            case .addStay(let nights):
                StayFormView(trip: trip, existing: nil, nights: nights, session: session, onSaved: onSaved)
            case .edit(let ref):
                editor(for: ref)
            case .editTrip:
                EditTripView(trip: trip)
            case .share:
                ShareTripView(trip: trip)
            case .memory(let attachment):
                MemoryEditorView(trip: trip, attachment: attachment, existing: nil)
            }
        }
    }

    @ViewBuilder
    private func editor(for ref: ItineraryRef) -> some View {
        switch ref {
        case .journey(let id):
            if let j = trip.journeys.first(where: { $0.id == id }) {
                JourneyFormView(trip: trip, mode: j.mode, existing: j, session: session, onSaved: onSaved)
            }
        case .stay(let id):
            if let s = trip.stays.first(where: { $0.id == id }) {
                StayFormView(trip: trip, existing: s, session: session, onSaved: onSaved)
            }
        case .visit(let id):
            if let v = trip.visits.first(where: { $0.id == id }) {
                VisitFormView(trip: trip, existing: v, session: session, onSaved: onSaved)
            }
        case .dining(let id):
            if let d = trip.diningVisits.first(where: { $0.id == id }) {
                DiningFormView(trip: trip, existing: d, session: session, onSaved: onSaved)
            }
        }
    }
}
