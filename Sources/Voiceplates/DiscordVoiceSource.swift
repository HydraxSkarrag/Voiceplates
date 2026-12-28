import Foundation

/// Follows the voice channel the user is in and keeps `VoiceState` up to date.
@MainActor
final class DiscordVoiceSource {
    private static let channelEvents = ["VOICE_STATE_CREATE", "VOICE_STATE_UPDATE", "VOICE_STATE_DELETE",
                                        "SPEAKING_START", "SPEAKING_STOP"]
    /// How long someone has to speak before it shows, and how long a pause may be before they disappear.
    private static let shortNoise = 0.4
    private typealias Reply = (_ data: Any?, _ error: String?) -> Void

    private let state: VoiceState
    private var socket: DiscordSocket?
    private var replies: [String: Reply] = [:]
    private var channelID: String?
    private var retry: Timer?
    /// Changes that take effect unless they turn out to be a short noise or a short pause, by user ID.
    private var pendingSpeaking: [String: (speaking: Bool, timer: Timer)] = [:]
    /// Only a click on "connect" may open Discord's permission dialog, never a reconnect in mid-game.
    private var mayAskUser = false

    init(state: VoiceState) {
        self.state = state
    }

    /// Connects, and keeps reconnecting whenever Discord is closed and reopened.
    func connect(askUser: Bool = false) {
        mayAskUser = askUser
        dropConnection()
        guard let clientID = Settings.clientID else {
            state.connection = .needsSetup
            return
        }
        guard let socket = DiscordSocket(directory: Settings.socketDirectory) else {
            state.connection = .waitingForDiscord
            retryLater()
            return
        }
        self.socket = socket
        state.connection = .connecting
        socket.onFrame = { [weak self] frame in MainActor.assumeIsolated { self?.handle(frame) } }
        socket.onClose = { [weak self] code, message in
            MainActor.assumeIsolated { self?.connectionClosed(code: code, message: message) }
        }
        socket.start(clientID: clientID)
    }

    private func dropConnection() {
        retry?.invalidate()
        retry = nil
        socket?.disconnect()
        socket = nil
        replies = [:]
        channelID = nil
        forgetPendingSpeaking()
        state.members = []
    }

    private func connectionClosed(code: Int?, message: String?) {
        dropConnection()
        if code == 4000 { // invalid client id
            state.connection = .failed(tr("Discord doesn’t know this Client ID."))
            return
        }
        if case .failed = state.connection { return }
        if state.connection == .needsLogin { return retryLater() }
        state.connection = .waitingForDiscord
        retryLater()
    }

