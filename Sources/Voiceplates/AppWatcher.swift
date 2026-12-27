import AppKit

/// Reports which of the apps chosen in the settings are running.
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

    /// Apps to offer for the selection: World of Warcraft, and whatever is open right now with a Dock icon.
    static func candidates(besides selected: [String: String]) -> [AppChoice] {
        var names: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let id = app.bundleIdentifier, let name = app.localizedName { names[id] = name }
        }
        names[Settings.worldOfWarcraft.id] = Settings.worldOfWarcraft.name // calls itself “Wow” while running
        if let own = Bundle.main.bundleIdentifier { names[own] = nil }
        return AppChoice.sorted(names.filter { selected[$0.key] == nil })
    }
}

struct AppChoice: Identifiable {
    let id: String
    let name: String

    @MainActor var icon: NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path).copy() as? NSImage
        image?.size = NSSize(width: 16, height: 16)
        return image
    }

    static func sorted(_ names: [String: String]) -> [AppChoice] {
        names.map { AppChoice(id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
