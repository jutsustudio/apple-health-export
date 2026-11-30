import SwiftUI

@main
struct HealthExportApp: App {
    @State private var model = ExportViewModel()

    init() {
        AutomaticExportTask.register()
        // Registering is not asking. A request has to be submitted, and
        // resubmitted after every run, or the task never fires — which is
        // exactly what happened until now.
        AutomaticExportTask.reschedule()
    }

    var body: some Scene {
        WindowGroup {
            // Always dark: the glow look is built on a black ground.
            ExportView(model: model)
                .preferredColorScheme(.dark)
                .tint(Palette.glow)
        }
    }
}
