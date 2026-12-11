import Foundation
import SwiftData

/// One thing eaten or drunk: when, what it was, and optionally a photo of it.
///
/// Deliberately holds no calories. The point of the log is an honest record of
/// what was on the plate; estimating energy from it happens afterwards, from
/// the photo and the description together.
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
    var createdAt: Date
    var updatedAt: Date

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
