import Foundation
import ServiceManagement

/// Start at login, registered with macOS as a regular login item.
@MainActor
enum LoginItem {
    private static let setUpKey = "didSetUpLoginItem"

    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// Switches autostart on once, on the first launch of the installed app. Later choices are left alone.
    static func enableOnFirstLaunch() {
        guard !UserDefaults.standard.bool(forKey: setUpKey),
              Bundle.main.bundlePath.contains("/Applications/") else { return }
        if setEnabled(true) == nil { UserDefaults.standard.set(true, forKey: setUpKey) }
    }

    /// Returns an error message, or nil on success.
    static func setEnabled(_ enabled: Bool) -> String? {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            NSLog("Login item: %@", error.localizedDescription)
            return error.localizedDescription
        }
    }
}
