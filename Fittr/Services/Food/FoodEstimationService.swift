import Foundation
import Observation
import SwiftData

/// Gets entries estimated and writes the result back, one request at a time.
/// Views read `inFlight` and `lastError` to show progress and failures.
@MainActor
@Observable
final class FoodEstimationService {
    var estimator: any FoodEstimating
    private(set) var inFlight: Set<UUID> = []
    private(set) var lastError: String?
    /// Entries that failed since launch, so a screen that asks for missing
    /// estimates each time it appears does not hammer a request that keeps failing.
    private var failed: Set<UUID> = []

    init(estimator: any FoodEstimating = ClaudeFoodEstimator()) {
        self.estimator = estimator
    }

    var isConfigured: Bool { estimator.isConfigured }

    /// Estimates `entry` unless it already has a figure. `retrying` clears an
    /// earlier failure, for when the person asks again by hand.
    func estimate(
        _ entry: FoodEntry,
        in context: ModelContext,
        photos: FoodPhotoStore = .shared,
        retrying: Bool = true
    ) async {
        let id = entry.id
        guard entry.estimatedKcal == nil, !inFlight.contains(id) else { return }
        guard retrying || !failed.contains(id) else { return }
        guard estimator.isConfigured else { return }

        let request = FoodEstimateRequest(
            summary: entry.summary,
            notes: entry.notes,
            photoJPEG: entry.photoFileName.flatMap { photos.data(for: $0) }
        )
        let photoAtRequest = entry.photoFileName
        inFlight.insert(id)
        defer { inFlight.remove(id) }
        do {
            let estimate = try await estimator.estimate(request)
            // The entry may have been deleted, edited or given a manual figure
            // while the request was out; an answer to an old question is dropped.
            guard
                entry.modelContext != nil, entry.estimatedKcal == nil,
                entry.summary == request.summary, entry.notes == request.notes,
                entry.photoFileName == photoAtRequest
            else { return }
            FoodLog.apply(estimate, to: entry)
            try context.save()
            failed.remove(id)
            lastError = nil
        } catch {
            failed.insert(id)
            lastError = error.localizedDescription
        }
    }

    /// Estimates every entry that has no figure yet, oldest first.
    func estimateMissing(in context: ModelContext, retrying: Bool = false) async {
        guard estimator.isConfigured else { return }
        let descriptor = FetchDescriptor<FoodEntry>(sortBy: [SortDescriptor(\.eatenAt)])
        let missing = ((try? context.fetch(descriptor)) ?? []).filter { $0.estimatedKcal == nil }
        for entry in missing {
            await estimate(entry, in: context, retrying: retrying)
        }
    }
}
