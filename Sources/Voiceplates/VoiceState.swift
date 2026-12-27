import Foundation

struct Speaker: Identifiable, Equatable {
    let id: String
    var name: String
    var avatar: URL?
    var isMuted = false
    var isSpeaking = false
}

/// What the user's own microphone is doing.
enum Microphone { case hidden, idle, speaking, muted }

/// When the user sees their own microphone.
enum OwnDisplay: String { case never, whileSpeaking, always }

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

    /// Everyone in the voice channel, the user included.
    @Published var members: [Speaker] = []
    /// The user's own Discord ID, known once logged in.
    @Published var ownID: String?
    @Published var ownDisplay = OwnDisplay.whileSpeaking
    @Published var connection = ConnectionStatus.needsSetup
    @Published var showEveryone = false
    @Published var isPlacing = false
    /// Whether problems are written on the overlay. The menu bar icon shows them in any case.
    @Published var showsProblems = false

    /// The user has a row of their own instead of one among the others.
    var others: [Speaker] { members.filter { $0.id != ownID } }

    /// Nil takes up no space. `hidden` does, so the names below don't jump whenever the user talks.
    var ownMicrophone: Microphone? {
        guard ownDisplay != .never else { return nil }
        if isPlacing { return .speaking }
        guard let me = members.first(where: { $0.id == ownID }) else { return nil }
        if me.isSpeaking && !me.isMuted { return .speaking }
        guard ownDisplay == .always else { return .hidden }
        return me.isMuted ? .muted : .idle
    }

    /// The rows to draw for the others. If not everyone fits, people who are speaking come before those who aren't.
    var visibleMembers: [Speaker] {
        let others = others
        if isPlacing && others.isEmpty { return Self.samples }
        let speaking = others.filter(\.isSpeaking)
        let maxRows = isPlacing ? 7 : Self.maxRows // leaves room for the button while placing
        guard showEveryone || isPlacing else { return Array(speaking.prefix(maxRows)) }
        if others.count <= maxRows { return others }
        let shown = Set((speaking + others.filter { !$0.isSpeaking }).prefix(maxRows).map(\.id))
        return others.filter { shown.contains($0.id) }
    }
}
