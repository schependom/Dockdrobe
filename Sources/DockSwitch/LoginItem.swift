import Foundation
import Observation
import ServiceManagement

/// Whether the app opens at login.
@Observable final class LoginItem {
    private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    private(set) var problem: String?

    /// On by default, the first time the installed app runs. After that it's the person's choice.
    func enableOnFirstRun() {
        let key = "loginItemConfigured"
        guard Bundle.main.bundlePath == "/Applications/DockSwitch.app",
              !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        set(true)
    }

    func set(_ enabled: Bool) {
        problem = nil
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = error.localizedDescription
        }
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled
        if status == .requiresApproval { problem = "Allow DockSwitch in System Settings > General > Login Items." }
    }
}
