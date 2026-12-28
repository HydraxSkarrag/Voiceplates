import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let state = VoiceState()
    private let apps = AppWatcher()
    private lazy var panel = OverlayPanel(state: state)
    private lazy var source = DiscordVoiceSource(state: state)
    private var statusItem: NSStatusItem!
    private var setupWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var observers: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        Migration.run()
        state.showEveryone = Settings.showEveryone
        state.ownDisplay = Settings.ownDisplay
        state.showsProblems = Settings.onlyInSelectedApps

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu

        NSApp.mainMenu = Self.shortcutMenu()
        panel.onKeepPosition = { [weak self] in self?.togglePlacing() }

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
        if Settings.testTokenFile != nil { panel.alphaValue = 0 } // tests must not cover what the user is doing
        state.$members.combineLatest(state.$connection).sink { members, connection in
            let list = members.map { $0.name + ($0.isSpeaking ? "*" : "") + ($0.isMuted ? "-" : "") }
            FileHandle.standardOutput.write(Data("STATE \(connection) [\(list.joined(separator: ","))]\n".utf8))
        }.store(in: &observers)
        state.objectWillChange.receive(on: DispatchQueue.main).sink { [state] in
            let microphone = state.ownMicrophone.map { "\($0)" } ?? "none"
            let rows = state.visibleMembers.map(\.name).joined(separator: ",")
            FileHandle.standardOutput.write(Data("DRAWN \(microphone) [\(rows)]\n".utf8))
        }.store(in: &observers)
        menuNeedsUpdate(menu)
        FileHandle.standardOutput.write(Data("MENU \(menu.items.map(\.title).filter { !$0.isEmpty }.joined(separator: " | "))\n".utf8))
        let offered = AppWatcher.candidates(besides: Settings.selectedApps).map(\.name)
        FileHandle.standardOutput.write(Data("OFFERED \(offered.joined(separator: " | "))\n".utf8))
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
        statusItem.button?.image = MenuBarIcon.image(problem: problem)
    }

    @objc private func screensChanged() {
        if !state.isPlacing { panel.restorePosition() }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        addInfo(state.connection.text, to: menu)
        if Settings.onlyInSelectedApps {
            addInfo(apps.runningNames.isEmpty ? tr("None of the selected apps is running")
                : tr("Running: %@", apps.runningNames.joined(separator: ", ")), to: menu)
        } else if state.connection == .connected && state.members.isEmpty {
            addInfo(tr("Not in a voice channel"), to: menu)
        }
        if state.connection.needsUser { add(state.connection.setupTitle, #selector(openSetup), to: menu) }
        menu.addItem(.separator())
        add(state.isPlacing ? tr("Keep This Position") : tr("Move Overlay"), #selector(togglePlacing), to: menu)
        add(tr("Settings …"), #selector(openSettings), key: ",", to: menu)
        menu.addItem(.separator())
        add(tr("About Voiceplates"), #selector(openAbout), to: menu)
        add(tr("Quit"), #selector(quit), to: menu)
    }

    private func addInfo(_ text: String, to menu: NSMenu) {
        menu.addItem(withTitle: text, action: nil, keyEquivalent: "").isEnabled = false
    }

    private func add(_ title: String, _ action: Selector, key: String = "", to menu: NSMenu) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }

    /// Never visible for a menu bar app, but without it ⌘V and ⌘W do nothing in the windows.
    private static func shortcutMenu() -> NSMenu {
        let edit = NSMenu(title: tr("Edit"))
        edit.addItem(withTitle: tr("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: tr("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu()
        main.addItem(NSMenuItem()) // slot of the application menu
        let item = main.addItem(withTitle: tr("Edit"), action: nil, keyEquivalent: "")
        item.submenu = edit
        return main
    }

    // MARK: Windows

    @objc private func openSetup() {
        if setupWindow == nil {
            let model = SetupModel { [weak self] in self?.source.connect(askUser: true) }
            setupWindow = Self.window(title: "Voiceplates", SetupView(model: model, state: state))
        }
        show(setupWindow)
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let model = SettingsModel(
                appsChanged: { [weak self] in self?.selectedAppsChanged() },
                togglePlacing: { [weak self] in self?.togglePlacing() },
                openSetup: { [weak self] in self?.openSetup() })
            settingsWindow = Self.window(title: tr("Voiceplates Settings"), SettingsView(model: model, state: state))
        }
        show(settingsWindow)
    }

    @objc private func openAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: Self.credits()])
    }

    /// Shown along with the name, version and copyright, which come from Info.plist.
    static func credits() -> NSAttributedString {
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        centered.paragraphSpacing = 6
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: centered,
        ]
        let text = NSMutableAttributedString(string: tr("Free and open source (MIT License)") + "\n", attributes: style)
        let link = style.merging([.link: URL(string: "https://github.com/HydraxSkarrag/Voiceplates")!]) { $1 }
        text.append(NSAttributedString(string: tr("Voiceplates on GitHub"), attributes: link))
        text.append(NSAttributedString(string: "\n" + tr("Not affiliated with Discord or Blizzard."), attributes: style))
        return text
    }

    private static func window(title: String, _ view: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    private func show(_ window: NSWindow?) {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    private func selectedAppsChanged() {
        state.showsProblems = Settings.onlyInSelectedApps
        apps.refresh()
        updateVisibility()
    }

    @objc private func togglePlacing() {
        panel.setPlacing(!state.isPlacing)
        updateVisibility()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
