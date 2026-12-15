import Foundation
import SwiftData

/// Writes to the food log, keeping each entry and its photo file in step.
enum FoodLog {
    /// What the editor hands over. `newPhotoJPEG` replaces the photo;
    /// `removePhoto` drops it without a replacement.
    struct Draft {
        var eatenAt: Date = .now
        var summary: String = ""
        var notes: String = ""
        var newPhotoJPEG: Data?
        var removePhoto = false
        /// Calories typed by hand. `nil` leaves estimating to Claude.
        var manualKcal: Double?
    }

    /// An entry has to say something: a photo, a description, or both.
    static func isWorthSaving(_ draft: Draft, existingPhoto: Bool = false) -> Bool {
        let hasPhoto = draft.newPhotoJPEG != nil || (existingPhoto && !draft.removePhoto)
        return hasPhoto || !draft.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @discardableResult
    static func add(
        _ draft: Draft,
        in context: ModelContext,
        photos: FoodPhotoStore = .shared
    ) throws -> FoodEntry {
        let entry = FoodEntry()
        apply(draft, to: entry, photos: photos)
        context.insert(entry)
        try context.save()
        return entry
    }

    static func update(
        _ entry: FoodEntry,
        with draft: Draft,
        in context: ModelContext,
        photos: FoodPhotoStore = .shared
    ) throws {
        apply(draft, to: entry, photos: photos)
        entry.updatedAt = .now
        try context.save()
    }

    static func delete(_ entry: FoodEntry, in context: ModelContext, photos: FoodPhotoStore = .shared) throws {
        if let fileName = entry.photoFileName {
            photos.delete(fileName)
        }
        context.delete(entry)
        try context.save()
    }

    /// Entries grouped by the local day they were eaten on, newest day first,
    /// and in the order eaten within a day.
    static func days(_ entries: [FoodEntry], calendar: Calendar = .current) -> [(day: Date, entries: [FoodEntry])] {
        Dictionary(grouping: entries) { calendar.startOfDay(for: $0.eatenAt) }
            .map { (day: $0.key, entries: $0.value.sorted { $0.eatenAt < $1.eatenAt }) }
            .sorted { $0.day > $1.day }
    }

    /// Writes an automatic estimate onto an entry.
    static func apply(_ estimate: FoodEstimate, to entry: FoodEntry) {
        entry.estimatedKcal = estimate.kcal
        entry.kcalLow = estimate.kcalLow
        entry.kcalHigh = estimate.kcalHigh
        entry.proteinGrams = estimate.proteinGrams
        entry.estimateBasis = estimate.basis
        entry.estimateSourceRaw = FoodEstimateSource.claude.rawValue
    }

    private static func clearEstimate(of entry: FoodEntry) {
        entry.estimatedKcal = nil
        entry.kcalLow = nil
        entry.kcalHigh = nil
        entry.proteinGrams = nil
        entry.estimateBasis = ""
        entry.estimateSourceRaw = ""
    }

    private static func apply(_ draft: Draft, to entry: FoodEntry, photos: FoodPhotoStore) {
        let summary = draft.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let contentChanged = summary != entry.summary || notes != entry.notes
            || draft.newPhotoJPEG != nil || (draft.removePhoto && entry.photoFileName != nil)
        if let manual = draft.manualKcal {
            clearEstimate(of: entry)
            entry.estimatedKcal = manual
            entry.estimateSourceRaw = FoodEstimateSource.manual.rawValue
        } else if entry.estimateSource == .manual || contentChanged {
            // The hand figure was withdrawn, or the estimate describes food the
            // entry no longer says: either way it is due a fresh one.
            clearEstimate(of: entry)
        }
        entry.eatenAt = draft.eatenAt
        entry.summary = summary
        entry.notes = notes
        if let jpeg = draft.newPhotoJPEG {
            // Write the new file before letting go of the old one, so a failed
            // write leaves the entry with the photo it already had.
            if let fileName = try? photos.save(jpeg, for: entry.id) {
                if let old = entry.photoFileName { photos.delete(old) }
                entry.photoFileName = fileName
            }
        } else if draft.removePhoto, let old = entry.photoFileName {
            photos.delete(old)
            entry.photoFileName = nil
        }
    }
}
