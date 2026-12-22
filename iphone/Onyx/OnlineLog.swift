import Foundation
import Security
import UIKit

/// Keeps log records on this phone until they are safely online. Works without internet: records simply wait.
/// Only calls onyx_ingest and onyx_erase, see backend/.
@MainActor @Observable
final class OnlineLog {
    private(set) var isOn = UserDefaults.standard.bool(forKey: "onlineLog")
    private(set) var waiting = 0
    private(set) var lastSent = UserDefaults.standard.object(forKey: "onlineLogSent") as? Date
    private(set) var problem: String?

    private static let base = URL(string: "https://gphwuicxtkuwkplmccak.supabase.co/rest/v1/rpc/")!
    /// Meant to be public: on its own it can only add records under a device's own secret, never read any.
    private static let key = "sb_publishable_4_mxi5-NuLdiDe1YAqBdzg_eOudHQJ5"
    static let limit = 3000

    private var records: [LogRecord] = []
    private var sending = false
    private let file: URL
    private let session: URLSession

    init(file: URL = .applicationSupportDirectory.appending(path: "outbox.json"), session: URLSession = .shared) {
        self.file = file; self.session = session
        records = (try? Self.decoder.decode([LogRecord].self, from: Data(contentsOf: file))) ?? []
        waiting = records.count
    }

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    func add(_ new: [LogRecord]) {
        guard isOn, !new.isEmpty else { return }
        for r in new {
            // A session is noted when it starts and again when it ends.
            if let i = records.firstIndex(where: { $0.t == r.t && $0.id == r.id }) { records[i] = r } else { records.append(r) }
        }
        records = Array(records.suffix(Self.limit))
        store()
    }

    private func store() {
        waiting = records.count
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Self.encoder.encode(records).write(to: file, options: .atomic)
    }

    private struct Batch: Encodable { let p_device: String, p_secret: String, p_info: [String: String], p_records: [LogRecord] }
    private struct Erase: Encodable { let p_device: String, p_secret: String }

    func send(watch: WatchStatus?, paired: Bool) async {
        guard isOn, !sending, !records.isEmpty else { return }
        sending = true
        // The app may have been woken in the background for a few seconds only.
        let task = UIApplication.shared.beginBackgroundTask()
        defer { sending = false; UIApplication.shared.endBackgroundTask(task) }
        let me = Identity.current
        let info = ["model": Self.model, "os": UIDevice.current.systemVersion, "app": Self.version, "watch": watch?.model ?? "", "watch_app": watch?.app ?? "", "paired": paired ? "true" : "false"]
        while isOn, !records.isEmpty {
            let batch = Array(records.prefix(200))
            guard await call("onyx_ingest", Batch(p_device: me.id, p_secret: me.secret, p_info: info, p_records: batch)) else { return }
            // Only drop what was sent exactly as it still is: a session may have ended meanwhile.
            records.removeAll { batch.contains($0) }
            store()
            lastSent = .now
            UserDefaults.standard.set(lastSent, forKey: "onlineLogSent")
        }
    }

    func turnOn() { isOn = true; UserDefaults.standard.set(true, forKey: "onlineLog") }

    /// Stops the log and deletes what is online. When that can't be reached, the log is off anyway and old rows expire after 30 days.
    func turnOff() async {
        isOn = false; UserDefaults.standard.set(false, forKey: "onlineLog")
        records = []; store()
        guard lastSent != nil else { return }
        let me = Identity.current
        if await call("onyx_erase", Erase(p_device: me.id, p_secret: me.secret)) {
            lastSent = nil; UserDefaults.standard.removeObject(forKey: "onlineLogSent")
        } else { problem = "The log is off, but the rows already online could not be deleted now. They expire within 30 days." }
    }

    private func call(_ name: String, _ body: some Encodable) async -> Bool {
        var r = URLRequest(url: Self.base.appending(path: name), timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue(Self.key, forHTTPHeaderField: "apikey")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            r.httpBody = try Self.encoder.encode(body)
            let (_, response) = try await session.data(for: r)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else { problem = "The online log answered with error \(code). Records wait on this iPhone."; return false }
            problem = nil
            return true
        } catch { problem = "No connection to the online log. Records wait on this iPhone."; return false }
    }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    private static var model: String {
        var u = utsname(); uname(&u)
        return withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

/// A random device id and secret made on this phone. They say nothing about the person.
struct Identity: Codable {
    let id: String, secret: String

    static var current: Identity {
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "onyx", kSecAttrAccount: "log"]
        var found: CFTypeRef?
        if SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess,
           let d = found as? Data, let me = try? JSONDecoder().decode(Identity.self, from: d) { return me }
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let me = Identity(id: UUID().uuidString.lowercased(), secret: bytes.map { String(format: "%02x", $0) }.joined())
        if let d = try? JSONEncoder().encode(me) {
            SecItemDelete(query as CFDictionary)
            // Readable after the first unlock, because the log is also sent while the phone is locked.
            SecItemAdd(query.merging([kSecValueData: d, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
        }
        return me
    }
}
