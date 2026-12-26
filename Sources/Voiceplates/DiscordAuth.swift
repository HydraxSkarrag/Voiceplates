import CryptoKit
import Foundation
import Security

struct DiscordToken: Codable {
    var clientID: String
    var accessToken: String
    var refreshToken: String
    var expires: Date

    var expiresSoon: Bool { expires < Date().addingTimeInterval(24 * 60 * 60) }
}

enum DiscordAuthError: Error {
    /// Discord turned the login down; trying again won't help.
    case rejected(String)
    /// No network or Discord trouble; worth trying again.
    case unavailable
}

/// OAuth2 with PKCE, so the app needs no client secret.
enum DiscordAuth {
    static let redirectURI = "http://127.0.0.1"

    struct Challenge {
        let verifier: String
        let challenge: String

        init() {
            var bytes = [UInt8](repeating: 0, count: 48)
            precondition(SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess)
            verifier = Self.base64URL(Data(bytes))
            challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        }

        private static func base64URL(_ data: Data) -> String {
            data.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
    }

    static func exchange(code: String, verifier: String, clientID: String) async throws -> DiscordToken {
        try await request(["grant_type": "authorization_code", "code": code,
                           "code_verifier": verifier, "redirect_uri": redirectURI], clientID: clientID)
    }

    static func refresh(_ token: DiscordToken) async throws -> DiscordToken {
        try await request(["grant_type": "refresh_token", "refresh_token": token.refreshToken], clientID: token.clientID)
    }

    private static func request(_ fields: [String: String], clientID: String) async throws -> DiscordToken {
        var request = URLRequest(url: Settings.tokenURL, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        request.httpBody = fields.merging(["client_id": clientID]) { $1 }
            .map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: allowed)!)" }
            .joined(separator: "&").data(using: .utf8)

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { throw DiscordAuthError.unavailable }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if status == 400 || status == 401 {
            let reason = (json?["error_description"] ?? json?["error"]) as? String
            throw DiscordAuthError.rejected(reason ?? "HTTP \(status)")
        }
        guard status == 200, let json,
              let access = json["access_token"] as? String,
              let refresh = json["refresh_token"] as? String,
              let lifetime = json["expires_in"] as? Double else { throw DiscordAuthError.unavailable }
        return DiscordToken(clientID: clientID, accessToken: access, refreshToken: refresh,
                            expires: Date().addingTimeInterval(lifetime))
    }
}

/// Keeps the login in the macOS keychain.
enum TokenStore {
    static let service = "org.hydrax.voiceplates"

    private static func query(_ service: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "discord"]
    }

    static func load(service: String = service) -> DiscordToken? {
        var data: Data?
        if let file = Settings.testTokenFile {
            data = try? Data(contentsOf: file)
        } else {
            var result: CFTypeRef?
            let load = query(service).merging([kSecReturnData as String: true]) { $1 }
            if SecItemCopyMatching(load as CFDictionary, &result) == errSecSuccess { data = result as? Data }
        }
        return data.flatMap { try? JSONDecoder().decode(DiscordToken.self, from: $0) }
    }

    @discardableResult
    static func save(_ token: DiscordToken) -> Bool {
        guard let data = try? JSONEncoder().encode(token) else { return false }
        if let file = Settings.testTokenFile {
            return (try? data.write(to: file)) != nil
        }
        var status = SecItemUpdate(query(service) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(service).merging([kSecValueData as String: data]) { $1 } as CFDictionary, nil)
        }
        if status != errSecSuccess { NSLog("Keychain: could not save login (%d)", status) }
        return status == errSecSuccess
    }

    static func delete(service: String) { SecItemDelete(query(service) as CFDictionary) }
}
