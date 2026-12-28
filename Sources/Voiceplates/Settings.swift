import Foundation

/// Stored settings. Debug builds can be pointed at a stand-in for Discord with launch arguments.
enum Settings {
    private static let defaults = UserDefaults.standard

    static var clientID: String? {
        get { defaults.string(forKey: "discordClientID").flatMap { isValidClientID($0) ? $0 : nil } }
        set { defaults.set(newValue, forKey: "discordClientID") }
    }

    static var showEveryone: Bool {
        get { defaults.bool(forKey: "showEveryone") }
        set { defaults.set(newValue, forKey: "showEveryone") }
    }

    static var ignoreShortNoises: Bool {
        get { defaults.object(forKey: "ignoreShortNoises") == nil || defaults.bool(forKey: "ignoreShortNoises") }
        set { defaults.set(newValue, forKey: "ignoreShortNoises") }
    }

    static var ownDisplay: OwnDisplay {
        get { defaults.string(forKey: "ownDisplay").flatMap(OwnDisplay.init) ?? .whileSpeaking }
        set { defaults.set(newValue.rawValue, forKey: "ownDisplay") }
    }

    /// Off: the overlay appears in every app while the user is in a voice channel.
    static var onlyInSelectedApps: Bool {
        get { defaults.bool(forKey: "onlyInSelectedApps") }
        set { defaults.set(newValue, forKey: "onlyInSelectedApps") }
    }

    static let worldOfWarcraft = (id: "com.blizzard.worldofwarcraft", name: "World of Warcraft")

    /// Names by bundle identifier.
    static var selectedApps: [String: String] {
        get { defaults.dictionary(forKey: "selectedApps") as? [String: String] ?? [worldOfWarcraft.id: worldOfWarcraft.name] }
        set { defaults.set(newValue, forKey: "selectedApps") }
    }

    static func isValidClientID(_ text: String) -> Bool {
        (17...20).contains(text.count) && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    #if DEBUG
    static var socketDirectory: String { defaults.string(forKey: "testSocketDirectory") ?? NSTemporaryDirectory() }
    static var tokenURL: URL { URL(string: defaults.string(forKey: "testTokenURL") ?? "https://discord.com/api/oauth2/token")! }
    static var testTokenFile: URL? { defaults.string(forKey: "testTokenFile").map { URL(fileURLWithPath: $0) } }
    static var testLogin: Bool { defaults.bool(forKey: "testLogin") }
    #else
    static var socketDirectory: String { NSTemporaryDirectory() }
    static let tokenURL = URL(string: "https://discord.com/api/oauth2/token")!
    static let testTokenFile: URL? = nil
    static let testLogin = false
    #endif
}
