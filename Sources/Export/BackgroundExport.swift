import BackgroundTasks
import Foundation

/// Exports and sends without being asked.
///
/// An incremental run is small by definition — whatever the watch wrote since
/// the last one — so it fits inside a processing task without the watchdog
/// becoming relevant. What it produces is uploaded and then deleted: a phone
/// cannot hold a gigabyte a day, and a copy that has reached the server is not
/// worth keeping on the device that made it.
///
/// iOS decides when this actually runs. `earliestBeginDate` is a floor, not a
/// promise; a phone that is never charged overnight may go days without one.
enum AutomaticExportTask {
    static let identifier = (Bundle.main.bundleIdentifier ?? "app") + ".export"

    /// `BGProcessingTask` is a plain Objective-C object with no Sendable
    /// promise, and the scheduler hands it to a `@Sendable` callback. It is
    /// only ever touched from the main actor here, which is what the box says.
    private struct Handover: @unchecked Sendable {
        let task: BGProcessingTask
    }

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let processing = task as? BGProcessingTask else { return }
            let handover = Handover(task: processing)
            Task { @MainActor in
                await handle(handover.task)
            }
        }
    }

    /// Called on every launch and after every manual run, because a request
    /// submitted once does not survive the task running: the system drops it
    /// and expects the app to ask again.
    static func reschedule(after interval: TimeInterval = 24 * 3600) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        guard AutomaticExport().isEnabled, UploadSettings.load().isUsable else { return }

        let request = BGProcessingTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        // The whole point is to put the export somewhere else.
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        // A refusal (background refresh off, too many pending requests) leaves
        // nothing to retry here: the next launch or run asks again.
        BGTaskScheduler.shared.submitTaskRequest(request) { _ in }
    }

    @MainActor
    private static func handle(_ task: BGProcessingTask) async {
        reschedule()

        let work = Task { @MainActor in
            let outcome = await run()
            AutomaticExport().lastOutcome = outcome
            task.setTaskCompleted(success: outcome.failure == nil)
        }
        task.expirationHandler = { work.cancel() }
        await work.value
    }

    /// Export what the plan asks for, send it, and leave nothing behind.
    static func run() async -> AutomaticExport.Outcome {
        var plan = PlanStore().load()
        plan.scope = .incremental
        // A route is a query per workout. The foreground run is the place for
        // that; here it would spend the whole window on GPS.
        plan.includeRoutes = false

        do {
            let result = try await ExportEngine().run(plan: plan) { _ in }
            let archive = try Archive.zip(result.directory)
            defer { try? FileManager.default.removeItem(at: archive) }

            _ = try await WebDAVUploader(settings: UploadSettings.load()).upload(archive)
            // Only once it is somewhere else.
            try? FileManager.default.removeItem(at: result.directory)
            ExportHistory().prune(keeping: AutomaticExport().keep)

            return .init(ranAt: Date(), records: result.recordsWritten, bytes: result.bytes, failure: nil)
        } catch {
            return .init(ranAt: Date(), records: 0, bytes: 0, failure: error.localizedDescription)
        }
    }
}
