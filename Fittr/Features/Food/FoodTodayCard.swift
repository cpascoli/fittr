import SwiftData
import SwiftUI

/// Today's food on the first screen the app opens to, with the two fastest
/// ways in: point the camera at the plate, or say what it was.
struct FoodTodayCard: View {
    @Query(sort: \FoodEntry.eatenAt, order: .reverse) private var entries: [FoodEntry]
    @State private var request: FoodEditorRequest?

    private var today: [FoodEntry] {
        entries.filter { Calendar.current.isDateInToday($0.eatenAt) }.reversed()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Food today")
                Spacer()
                NavigationLink {
                    FoodLogView()
                } label: {
                    HStack(spacing: 3) {
                        Text("Food log")
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.weight(.semibold))
                }
                .accessibilityIdentifier("today.foodLog")
            }
            if today.isEmpty {
                Text("Nothing logged yet today.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(today, id: \.id) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(entry.eatenAt.formatted(date: .omitted, time: .shortened))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(entry.summary.isEmpty ? "Photo" : entry.summary)
                                .font(.subheadline)
                                .lineLimit(1)
                            if entry.photoFileName != nil, !entry.summary.isEmpty {
                                Image(systemName: "camera.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("Has a photo")
                            }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Button {
                    request = FoodEditorRequest(start: .camera)
                } label: {
                    Label("Photo", systemImage: "camera.fill")
                }
                .buttonStyle(SecondaryGymButtonStyle(compact: true))
                .accessibilityIdentifier("today.foodPhoto")
                Button {
                    request = FoodEditorRequest(start: .text)
                } label: {
                    Label("Describe", systemImage: "mic.fill")
                }
                .buttonStyle(SecondaryGymButtonStyle(compact: true))
                .accessibilityIdentifier("today.foodDescribe")
            }
        }
        .fittrCard()
        .sheet(item: $request) { request in
            FoodEntryEditor(request: request)
        }
    }
}
