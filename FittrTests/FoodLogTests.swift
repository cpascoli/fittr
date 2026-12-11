import Foundation
import ImageIO
import SwiftData
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Fittr

/// The food log is a record to estimate intake from, so an entry and its photo
/// must not drift apart: no orphaned files, no entries pointing at nothing.
struct FoodLogTests {
    @Test func anEntryNeedsAPhotoOrADescription() {
        #expect(!FoodLog.isWorthSaving(FoodLog.Draft(summary: "   ")))
        #expect(FoodLog.isWorthSaving(FoodLog.Draft(summary: "Cappuccino")))
        #expect(FoodLog.isWorthSaving(FoodLog.Draft(newPhotoJPEG: Data([1]))))
        #expect(FoodLog.isWorthSaving(FoodLog.Draft(), existingPhoto: true))
        #expect(!FoodLog.isWorthSaving(FoodLog.Draft(removePhoto: true), existingPhoto: true))
    }

    @Test func addingStoresTheTrimmedTextAndThePhotoFile() throws {
        let context = try makeContext()
        let photos = makePhotoStore()
        let eaten = Date(timeIntervalSince1970: 1_800_000_000)

        let entry = try FoodLog.add(
            FoodLog.Draft(eatenAt: eaten, summary: "  Pad thai \n", notes: " not very big ", newPhotoJPEG: jpeg()),
            in: context,
            photos: photos
        )

        #expect(entry.eatenAt == eaten)
        #expect(entry.summary == "Pad thai")
        #expect(entry.notes == "not very big")
        let fileName = try #require(entry.photoFileName)
        #expect(photos.data(for: fileName) != nil)
        #expect(try context.fetch(FetchDescriptor<FoodEntry>()).count == 1)
    }

    @Test func replacingAPhotoRemovesTheOldFile() throws {
        let context = try makeContext()
        let photos = makePhotoStore()
        let entry = try FoodLog.add(FoodLog.Draft(newPhotoJPEG: jpeg()), in: context, photos: photos)
        let first = try #require(entry.photoFileName)

        try FoodLog.update(entry, with: FoodLog.Draft(summary: "Tom yum", newPhotoJPEG: jpeg()), in: context, photos: photos)

        let second = try #require(entry.photoFileName)
        #expect(second != first)
        #expect(photos.data(for: first) == nil)
        #expect(photos.data(for: second) != nil)
    }

    @Test func editingTextKeepsThePhoto() throws {
        let context = try makeContext()
        let photos = makePhotoStore()
        let entry = try FoodLog.add(FoodLog.Draft(newPhotoJPEG: jpeg()), in: context, photos: photos)
        let fileName = try #require(entry.photoFileName)

        try FoodLog.update(entry, with: FoodLog.Draft(summary: "Crab salad"), in: context, photos: photos)

        #expect(entry.photoFileName == fileName)
        #expect(photos.data(for: fileName) != nil)
    }

    @Test func removingAPhotoAndDeletingAnEntryBothDeleteTheFile() throws {
        let context = try makeContext()
        let photos = makePhotoStore()
        let kept = try FoodLog.add(FoodLog.Draft(summary: "Smoothie", newPhotoJPEG: jpeg()), in: context, photos: photos)
        let gone = try FoodLog.add(FoodLog.Draft(newPhotoJPEG: jpeg()), in: context, photos: photos)
        let keptFile = try #require(kept.photoFileName)
        let goneFile = try #require(gone.photoFileName)

        try FoodLog.update(kept, with: FoodLog.Draft(summary: "Smoothie", removePhoto: true), in: context, photos: photos)
        try FoodLog.delete(gone, in: context, photos: photos)

        #expect(kept.photoFileName == nil)
        #expect(photos.data(for: keptFile) == nil)
        #expect(photos.data(for: goneFile) == nil)
        #expect(try context.fetch(FetchDescriptor<FoodEntry>()).count == 1)
    }

    @Test func daysAreNewestFirstWithMealsInTheOrderEaten() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Singapore"))
        func at(_ day: Int, _ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        }
        let entries = [
            FoodEntry(eatenAt: at(10, 20), summary: "Pelmeni"),
            FoodEntry(eatenAt: at(11, 9), summary: "Cappuccino"),
            FoodEntry(eatenAt: at(10, 8), summary: "Croissant"),
            // Late at night still belongs to the day it was eaten on locally.
            FoodEntry(eatenAt: at(10, 23), summary: "Protein shake"),
        ]

        let days = FoodLog.days(entries, calendar: calendar)

        #expect(days.map(\.day) == [at(11, 0), at(10, 0)])
        #expect(days[1].entries.map(\.summary) == ["Croissant", "Pelmeni", "Protein shake"])
    }

    @Test func storedPhotosAreScaledDown() throws {
        let big = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1000)).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
        }

        let data = try #require(FoodPhotoStore.jpegForStorage(big))
        let stored = try #require(UIImage(data: data))

        #expect(max(stored.size.width, stored.size.height) * stored.scale == FoodPhotoStore.maxPixelSide)
        #expect(stored.size.width == stored.size.height * 2)
    }

    @Test func captureDateIsReadFromThePhoto() throws {
        let zone = try #require(TimeZone(identifier: "Asia/Singapore"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let taken = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 19, minute: 42, second: 5)))

        let withDate = jpeg(exifDate: "2026:12:10 19:42:05")

        #expect(FoodPhotoStore.captureDate(ofImageData: withDate, timeZone: zone) == taken)
        #expect(FoodPhotoStore.captureDate(ofImageData: jpeg(), timeZone: zone) == nil)
    }

    @Test func foodEntriesAreExportedAndOlderBackupsStillDecode() throws {
        let entry = FoodEntry(
            eatenAt: Date(timeIntervalSince1970: 1_800_000_000),
            summary: "Crab salad, \"small\"",
            notes: "shared",
            photoFileName: "a.jpg"
        )
        let backup = DataExportService.makeBackup(
            profile: nil, settings: nil, exercises: [], sessions: [], weights: [], records: [], food: [entry]
        )

        let decoded = try DataExportService.decodeBackup(from: DataExportService.jsonData(from: backup))
        #expect(decoded.foodEntries?.map(\.summary) == ["Crab salad, \"small\""])
        #expect(decoded.foodEntries?.first?.photoFileName == "a.jpg")

        let csv = String(decoding: try #require(DataExportService.csvBundle(from: backup)["food.csv"]), as: UTF8.self)
        #expect(csv.contains("\"Crab salad, \"\"small\"\"\",shared,a.jpg"))

        let old = Data(#"{"formatVersion":1,"exportedAt":"2026-11-02T09:00:00Z","exercises":[],"sessions":[],"bodyWeights":[],"personalRecords":[]}"#.utf8)
        #expect(try DataExportService.decodeBackup(from: old).foodEntries == nil)
    }

    // MARK: - Helpers

    private func makeContext() throws -> ModelContext {
        ModelContext(try FittrSchema.container(inMemory: true))
    }

    private func makePhotoStore() -> FoodPhotoStore {
        FoodPhotoStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("FoodLogTests-\(UUID().uuidString)", isDirectory: true)
        )
    }

    private func jpeg(exifDate: String? = nil) -> Data {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
        var properties: [CFString: Any] = [:]
        if let exifDate {
            properties[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal: exifDate]
        }
        CGImageDestinationAddImage(destination, image.cgImage!, properties as CFDictionary)
        CGImageDestinationFinalize(destination)
        return data as Data
    }
}
