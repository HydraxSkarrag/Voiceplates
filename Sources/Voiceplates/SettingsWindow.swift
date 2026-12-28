import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsModel: ObservableObject {
    @Published var onlyInSelectedApps = Settings.onlyInSelectedApps {
        didSet { Settings.onlyInSelectedApps = onlyInSelectedApps; appsChanged() }
    }
    @Published var selectedApps = Settings.selectedApps {
        didSet { Settings.selectedApps = selectedApps; appsChanged() }
    }
    @Published var ignoreShortNoises = Settings.ignoreShortNoises {
        didSet { Settings.ignoreShortNoises = ignoreShortNoises }
    }
    @Published private(set) var loginStatus = LoginItem.status
    let appsChanged: () -> Void
    let togglePlacing: () -> Void
    let openSetup: () -> Void

    init(appsChanged: @escaping () -> Void, togglePlacing: @escaping () -> Void, openSetup: @escaping () -> Void) {
        self.appsChanged = appsChanged
        self.togglePlacing = togglePlacing
        self.openSetup = openSetup
    }

    /// The user may have changed it in System Settings in the meantime.
    func refreshLoginStatus() { loginStatus = LoginItem.status }

    func setStartAtLogin(_ enabled: Bool) {
        let message = LoginItem.setEnabled(enabled)
        refreshLoginStatus()
        guard let message else { return }
        let alert = NSAlert()
        alert.messageText = tr("Start at Login could not be changed")
        alert.informativeText = message
        alert.runModal()
    }

    /// For apps that aren't running right now.
    func chooseApp() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.applicationBundle]
        dialog.directoryURL = URL(fileURLWithPath: "/Applications")
        guard dialog.runModal() == .OK, let url = dialog.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        selectedApps[id] = url.deletingPathExtension().lastPathComponent
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var state: VoiceState

    var body: some View {
        Form {
            Section(tr("What You See")) {
                Picker(tr("Others"), selection: stored(\.showEveryone) { Settings.showEveryone = $0 }) {
                    Text(tr("Only while they speak")).tag(false)
                    Text(tr("Everyone in the channel")).tag(true)
                }
                Toggle(isOn: $model.ignoreShortNoises) {
                    Text(tr("Ignore short noises"))
                    Text(tr("Coughs and clicks don’t show a name. Names appear a moment later."))
                }
                Picker(selection: stored(\.ownDisplay) { Settings.ownDisplay = $0 }) {
                    Text(tr("Never")).tag(OwnDisplay.never)
                    Text(tr("Only while I speak")).tag(OwnDisplay.whileSpeaking)
                    Text(tr("Always")).tag(OwnDisplay.always)
                } label: {
                    Text(tr("Myself"))
                    if state.ownDisplay == .always {
                        Text(tr("Green: others hear you. Grey: they don’t. Red: muted."))
                    }
                }
                LabeledContent(tr("Position")) {
                    Button(state.isPlacing ? tr("Keep This Position") : tr("Move Overlay")) { model.togglePlacing() }
                }
            }
            Section(tr("When It Shows")) {
                Picker(tr("When It Shows"), selection: $model.onlyInSelectedApps) {
                    Text(tr("Whenever I’m in a voice channel")).tag(false)
                    Text(tr("Only while one of these apps is running")).tag(true)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                if model.onlyInSelectedApps {
                    ForEach(AppChoice.sorted(model.selectedApps)) { app in
                        HStack {
                            app.label
                            Spacer()
                            Button { model.selectedApps[app.id] = nil } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .help(tr("Remove"))
                                .accessibilityLabel(tr("Remove"))
                        }
                    }
                    Menu(tr("Add App")) {
                        ForEach(AppWatcher.candidates(besides: model.selectedApps)) { app in
                            Button { model.selectedApps[app.id] = app.name } label: { app.label }
                        }
                        Divider()
                        Button(tr("Other App …")) { model.chooseApp() }
                    }
                    .fixedSize()
                }
            }
            Section(tr("General")) {
                Toggle(tr("Start at Login"), isOn: Binding(
                    get: { model.loginStatus == .enabled }, set: { model.setStartAtLogin($0) }))
                if model.loginStatus == .requiresApproval {
                    Button(tr("Allow Start at Login in System Settings …")) { SMAppService.openSystemSettingsLoginItems() }
                }
                LabeledContent {
                    Button(state.connection.setupTitle) { model.openSetup() }
                } label: {
                    Text("Discord")
                    Text(state.connection.text)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 480)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshLoginStatus()
        }
    }

    private func stored<Value>(_ path: ReferenceWritableKeyPath<VoiceState, Value>,
                               _ store: @escaping (Value) -> Void) -> Binding<Value> {
        Binding(get: { state[keyPath: path] }, set: { state[keyPath: path] = $0; store($0) })
    }
}

private extension AppChoice {
    @MainActor var label: some View {
        Label { Text(name) } icon: {
            if let icon { Image(nsImage: icon) } else { Image(systemName: "app.dashed") }
        }
    }
}
