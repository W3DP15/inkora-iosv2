import Foundation
import CryptoKit

/// Reaches Inkora from another network through a free public MQTT relay (over a secure
/// WebSocket). Every message is sealed with AES-256-GCM using the key Inkora gave this phone
/// on the home network, so the relay only ever sees noise. Open only while the app is in use.
final class RemoteLink: NSObject, URLSessionWebSocketDelegate {
    struct Answer {
        let status: Int
        let body: Data
    }

    private let relay: String
    private let deviceId: String
    private let key: SymmetricKey
    private let clientId: String
    private var session: URLSession!
    private var socket: URLSessionWebSocketTask?
    private var buffer = Data()
    private var connected = false
    private var waitingForConnect: [CheckedContinuation<Void, Error>] = []
    private var pending: [String: CheckedContinuation<Answer, Error>] = [:]
    private var pingTimer: Timer?
    private let lock = NSLock()

    init?(relay: String, deviceId: String, keyHex: String) {
        guard let raw = Data(hexString: keyHex), raw.count == 32 else { return nil }
        self.relay = relay
        self.deviceId = deviceId
        self.key = SymmetricKey(data: raw)
        self.clientId = "ia" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(20)).lowercased()
        super.init()
        session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
    }

    deinit { close() }

    func close() {
        lock.lock()
        let waiters = pending
        pending.removeAll()
        let connects = waitingForConnect
        waitingForConnect.removeAll()
        connected = false
        lock.unlock()
        DispatchQueue.main.async { [pingTimer] in pingTimer?.invalidate() }
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        waiters.values.forEach { $0.resume(throwing: URLError(.networkConnectionLost)) }
        connects.forEach { $0.resume(throwing: URLError(.networkConnectionLost)) }
    }

    // MARK: request

    func request(method: String, path: String, body: Data?, cookie: String, timeout: TimeInterval) async throws -> Answer {
        try await connect()
        let id = UUID().uuidString.prefix(8).lowercased()
        var q: [String: Any] = ["r": clientId, "i": String(id), "m": method, "p": path, "c": cookie]
        if let body, !body.isEmpty { q["b"] = body.base64EncodedString() }
        let plain = try JSONSerialization.data(withJSONObject: q)
        guard let sealed = try AES.GCM.seal(plain, using: key).combined else { throw URLError(.cannotParseResponse) }

        return try await withThrowingTaskGroup(of: Answer.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Answer, Error>) in
                    self.lock.lock()
                    self.pending[String(id)] = c
                    self.lock.unlock()
                    self.send(MQTT.publish(topic: "ink/\(self.deviceId)/q", payload: sealed))
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            do {
                let first = try await group.next()!
                return first
            } catch {
                self.lock.lock()
                let c = self.pending.removeValue(forKey: String(id))
                self.lock.unlock()
                c?.resume(throwing: error)
                throw error
            }
        }
    }

    // MARK: connection

    private func connect() async throws {
        lock.lock()
        if connected { lock.unlock(); return }
        let starting = socket == nil
        lock.unlock()
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            lock.lock()
            if connected {
                lock.unlock()
                c.resume()
                return
            }
            waitingForConnect.append(c)
            lock.unlock()
            if starting { open() }
        }
    }

    private func open() {
        guard let url = URL(string: "wss://\(relay):8084/mqtt") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        let task = session.webSocketTask(with: req, protocols: ["mqtt"])
        socket = task
        task.resume()
        receive()
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let late = !self.connected && !self.waitingForConnect.isEmpty
            self.lock.unlock()
            if late { self.close() }
        }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        send(MQTT.connect(clientId: clientId, keepAlive: 60))
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        close()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error != nil { close() }
    }

    private func send(_ data: Data) {
        socket?.send(.data(data)) { [weak self] error in
            if error != nil { self?.close() }
        }
    }

    private func receive() {
        socket?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure:
                self.close()
            case .success(let message):
                switch message {
                case .data(let d): self.buffer.append(d)
                case .string(let s): self.buffer.append(Data(s.utf8))
                @unknown default: break
                }
                self.drain()
                self.receive()
            }
        }
    }

    private func drain() {
        while let packet = MQTT.nextPacket(&buffer) {
            switch packet.type {
            case 0x20:  // CONNACK
                send(MQTT.subscribe(topic: "ink/\(deviceId)/a/\(clientId)", packetId: 1))
            case 0x90:  // SUBACK: ready
                lock.lock()
                connected = true
                let waiters = waitingForConnect
                waitingForConnect.removeAll()
                lock.unlock()
                waiters.forEach { $0.resume() }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.pingTimer?.invalidate()
                    self.pingTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in
                        self?.send(Data([0xC0, 0x00]))
                    }
                }
            case 0x30:  // PUBLISH
                if let payload = MQTT.publishPayload(packet) { handle(payload) }
            default:
                break
            }
        }
    }

    private func handle(_ sealed: Data) {
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key),
              let obj = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              let id = obj["i"] as? String else { return }
        let status = (obj["s"] as? NSNumber)?.intValue ?? 0
        let body = Data(base64Encoded: obj["b"] as? String ?? "") ?? Data()
        lock.lock()
        let c = pending.removeValue(forKey: id)
        lock.unlock()
        c?.resume(returning: Answer(status: status, body: body))
    }
}

