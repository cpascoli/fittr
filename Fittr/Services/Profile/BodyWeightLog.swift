import Foundation
import SwiftData

/// Keeps the profile's current weight equal to the most recent entry on record,
/// whatever order the entries are written in. Logging used to assume every new
/// entry was today's, so backfilling an older weigh-in would have overwritten
/// "current" with a stale number.
enum BodyWeightLog {
    @discardableResult
    static func record(
        weightKg: Double,
        on date: Date,
        profile: UserProfile,
        in context: ModelContext
    ) throws -> BodyWeightEntry {
        let entry = BodyWeightEntry(recordedAt: date, weightKg: weightKg)
        context.insert(entry)
        try syncCurrentWeight(of: profile, in: context)
        return entry
    }

    static func update(
        _ entry: BodyWeightEntry,
        weightKg: Double,
        on date: Date,
        profile: UserProfile,
        in context: ModelContext
    ) throws {
        entry.weightKg = weightKg
        entry.recordedAt = date
        try syncCurrentWeight(of: profile, in: context)
    }

    static func delete(_ entry: BodyWeightEntry, profile: UserProfile, in context: ModelContext) throws {
        context.delete(entry)
        try syncCurrentWeight(of: profile, in: context)
    }

    static let healthSource = "healthKit"

    struct HealthSyncCounts: Equatable {
        var added = 0
        var removed = 0
    }

    /// Adds readings from Health that are not already on record, matched by
    /// Health's own UUID so running the import again only picks up new ones.
    /// Returns how many were added.
    @discardableResult
    static func importFromHealth(
        _ samples: [HealthBodyMassSample],
        profile: UserProfile,
        in context: ModelContext
    ) throws -> Int {
        try syncWithHealth(samples, removingMissing: false, profile: profile, in: context).added
    }

    /// Makes the imported weigh-ins match Health: adds new readings and, with
    /// `removingMissing`, deletes imported ones Health no longer has, such as a
    /// wrong reading deleted in the Health app. Pass it only when `samples` is
    /// Health's complete history, or everything older would go too.
    ///
    /// Entries typed into Fittr are never touched. An empty `samples` removes
    /// nothing: Health hides its data entirely when read access is withdrawn, and
    /// that should not look like every reading having been deleted.
    @discardableResult
    static func syncWithHealth(
        _ samples: [HealthBodyMassSample],
        removingMissing: Bool,
        profile: UserProfile,
        in context: ModelContext
    ) throws -> HealthSyncCounts {
        let existing = try context.fetch(FetchDescriptor<BodyWeightEntry>())
        var counts = HealthSyncCounts()
        if removingMissing, !samples.isEmpty {
            let present = Set(samples.map(\.uuid))
            for entry in existing {
                guard let uuid = entry.healthKitUUID, !present.contains(uuid) else { continue }
                context.delete(entry)
                counts.removed += 1
            }
        }
        let known = Set(existing.compactMap(\.healthKitUUID))
        var added = 0
        for sample in samples where !known.contains(sample.uuid) {
            context.insert(
                BodyWeightEntry(
                    recordedAt: sample.recordedAt,
                    weightKg: sample.weightKg,
                    source: healthSource,
                    notes: sample.sourceName,
                    healthKitUUID: sample.uuid
                )
            )
            added += 1
        }
        counts.added = added
        try syncCurrentWeight(of: profile, in: context)
        return counts
    }

    /// The latest entry by date wins. With none left, the current weight falls
    /// back to the starting weight rather than keeping a number nothing supports.
    static func syncCurrentWeight(of profile: UserProfile, in context: ModelContext) throws {
        let entries = try context.fetch(FetchDescriptor<BodyWeightEntry>())
        let latest = entries.max { $0.recordedAt < $1.recordedAt }
        profile.currentWeightKg = latest?.weightKg ?? profile.startingWeightKg
        profile.updatedAt = .now
        try context.save()
    }
}
