import Foundation
import Observation

@MainActor
@Observable
final class ExportViewModel {
    var plan: ExportPlan
    var progress = ExportProgress()
    var isRunning = false
    var result: ExportResult?
    var archiveState: ArchiveState = .idle
    var errorMessage: String?
    /// An alert needs a binding it can write back to. Driving one from
    /// `.constant(errorMessage != nil)` leaves it unable to dismiss itself.
    var showingError = false
    var uploadState: UploadState = .idle
    /// When the current run began, so the interface can show a live clock
    /// without owning a timer.
    var startedAt: Date?

    /// Zipping a large export takes real time. It used to run on the main
    /// actor, which froze the interface with nothing on screen to say why.
    enum ArchiveState: Equatable {
        case idle
        case working
        case ready(URL)
        case failed(String)

        var url: URL? {
            if case .ready(let url) = self { return url }
            return nil
        }
    }

    enum UploadState: Equatable {
        case idle
        case running(Double)
        case done(String)
        case failed(String)

        var isRunning: Bool {
            if case .running = self { return true }
            return false
        }
    }

    private var task: Task<Void, Never>?
    private let engine = ExportEngine()
    private let store: PlanStore

    init(store: PlanStore = PlanStore()) {
        self.store = store
        plan = store.load()
    }

    // MARK: - Selection

    var selectedTypeCount: Int { plan.types.count }
    /// Fixed for the life of the process: the catalog comes from the SDK the
    /// app was built against. Recomputing it inside a view body means
    /// rebuilding two sets on every frame of a scroll.
    let allTypeCount = ExportPlan.everything().types.count

    func toggle(_ format: ExportFormat) {
        if plan.formats.contains(format) {
            // Something has to be written, otherwise the run is a no-op.
            guard plan.formats.count > 1 else { return }
            plan.formats.remove(format)
        } else {
            plan.formats.insert(format)
        }
        save()
    }

    func toggle(type raw: String) {
        if plan.types.contains(raw) {
            plan.types.remove(raw)
        } else {
            plan.types.insert(raw)
        }
        save()
    }

    func setEarliest(_ date: Date?) {
        plan.startDate = date
        save()
    }

    func setTypes(_ raws: [String], chosen: Bool) {
        if chosen {
            plan.types.formUnion(raws)
        } else {
            plan.types.subtract(raws)
        }
        save()
    }

    func selectAllTypes(_ chosen: Bool) {
        plan.types = chosen ? ExportPlan.everything().types : []
        save()
    }

    /// Forgets where each type was left off, so the next run reads everything
    /// again. The only stored state the app has, and the only thing worth a
    /// reset button.
    func forgetSavedPosition() {
        AnchorStore().reset()
    }

    func save() {
        store.save(plan)
    }

    // MARK: - Running

    func start() {
        guard !isRunning else { return }
        isRunning = true
        startedAt = Date()
        errorMessage = nil
        result = nil
        archiveState = .idle
        uploadState = .idle
        progress = ExportProgress(stage: "Asking Health for permission", typesTotal: plan.types.count + 1)
        save()

        let plan = plan
        task = Task { [engine] in
            do {
                try await engine.requestAuthorization(for: plan)
                let outcome = try await engine.run(plan: plan) { update in
                    // The run already holds the model strongly, so a weak hop
                    // here would only pretend otherwise.
                    Task { @MainActor in self.progress = update }
                }
                self.result = outcome
                ExportHistory().prune(keeping: AutomaticExport().keep)
            } catch is CancellationError {
                self.errorMessage = nil
            } catch {
                self.errorMessage = error.localizedDescription
                self.showingError = true
            }
            self.isRunning = false
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isRunning = false
    }

    /// Off the main actor: the coordinator walks every file in the export, and
    /// on a full library that is not a moment.
    func prepareArchive() async {
        guard let result, archiveState == .idle else { return }
        archiveState = .working
        let directory = result.directory
        let outcome = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
            do {
                return .success(try Archive.zip(directory))
            } catch {
                return .failure(error)
            }
        }.value

        switch outcome {
        case .success(let url): archiveState = .ready(url)
        case .failure(let error): archiveState = .failed(error.localizedDescription)
        }
    }

    func upload(using settings: UploadSettings) {
        uploadState = .running(0)
        Task {
            await prepareArchive()
            guard let archive = archiveState.url else {
                uploadState = .failed("nothing to send")
                return
            }
            do {
                let name = try await WebDAVUploader(settings: settings).upload(archive) { fraction in
                    Task { @MainActor in self.uploadState = .running(fraction) }
                }
                uploadState = .done(name)
            } catch {
                uploadState = .failed(error.localizedDescription)
            }
        }
    }
}
