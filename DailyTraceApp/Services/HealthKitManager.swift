import Foundation
import HealthKit

/// Apple Health (HealthKit) daily step & walking/running distance sync.
@MainActor
final class HealthKitManager: ObservableObject {
    @Published var isAvailable: Bool = HKHealthStore.isHealthDataAvailable()
    @Published var isAuthorized: Bool = false

    private let store = HKHealthStore()

    private var readTypes: Set<HKObjectType> {
        var set: Set<HKObjectType> = []
        if let steps = HKObjectType.quantityType(forIdentifier: .stepCount) { set.insert(steps) }
        if let dist = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) { set.insert(dist) }
        return set
    }

    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
            isAuthorized = true
            return true
        } catch {
            isAuthorized = false
            return false
        }
    }

    func fetchDayMetrics(for dayString: String) async -> (steps: Int, distanceMeters: Double)? {
        guard isAvailable else { return nil }
        let start = Calendar.current.startOfDay(for: DateFormatting.date(from: dayString))
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return nil }

        async let stepsVal = queryCumulativeSum(identifier: .stepCount, unit: .count(), start: start, end: end)
        async let distVal = queryCumulativeSum(identifier: .distanceWalkingRunning, unit: .meter(), start: start, end: end)

        let s = await stepsVal
        let d = await distVal
        if s > 0 || d > 0 {
            isAuthorized = true
            return (Int(round(s)), d)
        }
        return nil
    }

    private func queryCumulativeSum(identifier: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return 0 }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                let val = stats?.sumQuantity()?.doubleValue(for: unit) ?? 0
                continuation.resume(returning: val)
            }
            store.execute(query)
        }
    }
}
