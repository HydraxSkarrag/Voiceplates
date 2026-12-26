import AppKit

/// Reports which of the apps chosen in the menu are running.
@MainActor
final class AppWatcher {
    private var observation: NSKeyValueObservation?
    private(set) var runningNames: [String] = []
    var onChange: (() -> Void)?

    func start() {
        observation = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh() } }
        }
    }

    func refresh() {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let names = Settings.selectedApps.filter { running.contains($0.key) }.map(\.value).sorted()
        guard names != runningNames else { return }
        runningNames = names
        onChange?()
    }

    /// Apps with a window or Dock icon that are open right now, for adding them to the selection.
    static func candidates() -> [NSRunningApplication] {
        var seen = Set(Settings.selectedApps.keys)
        if let own = Bundle.main.bundleIdentifier { seen.insert(own) }
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.localizedName != nil }
            .filter { $0.bundleIdentifier.map { seen.insert($0).inserted } ?? false }
            .sorted { $0.localizedName!.localizedCaseInsensitiveCompare($1.localizedName!) == .orderedAscending }
    }
}
