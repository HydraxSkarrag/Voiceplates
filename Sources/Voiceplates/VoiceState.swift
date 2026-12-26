import Foundation

struct Speaker: Identifiable, Equatable {
    let id: String
    var name: String
    var avatar: URL?
    var isMuted = false
    var isSpeaking = false
}

enum ConnectionStatus: Equatable {
    case needsSetup, waitingForDiscord, connecting, waitingForApproval, needsLogin, connected
    case failed(String)

    var text: String {
        switch self {
        case .needsSetup: tr("Not set up yet")
        case .waitingForDiscord: tr("Waiting for Discord …")
        case .connecting: tr("Connecting to Discord …")
        case .waitingForApproval: tr("Please click “Authorize” in Discord")
        case .needsLogin: tr("Discord needs you to log in again")
        case .connected: tr("Connected to Discord")
        case .failed(let reason): tr("Error: %@", reason)
        }
    }

    /// Title of the menu item that opens the connection window.
    var setupTitle: String {
        switch self {
        case .needsSetup: tr("Connect to Discord …")
        case .needsLogin, .failed: tr("Reconnect to Discord …")
        default: tr("Change Discord Connection …")
        }
    }

    /// Problems that don't go away without the user.
    var needsUser: Bool {
        switch self {
        case .needsSetup, .needsLogin, .failed: true
        default: false
        }
    }
}

/// What the overlay draws.
@MainActor
final class VoiceState: ObservableObject {
    static let maxRows = 9
    private static let samples = [
        Speaker(id: "a", name: tr("Example 1"), isSpeaking: true), Speaker(id: "b", name: tr("Example 2")),
        Speaker(id: "c", name: tr("Example 3"), isSpeaking: true),
    ]

    @Published var members: [Speaker] = []
    @Published var connection = ConnectionStatus.needsSetup
    @Published var showEveryone = false
    @Published var isPlacing = false
    /// Whether problems are written on the overlay. The menu bar icon shows them in any case.
    @Published var showsProblems = false

    /// The rows to draw. If not everyone fits, people who are speaking come before those who aren't.
    var visibleMembers: [Speaker] {
        if isPlacing && members.isEmpty { return Self.samples }
        let speaking = members.filter(\.isSpeaking)
        guard showEveryone || isPlacing else { return Array(speaking.prefix(Self.maxRows)) }
        if members.count <= Self.maxRows { return members }
        let shown = Set((speaking + members.filter { !$0.isSpeaking }).prefix(Self.maxRows).map(\.id))
        return members.filter { shown.contains($0.id) }
    }
}
