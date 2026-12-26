import SwiftUI

enum MemoryAttachment: Hashable, CustomStringConvertible {
    case trip, journey(UUID), stay(UUID), visit(UUID), dining(UUID)

    var description: String {
        switch self {
        case .trip: "trip"
        case .journey(let id): "j-\(id)"
        case .stay(let id): "s-\(id)"
        case .visit(let id): "v-\(id)"
        case .dining(let id): "d-\(id)"
        }
    }
}

/// Shows the detail page for one itinerary record inside the trip sheet.
struct RecordDetailHost: View {
    let ref: ItineraryRef
    let trip: Trip
    let isReadOnly: Bool
    let permissions: SharingPermissions?
    let bottomInset: CGFloat
    let onBack: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onAddMemory: (MemoryAttachment) -> Void
    let onOpenMemory: (Memory) -> Void
    let onFocus: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SheetDetailBar(title: title, onBack: onBack) {
                Button("Show on Map", systemImage: "scope", action: onFocus)
                if !isReadOnly {
                    Button("Edit", systemImage: "pencil", action: onEdit)
                    Button("Add Memory", systemImage: "photo.on.rectangle") { onAddMemory(attachment) }
                    Divider()
                    Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                }
            }
            ScrollView {
                detail
                    .padding(.horizontal, Metrics.hPadding)
                    .padding(.top, 4)
                    .movesPanelWhenScrolled()
            }
            .contentMargins(.bottom, bottomInset, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
    }

    private var memoryContext: MemoryContext {
        MemoryContext(isReadOnly: isReadOnly, showsMemories: permissions?.memories ?? true, showsPhotos: permissions == nil,
                      onAdd: { onAddMemory(attachment) }, onOpen: onOpenMemory)
    }

    private var attachment: MemoryAttachment {
        switch ref {
        case .journey(let id): .journey(id)
        case .stay(let id): .stay(id)
        case .visit(let id): .visit(id)
        case .dining(let id): .dining(id)
        }
    }

    private var title: String {
        switch ref {
        case .journey(let id): trip.journeys.first { $0.id == id }?.mode.title ?? "Journey"
        case .stay(let id): trip.stays.first { $0.id == id }?.category.title ?? "Stay"
        case .visit(let id): trip.visits.first { $0.id == id }?.place?.attractionCategory.title ?? "Place"
        case .dining(let id): trip.diningVisits.first { $0.id == id }?.place?.diningCategory.title ?? "Dining"
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch ref {
        case .journey(let id):
            if let j = trip.journeys.first(where: { $0.id == id }) {
                JourneyDetailView(journey: j, isShared: permissions != nil, memories: memoryContext)
            } else { missing }
        case .stay(let id):
            if let s = trip.stays.first(where: { $0.id == id }) {
                StayDetailView(stay: s, isShared: permissions != nil, memories: memoryContext)
            } else { missing }
        case .visit(let id):
            if let v = trip.visits.first(where: { $0.id == id }) {
                VisitDetailView(visit: v, isShared: permissions != nil, memories: memoryContext)
            } else { missing }
        case .dining(let id):
            if let d = trip.diningVisits.first(where: { $0.id == id }) {
                DiningDetailView(dining: d, isShared: permissions != nil, memories: memoryContext)
            } else { missing }
        }
    }

    private var missing: some View {
        ContentUnavailableView("Item Removed", systemImage: "questionmark.folder", description: Text("This item is no longer part of the trip."))
            .padding(.top, 30)
    }
}

/// What a detail page needs to show and add memories.
struct MemoryContext {
    var isReadOnly: Bool
    var showsMemories: Bool
    var showsPhotos: Bool
    var onAdd: () -> Void
    var onOpen: (Memory) -> Void
}

/// Trip-component detail footer: the linked trip and its memories.
struct MemoriesSection: View {
    let memories: [Memory]
    let context: MemoryContext

    var body: some View {
        if context.showsMemories && (!memories.isEmpty || !context.isReadOnly) {
            DetailSection(title: "Memories", trailing: context.isReadOnly ? nil : AnyView(
                Button("Add", systemImage: "plus", action: context.onAdd).font(.subheadline.weight(.semibold)).foregroundStyle(.tint).labelStyle(.titleAndIcon))) {
                if memories.isEmpty {
                    Button(action: context.onAdd) {
                        HStack(spacing: 12) {
                            Image(systemName: "photo.badge.plus").font(.title2).foregroundStyle(Palette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Add a memory").font(.atlas(.subheadline))
                                Text("A note, a photo, a moment worth keeping.").font(.caption).foregroundStyle(Palette.textSecondary)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .cardBackground()
                    }
                    .buttonStyle(.plain)
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(memories.sorted { $0.createdAt < $1.createdAt }) { memory in
                                Button { context.onOpen(memory) } label: {
                                    MemoryCard(memory: memory, showsPhotos: context.showsPhotos)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
    }
}

/// Shared status picker row used in detail pages.
struct StatusPickerCard<Value: Hashable & Identifiable>: View {
    let title: String
    let options: [Value]
    let label: (Value) -> String
    @Binding var selection: Value
    var isReadOnly = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).sectionLabelStyle().padding(.horizontal, 4)
            Picker(title, selection: $selection) {
                ForEach(options) { option in Text(label(option)).tag(option) }
            }
            .pickerStyle(.segmented)
            .disabled(isReadOnly)
            .sensoryFeedback(.selection, trigger: selection)
        }
    }
}
