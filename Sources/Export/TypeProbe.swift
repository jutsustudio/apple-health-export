import Foundation
import HealthKit

/// Asks each type whether it holds anything at all.
///
/// Until a run finishes, the app cannot say which of a hundred and ninety
/// types are worth asking for — and most of a stock library is empty, because
/// nobody records cervical mucus quality and a headphone. One sample is enough
/// to answer, so each type is asked for exactly one.
struct TypeProbe: Sendable {
    private let store = HKHealthStore()

    /// The identifiers that hold at least one sample.
    ///
    /// A type the user withheld reads as empty, which is honest: an export
    /// would not get anything from it either.
    func scan(
        _ raws: some Collection<String> & Sendable,
        onProgress: @Sendable @escaping (Int, Int) -> Void
    ) async -> Set<String> {
        let total = raws.count
        var done = 0
        var found: Set<String> = []

        // Eight at a time: HealthKit answers these from an index, and the
        // round trip dominates, so a little concurrency turns minutes into
        // seconds without flooding it.
        await withTaskGroup(of: (String, Bool).self) { group in
            var pending = raws.makeIterator()
            var running = 0

            func start() {
                while running < 8, let raw = pending.next() {
                    running += 1
                    group.addTask { (raw, await hasAnything(raw)) }
                }
            }
            start()

            while let (raw, any) = await group.next() {
                running -= 1
                done += 1
                if any { found.insert(raw) }
                onProgress(done, total)
                start()
            }
        }

        return found
    }

    private func hasAnything(_ raw: String) async -> Bool {
        guard let type = HealthStoreReader.objectType(forRaw: raw) else { return false }

        if let quantity = type as? HKQuantityType {
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: quantity)], sortDescriptors: [], limit: 1
            )
            return !((try? await descriptor.result(for: store)) ?? []).isEmpty
        }
        guard let category = type as? HKCategoryType else { return false }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: category)], sortDescriptors: [], limit: 1
        )
        return !((try? await descriptor.result(for: store)) ?? []).isEmpty
    }
}
