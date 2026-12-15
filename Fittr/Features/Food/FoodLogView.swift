import SwiftData
import SwiftUI

/// Everything logged as eaten, a day at a time, newest first.
struct FoodLogView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FoodEntry.eatenAt, order: .reverse) private var entries: [FoodEntry]
    @State private var request: FoodEditorRequest?

    var body: some View {
        List {
            if entries.isEmpty {
                EmptyStateView(
                    title: "No food logged yet",
                    systemImage: "fork.knife",
                    message: "Take a photo of what you eat, or describe it. A few honest weeks of this is what an intake estimate is built from."
                )
                .listRowBackground(Color.clear)
            }
            ForEach(FoodLog.days(entries), id: \.day) { group in
                Section {
                    ForEach(group.entries, id: \.id) { entry in
                        Button {
                            request = FoodEditorRequest(entry: entry)
                        } label: {
                            FoodEntryRow(entry: entry)
                        }
                        // Plain, or the list tints the whole row like a link.
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("food.row")
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Delete", role: .destructive) {
                                try? FoodLog.delete(entry, in: modelContext)
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text(FoodFormatting.dayTitle(group.day))
                        Spacer()
                        Text("\(group.entries.count) \(group.entries.count == 1 ? "entry" : "entries")")
                    }
                }
            }
        }
        .navigationTitle("Food log")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    request = FoodEditorRequest(start: .text)
                } label: {
                    Label("Log food", systemImage: "plus")
                }
                .accessibilityIdentifier("food.add")
            }
        }
        .sheet(item: $request) { request in
            FoodEntryEditor(request: request)
        }
    }
}

struct FoodEntryRow: View {
    let entry: FoodEntry

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let fileName = entry.photoFileName {
                FoodThumbnail(fileName: fileName)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.eatenAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text(entry.summary.isEmpty ? "Photo only" : entry.summary)
                    .font(.body)
                    .foregroundStyle(entry.summary.isEmpty ? .secondary : .primary)
                    .multilineTextAlignment(.leading)
                if !entry.notes.isEmpty {
                    Text(entry.notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                if let kcal = EnergyFormatting.entryKcal(entry) {
                    Text(kcal)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(FittrTheme.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

struct FoodThumbnail: View {
    let fileName: String
    var side: CGFloat = 56
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            FittrTheme.cardElevated
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
        .task(id: fileName) {
            image = await FoodPhotoStore.shared.thumbnail(for: fileName, maxPixelSide: side * 3)
        }
    }
}

enum FoodFormatting {
    static func dayTitle(_ day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }
}
