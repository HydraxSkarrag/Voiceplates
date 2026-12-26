import AppKit
import Combine
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let state = VoiceState()
    private let apps = AppWatcher()
    private lazy var panel = OverlayPanel(state: state)
    private lazy var source = DiscordVoiceSource(state: state)
    private var statusItem: NSStatusItem!
    private var setupWindow: NSWindow?
    private var observers: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        Migration.run()
        state.showEveryone = Settings.showEveryone
        state.showsProblems = Settings.onlyInSelectedApps

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu

        NSApp.mainMenu = Self.editMenu()

        LoginItem.enableOnFirstLaunch()
        apps.onChange = { [weak self] in self?.updateVisibility() }
        apps.start()
        // delivered later, because @Published reports a change before it takes effect
        state.$members.map(\.isEmpty).removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateVisibility() }.store(in: &observers)
        state.$connection.map(\.needsUser).removeDuplicates()
            .sink { [weak self] in self?.showIcon(problem: $0) }.store(in: &observers)

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        #if DEBUG
        state.$members.combineLatest(state.$connection).sink { members, connection in
            let list = members.map { $0.name + ($0.isSpeaking ? "*" : "") + ($0.isMuted ? "-" : "") }
            FileHandle.standardOutput.write(Data("STATE \(connection) [\(list.joined(separator: ","))]\n".utf8))
        }.store(in: &observers)
        menuNeedsUpdate(menu)
        FileHandle.standardOutput.write(Data("MENU \(Self.describe(menu))\n".utf8))
        #endif
        source.connect(askUser: Settings.testLogin)
        if Settings.clientID == nil { openSetup() }
    }

    private func updateVisibility() {
        let wanted = Settings.onlyInSelectedApps ? !apps.runningNames.isEmpty : !state.members.isEmpty
        if wanted || state.isPlacing {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
        #if DEBUG
        FileHandle.standardOutput.write(Data("VISIBLE \(panel.isVisible)\n".utf8))
        #endif
    }

    private func showIcon(problem: Bool) {
        statusItem.button?.image = NSImage(systemSymbolName: problem ? "exclamationmark.bubble.fill" : "person.wave.2.fill",
                                           accessibilityDescription: "Voiceplates")
    }

    @objc private func screensChanged() {
        if !state.isPlacing { panel.restorePosition() }
    }

    // MARK: Menu

    #if DEBUG
    private static func describe(_ menu: NSMenu) -> String {
        menu.items.filter { !$0.isSeparatorItem }.map { item in
            (item.state == .on ? "*" : "") + item.title + (item.submenu.map { " {" + describe($0) + "}" } ?? "")
        }.joined(separator: " | ")
    }
    #endif

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        addInfo(state.connection.text, to: menu)
        if Settings.onlyInSelectedApps {
            addInfo(apps.runningNames.isEmpty ? tr("None of the selected apps is running")
                : tr("Running: %@", apps.runningNames.joined(separator: ", ")), to: menu)
        } else if state.connection == .connected && state.members.isEmpty {
            addInfo(tr("Not in a voice channel"), to: menu)
        }
        add(state.connection.setupTitle, #selector(openSetup), to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: tr("Show Overlay"), action: nil, keyEquivalent: "").submenu = appsMenu()
        add(state.isPlacing ? tr("Keep This Position") : tr("Move Overlay"), #selector(togglePlacing), to: menu)
        add(tr("Also Show People Who Aren’t Speaking"), #selector(toggleShowEveryone), checked: state.showEveryone, to: menu)
        menu.addItem(.separator())
        let needsApproval = LoginItem.status == .requiresApproval
        add(needsApproval ? tr("Allow Start at Login in System Settings …") : tr("Start at Login"),
            #selector(toggleLoginItem), checked: LoginItem.status == .enabled, to: menu)
        menu.addItem(.separator())
        add(tr("Quit"), #selector(quit), to: menu)
    }

    private func appsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let selected = Settings.selectedApps
        let limited = Settings.onlyInSelectedApps
        add(tr("Whenever I’m in a Voice Channel"), #selector(showEverywhere), checked: !limited, to: menu)
        add(tr("Only While One of These Apps Is Running:"), #selector(showInSelectedApps), checked: limited, to: menu)

        // World of Warcraft stays in the list when it is switched off, so it can be switched on again
        let listed = selected.merging([Settings.worldOfWarcraft.id: Settings.worldOfWarcraft.name]) { name, _ in name }
        for (id, name) in listed.sorted(by: { $0.value.localizedCaseInsensitiveCompare($1.value) == .orderedAscending }) {
            let item = add(name, #selector(toggleApp), checked: selected[id] != nil, to: menu)
            item.representedObject = [id, name]
            item.indentationLevel = 1
            item.isEnabled = limited
        }

        let candidates = NSMenu()
        for app in AppWatcher.candidates() {
            let item = add(app.localizedName!, #selector(toggleApp), to: candidates)
            item.representedObject = [app.bundleIdentifier!, app.localizedName!]
            item.image = app.icon?.copy() as? NSImage
            item.image?.size = NSSize(width: 16, height: 16)
        }
        let addItem = menu.addItem(withTitle: tr("Add a Running App"), action: nil, keyEquivalent: "")
        addItem.indentationLevel = 1
        addItem.submenu = candidates
        return menu
    }

    private func addInfo(_ text: String, to menu: NSMenu) {
        menu.addItem(withTitle: text, action: nil, keyEquivalent: "").isEnabled = false
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, checked: Bool = false, to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = checked ? .on : .off
        return item
    }

    /// Never visible for a menu bar app, but without it ⌘V does nothing in the setup window.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: tr("Edit"))
        edit.addItem(withTitle: tr("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(NSMenuItem()) // slot of the application menu
        let item = main.addItem(withTitle: tr("Edit"), action: nil, keyEquivalent: "")
        item.submenu = edit
        return main
    }

    @objc private func openSetup() {
        if setupWindow == nil {
            let model = SetupModel { [weak self] in self?.source.connect(askUser: true) }
            let window = NSWindow(contentViewController: NSHostingController(rootView: SetupView(model: model, state: state)))
            window.title = "Voiceplates"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            setupWindow = window
        }
        NSApp.activate()
        setupWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func showEverywhere() { limitToSelectedApps(false) }

    @objc private func showInSelectedApps() { limitToSelectedApps(true) }

    private func limitToSelectedApps(_ limited: Bool) {
        Settings.onlyInSelectedApps = limited
        state.showsProblems = limited
        apps.refresh()
        updateVisibility()
    }

    @objc private func toggleApp(_ item: NSMenuItem) {
        guard let app = item.representedObject as? [String] else { return }
        Settings.selectedApps[app[0]] = Settings.selectedApps[app[0]] == nil ? app[1] : nil
        limitToSelectedApps(true)
    }

    @objc private func togglePlacing() {
        panel.setPlacing(!state.isPlacing)
        updateVisibility()
    }

    @objc private func toggleShowEveryone() {
        state.showEveryone.toggle()
        Settings.showEveryone = state.showEveryone
    }

    @objc private func toggleLoginItem() {
        if LoginItem.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        guard let message = LoginItem.setEnabled(LoginItem.status != .enabled) else { return }
        let alert = NSAlert()
        alert.messageText = tr("Start at Login could not be changed")
        alert.informativeText = message
        NSApp.activate()
        alert.runModal()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
