import Foundation

/// Connection to the Discord app on this Mac, over its local socket.
/// Each frame is a 4-byte opcode, a 4-byte length (both little endian) and a JSON body.
final class DiscordSocket: @unchecked Sendable {
    enum Opcode: UInt32 { case handshake = 0, frame, close, ping, pong }

    /// All callbacks arrive on the main queue, in order.
    var onFrame: (([String: Any]) -> Void)?
    var onClose: ((_ code: Int?, _ message: String?) -> Void)?

    private let descriptor: Int32
    private let writeLock = NSLock()

    /// Tries the ten socket names Discord may use. Returns nil if Discord isn't running.
    init?(directory: String) {
        for index in 0..<10 {
            if let fd = Self.connect(to: (directory as NSString).appendingPathComponent("discord-ipc-\(index)")) {
                descriptor = fd
                return
            }
        }
        return nil
    }

    deinit { Darwin.close(descriptor) }

    func start(clientID: String) {
        send(.handshake, ["v": 1, "client_id": clientID])
        Thread.detachNewThread { [self] in readLoop() }
    }

    func send(_ payload: [String: Any]) { send(.frame, payload) }

    /// Ends the read loop; the descriptor itself is closed once nobody uses it any more.
    func disconnect() {
        onFrame = nil
        onClose = nil
        shutdown(descriptor, SHUT_RDWR)
    }

    private func send(_ opcode: Opcode, _ payload: [String: Any]) {
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
        send(opcode, body: body)
    }

    private func send(_ opcode: Opcode, body: Data) {
        var data = Data()
        for value in [opcode.rawValue, UInt32(body.count)] {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(body)
        writeLock.lock()
        defer { writeLock.unlock() }
        data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = write(descriptor, buffer.baseAddress! + offset, buffer.count - offset)
                if written <= 0 {
                    shutdown(descriptor, SHUT_RDWR) // the read loop reports the loss
                    return
                }
                offset += written
            }
        }
    }

    private func readLoop() {
        var closeCode: Int?
        var closeMessage: String?
        while let header = read(count: 8) {
            let opcode = header.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) }
            let length = header.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) }
            guard length < 16_000_000, let body = read(count: Int(length)) else { break }
            let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
            switch Opcode(rawValue: opcode) {
            case .frame:
                if let json { DispatchQueue.main.async { self.onFrame?(json) } }
            case .ping:
                send(.pong, body: body)
            case .close:
                closeCode = json?["code"] as? Int
                closeMessage = json?["message"] as? String
                shutdown(descriptor, SHUT_RDWR)
            default:
                break
            }
        }
        DispatchQueue.main.async { [closeCode, closeMessage] in self.onClose?(closeCode, closeMessage) }
    }

    private func read(count: Int) -> Data? {
        var data = Data(count: count)
        var offset = 0
        while offset < count {
            let received = data.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress! + offset, count - offset) }
            if received < 0 && errno == EINTR { continue }
            if received <= 0 { return nil }
            offset += received
        }
        return data
    }

    private static func connect(to path: String) -> Int32? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            Darwin.close(fd)
            return nil
        }
        return fd
    }
}
