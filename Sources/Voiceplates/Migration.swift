import Foundation
import Security

/// Takes over the settings and the login of test versions before 1.0, which were called VoiceOverlay.
enum Migration {
    private static let oldID = "local.voiceoverlay"

    static func run() {
        guard Settings.testTokenFile == nil, Settings.clientID == nil,
              let old = UserDefaults.standard.persistentDomain(forName: oldID) else { return }
        for key in ["discordClientID", "overlayTopLeft", "showEveryone"] where old[key] != nil {
            UserDefaults.standard.set(old[key], forKey: key)
        }
        Settings.onlyInSelectedApps = true // they only knew World of Warcraft
        if let token = TokenStore.load(service: oldID), TokenStore.save(token) {
            TokenStore.delete(service: oldID)
        }
    }
}