    private func retryLater() {
        let askUser = mayAskUser
        retry = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.connect(askUser: askUser) }
        }
    }

    // MARK: Login

    private func logIn() {
        guard let clientID = Settings.clientID, let socket else { return }
        if let token = TokenStore.load(), token.clientID == clientID {
            token.expiresSoon ? refresh(token, on: socket) : authenticate(token, on: socket, mayRefresh: true)
        } else {
            authorize(clientID: clientID, on: socket)
        }
    }

    private func authorize(clientID: String, on socket: DiscordSocket) {
        guard mayAskUser else {
            state.connection = .needsLogin
            return
        }
        mayAskUser = false
        state.connection = .waitingForApproval
        let pkce = DiscordAuth.Challenge()
        send("AUTHORIZE", args: [
            "client_id": clientID, "scopes": ["rpc", "rpc.voice.read"],
            "code_challenge": pkce.challenge, "code_challenge_method": "S256",
        ]) { [weak self] data, error in
            guard let self else { return }
            guard let code = (data as? [String: Any])?["code"] as? String else {
                state.connection = .failed(error ?? tr("Discord declined the login."))
                return
            }
            obtainToken(on: socket) {
                try await DiscordAuth.exchange(code: code, verifier: pkce.verifier, clientID: clientID)
            } onRejected: { self.state.connection = .failed($0) }
        }
    }

    private func refresh(_ token: DiscordToken, on socket: DiscordSocket) {
        obtainToken(on: socket) {
            try await DiscordAuth.refresh(token)
        } onRejected: { _ in self.authorize(clientID: token.clientID, on: socket) }
    }

    private func obtainToken(on socket: DiscordSocket, _ request: @escaping () async throws -> DiscordToken,
                             onRejected: @escaping (String) -> Void) {
        Task {
            do {
                let token = try await request()
                TokenStore.save(token) // even if the connection is gone: the previous refresh token is used up
                if socket === self.socket { authenticate(token, on: socket, mayRefresh: false) }
            } catch {
                guard socket === self.socket else { return }
                if case DiscordAuthError.rejected(let reason) = error {
                    onRejected(reason)
                } else {
                    connectionClosed(code: nil, message: nil) // no network yet: try again shortly
                }
            }
        }
    }

    private func authenticate(_ token: DiscordToken, on socket: DiscordSocket, mayRefresh: Bool) {
        send("AUTHENTICATE", args: ["access_token": token.accessToken]) { [weak self] data, error in
            guard let self else { return }
            if let error {
                mayRefresh ? refresh(token, on: socket) : (state.connection = .failed(error))
                return
            }
            state.ownID = ((data as? [String: Any])?["user"] as? [String: Any])?["id"] as? String
            state.connection = .connected
            mayAskUser = false
            send("SUBSCRIBE", event: "VOICE_CHANNEL_SELECT")
            requestChannel()
        }
    }

    // MARK: Voice channel

    private func requestChannel() {
        let asked = channelID
        send("GET_SELECTED_VOICE_CHANNEL") { [weak self] data, error in
            // after a channel change in the meantime this answer is outdated, and a new request is on its way
            guard let self, error == nil, asked == channelID else { return }
            let channel = data as? [String: Any]
            let id = channel?["id"] as? String
            guard id == channelID else { return follow(id) }
            let speaking = Set(state.members.filter(\.isSpeaking).map(\.id))
            state.members = (channel?["voice_states"] as? [[String: Any]] ?? []).compactMap(Self.member).map {
                var member = $0
                member.isSpeaking = speaking.contains(member.id)
                return member
            }
        }
    }

    /// Subscribes before asking for the member list, so nobody who joins in between is missed.
    private func follow(_ id: String?) {
        guard id != channelID else { return }
        if let old = channelID {
            for event in Self.channelEvents { send("UNSUBSCRIBE", event: event, args: ["channel_id": old]) }
        }
        channelID = id
        forgetPendingSpeaking()
        state.members = []
        guard let id else { return }
        for event in Self.channelEvents { send("SUBSCRIBE", event: event, args: ["channel_id": id]) }
        requestChannel()
    }

    private func handleEvent(_ name: String, _ data: [String: Any]) {
        switch name {
        case "READY":
            logIn()
        case "VOICE_CHANNEL_SELECT":
            follow(data["channel_id"] as? String)
        case "SPEAKING_START", "SPEAKING_STOP":
            guard let id = data["user_id"] as? String else { return }
            speakingChanged(id, to: name == "SPEAKING_START")
        case "VOICE_STATE_CREATE", "VOICE_STATE_UPDATE":
            guard var member = Self.member(data) else { return }
            if member.isMuted { forgetPendingSpeaking(of: member.id) }
            if let index = state.members.firstIndex(where: { $0.id == member.id }) {
                member.isSpeaking = state.members[index].isSpeaking && !member.isMuted
                state.members[index] = member
            } else if name == "VOICE_STATE_CREATE" {
                state.members.append(member)
            }
        case "VOICE_STATE_DELETE":
            let id = (data["user"] as? [String: Any])?["id"] as? String
            if let id { forgetPendingSpeaking(of: id) }
            state.members.removeAll { $0.id == id }
        default:
            break
        }
    }

    private func speakingChanged(_ id: String, to speaking: Bool) {
        if let pending = pendingSpeaking[id], pending.speaking == speaking { return }
        forgetPendingSpeaking(of: id)
        guard let member = state.members.first(where: { $0.id == id }), member.isSpeaking != speaking else { return }
        // the user themself wants to see at once whether the push-to-talk key works
        guard Settings.ignoreShortNoises, id != state.ownID else { return setSpeaking(id, speaking) }
        let timer = Timer.scheduledTimer(withTimeInterval: Self.shortNoise, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.pendingSpeaking[id] = nil
                self?.setSpeaking(id, speaking)
            }
        }
        pendingSpeaking[id] = (speaking, timer)
    }

    private func setSpeaking(_ id: String, _ speaking: Bool) {
        guard let index = state.members.firstIndex(where: { $0.id == id }) else { return }
        state.members[index].isSpeaking = speaking
    }

    private func forgetPendingSpeaking(of id: String) {
        pendingSpeaking.removeValue(forKey: id)?.timer.invalidate()
    }

    private func forgetPendingSpeaking() {
        pendingSpeaking.values.forEach { $0.timer.invalidate() }
        pendingSpeaking = [:]
    }

    private static func member(_ data: [String: Any]) -> Speaker? {
        guard let user = data["user"] as? [String: Any], let id = user["id"] as? String else { return nil }
        let names = [data["nick"], user["global_name"], user["username"]].compactMap { $0 as? String }
        let voice = data["voice_state"] as? [String: Any] ?? [:]
        let muted = ["mute", "self_mute", "self_deaf", "suppress"].contains { voice[$0] as? Bool == true }
        let avatar = (user["avatar"] as? String).flatMap {
            URL(string: "https://cdn.discordapp.com/avatars/\(id)/\($0).png?size=64")
        }
        return Speaker(id: id, name: names.first { !$0.isEmpty } ?? "?", avatar: avatar, isMuted: muted)
    }

    // MARK: Messages

    private func send(_ command: String, event: String? = nil, args: [String: Any] = [:], reply: Reply? = nil) {
        let nonce = UUID().uuidString
        var payload: [String: Any] = ["cmd": command, "args": args, "nonce": nonce]
        payload["evt"] = event
        replies[nonce] = reply ?? { _, error in
            if let error { NSLog("Discord: %@ %@: %@", command, event ?? "", error) }
        }
        socket?.send(payload)
    }

    private func handle(_ frame: [String: Any]) {
        let data = frame["data"]
        let event = frame["evt"] as? String
        if let nonce = frame["nonce"] as? String, let reply = replies.removeValue(forKey: nonce) {
            let error = event == "ERROR" ? (data as? [String: Any])?["message"] as? String ?? tr("Unknown error") : nil
            reply(error == nil ? data : nil, error)
        } else if frame["cmd"] as? String == "DISPATCH", let event {
            handleEvent(event, data as? [String: Any] ?? [:])
        }
    }
}