/// The few MQTT 3.1.1 packets the link needs.
enum MQTT {
    struct Packet {
        let type: UInt8
        let flags: UInt8
        let body: Data
    }

    static func remainingLength(_ n: Int) -> Data {
        var n = n
        var out = Data()
        repeat {
            var byte = UInt8(n % 128)
            n /= 128
            if n > 0 { byte |= 0x80 }
            out.append(byte)
        } while n > 0
        return out
    }

    static func string(_ s: String) -> Data {
        let u = Data(s.utf8)
        return Data([UInt8(u.count >> 8), UInt8(u.count & 0xFF)]) + u
    }

    static func connect(clientId: String, keepAlive: UInt16) -> Data {
        var v = string("MQTT")
        v.append(4)       // protocol level 3.1.1
        v.append(0x02)    // clean session
        v.append(UInt8(keepAlive >> 8))
        v.append(UInt8(keepAlive & 0xFF))
        v.append(string(clientId))
        return Data([0x10]) + remainingLength(v.count) + v
    }

    static func subscribe(topic: String, packetId: UInt16) -> Data {
        var v = Data([UInt8(packetId >> 8), UInt8(packetId & 0xFF)])
        v.append(string(topic))
        v.append(0)  // QoS 0
        return Data([0x82]) + remainingLength(v.count) + v
    }

    static func publish(topic: String, payload: Data) -> Data {
        let v = string(topic) + payload
        return Data([0x30]) + remainingLength(v.count) + v
    }

    /// Takes one whole packet off the front of `buffer`, if there is one.
    static func nextPacket(_ buffer: inout Data) -> Packet? {
        let bytes = [UInt8](buffer.prefix(5))
        guard bytes.count >= 2 else { return nil }
        var length = 0
        var multiplier = 1
        var index = 1
        while true {
            guard index < bytes.count else { return nil }
            let b = bytes[index]
            length += Int(b & 0x7F) * multiplier
            multiplier *= 128
            index += 1
            if b & 0x80 == 0 { break }
            if index > 4 { buffer.removeAll(); return nil }
        }
        guard buffer.count >= index + length else { return nil }
        let start = buffer.startIndex
        let body = buffer.subdata(in: (start + index)..<(start + index + length))
        let first = bytes[0]
        buffer.removeSubrange(start..<(start + index + length))
        buffer = Data(buffer)  // keep indices starting at 0
        return Packet(type: first & 0xF0, flags: first & 0x0F, body: body)
    }

    static func publishPayload(_ p: Packet) -> Data? {
        let b = [UInt8](p.body.prefix(2))
        guard b.count == 2 else { return nil }
        let topicLength = Int(b[0]) << 8 | Int(b[1])
        var offset = 2 + topicLength
        if (p.flags >> 1) & 0x03 > 0 { offset += 2 }  // packet id for QoS 1/2
        guard p.body.count >= offset else { return nil }
        return p.body.subdata(in: (p.body.startIndex + offset)..<p.body.endIndex)
    }
}

extension Data {
    init?(hexString: String) {
        var data = Data()
        var chars = Array(hexString)
        guard chars.count % 2 == 0 else { return nil }
        while !chars.isEmpty {
            let pair = String(chars.prefix(2))
            chars.removeFirst(2)
            guard let b = UInt8(pair, radix: 16) else { return nil }
            data.append(b)
        }
        self = data
    }
}
