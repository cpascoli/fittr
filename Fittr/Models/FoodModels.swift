import Foundation
import SwiftData

/// One thing eaten or drunk: when, what it was, and optionally a photo of it.
///
/// The entry is the record of what was on the plate. Its calories are an
/// estimate laid on top afterwards, from the photo and the description
/// together, and can be replaced by a figure typed by hand.
@Model
final class FoodEntry {
    @Attribute(.unique) var id: UUID
    var eatenAt: Date
    /// What it was, typed or dictated. May be empty when there is a photo.
    var summary: String
    /// Anything that changes how to read the entry: portion, who cooked it,
    /// "left half", "second one today".
    var notes: String
    /// File name inside `FoodPhotoStore`'s folder; the image is not in the store.
    var photoFileName: String?
    /// Energy estimate. `nil` until something has estimated it; the day it
    /// belongs to counts as incomplete until then. All of these are optional or
    /// defaulted so the store migrates; see `FittrSchema`.
    var estimatedKcal: Double?
    /// The honest range around the estimate. Absent for a figure typed by hand.
    var kcalLow: Double?
    var kcalHigh: Double?
    var proteinGrams: Double?
    /// One line on what the estimate assumed, such as portion size.
    var estimateBasis: String = ""
    /// `FoodEstimateSource` raw value, or empty when there is no estimate.
    var estimateSourceRaw: String = ""
    var createdAt: Date
    var updatedAt: Date

    var estimateSource: FoodEstimateSource? { FoodEstimateSource(rawValue: estimateSourceRaw) }

    init(
        id: UUID = UUID(),
        eatenAt: Date = .now,
        summary: String = "",
        notes: String = "",
        photoFileName: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.eatenAt = eatenAt
        self.summary = summary
        self.notes = notes
        self.photoFileName = photoFileName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

enum FoodEstimateSource: String {
    /// Estimated by Claude from the photo and description.
    case claude
    /// Typed in by hand; never overwritten by an automatic estimate.
    case manual
}
