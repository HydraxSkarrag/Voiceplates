import AppKit
import SwiftUI

@MainActor
final class SetupModel: ObservableObject {
    @Published var clientID = Settings.clientID ?? ""
    let connect: () -> Void

    init(connect: @escaping () -> Void) {
        self.connect = connect
    }

    var trimmedID: String { clientID.trimmingCharacters(in: .whitespacesAndNewlines) }

    func save() {
        Settings.clientID = trimmedID
        connect()
    }
}

struct SetupView: View {
    @ObservedObject var model: SetupModel
    @ObservedObject var state: VoiceState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(state.connection == .connected ? tr("Discord Connection") : tr("Connect to Discord Once")).font(.title2.bold())
            step(1, tr("Open the Discord Developer Portal and create an app with “New Application”, for example “Voiceplates”."))
            Button(tr("Open Developer Portal")) {
                NSWorkspace.shared.open(URL(string: "https://discord.com/developers/applications")!)
            }
            .padding(.leading, 28)
            step(2, tr("Open “OAuth2” on the left. Turn on “Public Client”, add the following address under “Redirects” and save:"))
            HStack {
                Text(DiscordAuth.redirectURI).font(.body.monospaced()).textSelection(.enabled)
                Button(tr("Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(DiscordAuth.redirectURI, forType: .string)
                }
            }
            .padding(.leading, 28)
            step(3, tr("Copy the “Client ID” from the same page and paste it here. The client secret is not needed."))
            TextField("Client ID", text: $model.clientID)
                .textFieldStyle(.roundedBorder)
                .padding(.leading, 28)
            step(4, tr("Click “Connect”, then “Authorize” in Discord."))
            HStack {
                Text(state.connection.text)
                    .foregroundStyle(state.connection == .connected ? .green : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(state.connection == .connected ? tr("Reconnect") : tr("Connect")) { model.save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!Settings.isValidClientID(model.trimmedID))
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number).").bold().frame(width: 20, alignment: .trailing)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
