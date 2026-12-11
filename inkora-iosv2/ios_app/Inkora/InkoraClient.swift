import Foundation
import SwiftUI

enum LinkMode: Equatable {
    case unknown, local, remote, offline

    var label: String {
        switch self {
        case .unknown: return "łączę…"
        case .local: return "w domu"
        case .remote: return "z daleka"
        case .offline: return "brak połączenia"
        }
    }
}

struct InkoraError: Error {
    let status: Int
}

/// Talks to Inkora: straight over the home Wi-Fi when it can, otherwise through the
/// encrypted relay. Nothing is kept open while the app is in the background.
@MainActor
final class InkoraClient: ObservableObject {
    @Published var mode: LinkMode = .unknown
    @Published var needsPairing = false

    private weak var settings: AppSettings?
    private var remote: RemoteLink?
    private var active = true
    private var localFailedAt: Date?
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.waitsForConnectivity = false
        c.timeoutIntervalForResource = 180
        return URLSession(configuration: c)
    }()

    func attach(_ s: AppSettings) { settings = s }

    func setActive(_ on: Bool) {
        active = on
        if !on {
            remote?.close()
            remote = nil
            mode = .unknown
            localFailedAt = nil
        }
    }

    private var userAgent: String {
        "Mozilla/5.0 (iPhone; CPU iPhone OS like Mac OS X) InkoraApp/1.0"
    }

    // MARK: requests

    func get(_ path: String, timeout: TimeInterval = 15) async throws -> Data {
        try await send("GET", path, body: nil, timeout: timeout)
    }

    func post(_ path: String, body: Data? = nil, timeout: TimeInterval = 20) async throws -> Data {
        try await send("POST", path, body: body ?? Data(), timeout: timeout)
    }

    func json<T: Decodable>(_ type: T.Type, _ path: String, post: Bool = false, body: Data? = nil, timeout: TimeInterval = 15) async throws -> T {
        let data = post ? try await self.post(path, body: body, timeout: timeout) : try await get(path, timeout: timeout)
        return try JSONDecoder().decode(T.self, from: data)
    }

    func send(_ method: String, _ path: String, body: Data?, timeout: TimeInterval) async throws -> Data {
        guard let s = settings, active else { throw URLError(.cancelled) }
        // 1) the home network, unless it just failed
        let tryLocal = !s.host.isEmpty && (localFailedAt == nil || Date().timeIntervalSince(localFailedAt!) > 20 || !s.hasRemote || !s.remoteAllowed)
        if tryLocal {
            do {
                let (status, data) = try await local(method, path, body: body, host: s.host, timeout: s.hasRemote && s.remoteAllowed ? min(timeout, 3) : timeout)
                localFailedAt = nil
                mode = .local
                return try check(status, data)
            } catch let e as InkoraError {
                throw e
            } catch {
                localFailedAt = Date()
            }
        }
        // 2) the relay
        if s.hasRemote && s.remoteAllowed {
            do {
                if remote == nil { remote = RemoteLink(relay: s.remoteRelay, deviceId: s.remoteId, keyHex: s.remoteKey) }
                guard let link = remote else { throw URLError(.badURL) }
                let a = try await link.request(method: method, path: path, body: body, cookie: s.cookie, timeout: max(timeout, 25))
                if a.status == 0 { throw URLError(.cannotConnectToHost) }
                mode = .remote
                return try check(a.status, a.body)
            } catch let e as InkoraError {
                throw e
            } catch {
                remote?.close()
                remote = nil
            }
        }
        mode = .offline
        throw URLError(.notConnectedToInternet)
    }

    private func check(_ status: Int, _ data: Data) throws -> Data {
        if status == 403 {
            needsPairing = true
            throw InkoraError(status: 403)
        }
        if status >= 400 { throw InkoraError(status: status) }
        return data
    }

    private func local(_ method: String, _ path: String, body: Data?, host: String, timeout: TimeInterval) async throws -> (Int, Data) {
        guard let url = URL(string: "http://\(host)\(path)") else { throw URLError(.badURL) }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        r.httpMethod = method
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let c = settings?.cookie, !c.isEmpty { r.setValue("ink=\(c)", forHTTPHeaderField: "Cookie") }
        if method == "POST" {
            r.httpBody = body ?? Data()
            r.setValue(path.hasPrefix("/send") ? "application/x-www-form-urlencoded" : "text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await session.data(for: r)
        let http = resp as? HTTPURLResponse
        if let set = http?.value(forHTTPHeaderField: "Set-Cookie"), let range = set.range(of: "ink=") {
            let rest = set[range.upperBound...]
            let token = rest.prefix { $0 != ";" }
            if token.count == 32 { settings?.cookie = String(token) }
        }
        return (http?.statusCode ?? 0, data)
    }

    /// Straight to one address, for pairing (no relay, no stored cookie needed).
    func probe(_ host: String, _ method: String, _ path: String) async -> (Int, Data)? {
        try? await local(method, path, body: nil, host: host, timeout: 4)
    }

    /// After pairing: the relay name and key, so the app also works away from home.
    func fetchRemoteAccess() async {
        guard let s = settings else { return }
        guard let r = try? await local("GET", "/api/remote", body: nil, host: s.host, timeout: 5), r.0 == 200,
              let o = try? JSONSerialization.jsonObject(with: r.1) as? [String: Any],
              let id = o["id"] as? String, let key = o["key"] as? String else { return }
        s.remoteId = id
        s.remoteKey = key
        if let relay = o["relay"] as? String, !relay.isEmpty { s.remoteRelay = relay }
    }

    // MARK: finding Inkora

    nonisolated static func localPrefixes() -> [String] {
        var out: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return out }
        defer { freeifaddrs(ifaddr) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let flags = Int32(cur.pointee.ifa_flags)
            if let addr = cur.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
               (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    let name = String(cString: cur.pointee.ifa_name)
                    if (name.hasPrefix("en") || name.hasPrefix("bridge")), let dot = ip.lastIndex(of: ".") {
                        let prefix = String(ip[...dot])
                        if !out.contains(prefix) && !prefix.hasPrefix("169.254.") { out.append(prefix) }
                    }
                }
            }
            p = cur.pointee.ifa_next
        }
        // iPhone's own Personal Hotspot gives its guests addresses like this.
        if !out.contains("172.20.10.") { out.append("172.20.10.") }
        return out
    }

    /// Looks for Inkora on the networks the phone is on.
    func scan() async -> [String] {
        if let s = settings, !s.host.isEmpty {
            let last = s.host
            if await looksLikeInkora(last) { return [last] }
        }
        let prefixes = Self.localPrefixes()
        var found: [String] = []
        await withTaskGroup(of: String?.self) { group in
            var queue: [String] = []
            for p in prefixes { for i in 1...254 { queue.append("\(p)\(i)") } }
            var running = 0
            for ip in queue {
                if running >= 48 {
                    if let r = await group.next(), let ip = r { found.append(ip) }
                    running -= 1
                }
                group.addTask { await self.looksLikeInkora(ip) ? ip : nil }
                running += 1
            }
            for await r in group { if let ip = r { found.append(ip) } }
        }
        return found
    }

    nonisolated func looksLikeInkora(_ ip: String) async -> Bool {
        guard let url = URL(string: "http://\(ip)/api/info") else { return false }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1.2)
        r.setValue("InkoraApp/1.0 scan", forHTTPHeaderField: "User-Agent")
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 1.2
        c.timeoutIntervalForResource = 2
        guard let result = try? await URLSession(configuration: c).data(for: r),
              let http = result.1 as? HTTPURLResponse else { return false }
        let text = String(data: result.0, encoding: .utf8) ?? ""
        return (http.statusCode == 403 && text.contains("Inkora")) || (http.statusCode == 200 && text.contains("\"ver\":\"Inkora\""))
    }
}
