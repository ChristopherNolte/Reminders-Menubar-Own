import Observation
import ServiceManagement

/// Whether macOS opens the app when the user logs in. macOS keeps this setting, not the app.
@MainActor
@Observable
final class LoginItem {
    private(set) var isOn = false
    private(set) var problem: String?

    init() { refresh() }

    /// The user can also change it in System Settings.
    func refresh() {
        let status = SMAppService.mainApp.status
        isOn = status == .enabled
        problem = status == .requiresApproval
            ? "Allow this in System Settings, under General, then Login Items." : nil
    }

    func turn(on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refresh()
        } catch {
            refresh()
            problem = problem ?? error.localizedDescription
        }
    }
}
