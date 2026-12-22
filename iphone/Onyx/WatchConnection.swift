import CoreBluetooth
import Foundation

/// Finds the watch, keeps the Bluetooth link open, and downloads new readings over it.
/// The same paired link is what lets the watch receive notifications, calls and music, which iOS provides by itself.
@MainActor @Observable
final class WatchConnection: NSObject {
    enum State: Equatable { case notPaired, bluetoothOff, notAllowed, searching, connecting, connected }

    private(set) var state: State = .notPaired
    private(set) var isSyncing = false
    private(set) var problem: String?
    private(set) var lastSynced = UserDefaults.standard.object(forKey: "lastSynced") as? Date
    /// What the watch last said about itself. Nil until it answers, and always nil for a watch app older than version 2.
    private(set) var status: WatchStatus?
    private(set) var apps: [SeenApp] = []
    /// 0 until known.
    private(set) var version = 0
    private(set) var isFinding = false
    /// Called after new readings were stored.
    var onNewReadings: (() -> Void)?
    /// Called for the online log and the problem list.
    var onRecord: ((LogRecord) -> Void)?
    /// Called once the link is up and its version is known.
    var onReady: (() -> Void)?

    private let readings: ReadingStore
    private var central: CBCentralManager?
    private var watch: CBPeripheral?
    private var control: CBCharacteristic?
    private var data: CBCharacteristic?

    /// The one question the watch is answering now. Answers carry no name, so there is only ever one.
    private enum Exchange: Equatable { case none, status, apps, listing, file }
    private var exchange = Exchange.none
    private var answer = Data()
    private var syncWanted = false
    private var syncBegan = Date.now
    private var syncBytes = 0
    private var session: LogRecord?
    private var versionCharacteristic: CBCharacteristic?
    private var heartbeat: Task<Void, Never>?
    private var findTimer: Task<Void, Never>?
    private var queue: [LinkProtocol.RemoteFile] = []
    private var current: LinkProtocol.RemoteFile?
    private var received = Data()
    private var stall: Task<Void, Never>?

    private static let watchKey = "watchIdentifier"
    static var hasPairedBefore: Bool { UserDefaults.standard.string(forKey: watchKey) != nil }

    init(readings: ReadingStore = .standard) {
        self.readings = readings
        super.init()
        // Must happen at launch: iOS can start the app in the background to hand a connection back.
        #if DEBUG
        if Demo.isOn { return }
        #endif
        if Self.hasPairedBefore { start() }
    }

    func start() {
        problem = nil
        if central == nil {
            state = .searching
            central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionRestoreIdentifierKey: "onyx.central"])
        } else if state != .connected { connect() }
    }

    /// Forgets which watch this is and looks for one again. iOS keeps its own pairing until it is removed in Settings.
    func forget() {
        if let watch { central?.cancelPeripheralConnection(watch) }
        UserDefaults.standard.removeObject(forKey: Self.watchKey)
        reset(); watch = nil; problem = nil
        central?.stopScan()
        state = .notPaired
    }

    func sync() {
        guard state == .connected, !isSyncing else { return }
        guard exchange == .none else { syncWanted = true; return }
        problem = nil; isSyncing = true; syncWanted = false; syncBegan = .now; syncBytes = 0
        version >= 2 ? ask(.status) : ask(.listing)
    }

    /// Asks the watch how it is doing. An answer is proof that the link works, unlike "connected".
    func checkStatus() {
        guard state == .connected, version >= 2, exchange == .none else { return }
        ask(.status)
    }

    /// Checks every 20 seconds while the app is on screen. In the background the watch's own hints are enough.
    func watchClosely(_ on: Bool) {
        heartbeat?.cancel()
        guard on else { return }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                self?.checkStatus()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    func sendRules(_ rules: AlertRules) {
        guard version >= 2 else { return }
        LinkProtocol.pieces(command: LinkProtocol.rules, lines: rules.lines, limit: writeLimit).forEach(send)
    }

    func find(_ on: Bool) {
        guard state == .connected, version >= 2 else { return }
        send(Data([LinkProtocol.find, on ? 1 : 0]))
        isFinding = on
        findTimer?.cancel()
        guard on else { return }
        findTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))   // the watch stops by itself then
            if !Task.isCancelled { self?.isFinding = false }
        }
    }

    /// Makes the watch open its alert session with this iPhone again.
    func restartAlerts() {
        guard state == .connected, version >= 2 else { return }
        send(Data([LinkProtocol.restartAlerts]))
        Task { [weak self] in try? await Task.sleep(for: .seconds(8)); self?.checkStatus() }
    }

    private func ask(_ what: Exchange) {
        let command: UInt8 = switch what { case .status: LinkProtocol.status; case .apps: LinkProtocol.apps; default: LinkProtocol.list }
        exchange = what; answer = Data()
        send(LinkProtocol.ask(command, chunk: chunk))
        watchForStall()
    }

    func syncIfDue() {
        if let lastSynced, Date().timeIntervalSince(lastSynced) < 300 { return }
        sync()
    }

    func sendContacts() {
        LinkProtocol.pieces(command: LinkProtocol.contacts, lines: ContactsSender.lines(), limit: writeLimit).forEach(send)
    }

    #if DEBUG
    func demo(_ s: WatchStatus, apps: [SeenApp]) { status = s; self.apps = apps; version = 2; state = .connected; lastSynced = .now - 180 }
    #endif

    // MARK: Connection

    private func connect() {
        guard let central, central.state == .poweredOn else { return }
        if watch == nil, let id = UserDefaults.standard.string(forKey: Self.watchKey).flatMap(UUID.init) {
            watch = central.retrievePeripherals(withIdentifiers: [id]).first
        }
        if let watch {
            watch.delegate = self
            if watch.state == .connected { state = .connecting; watch.discoverServices([LinkProtocol.service]) }
            else { state = .searching; central.connect(watch) }   // never times out, and wakes the app when the watch is near
        } else if let known = central.retrieveConnectedPeripherals(withServices: [LinkProtocol.service]).first {
            watch = known; known.delegate = self; state = .connecting   // already paired in Settings
            central.connect(known)
        } else {
            state = .searching
            central.scanForPeripherals(withServices: [LinkProtocol.service])
        }
    }

    private func reset() {
        control = nil; data = nil; versionCharacteristic = nil; queue = []; current = nil; received = Data()
        exchange = .none; answer = Data(); syncWanted = false; isFinding = false
        isSyncing = false; stall?.cancel()
    }

    private func setupFailed(_ message: String) {
        problem = message
        onRecord?(.error("setup", step: "connect"))
        if let watch { central?.cancelPeripheralConnection(watch) }   // the disconnect handler tries again
    }

    // MARK: Sync

    private var writeLimit: Int { min(watch?.maximumWriteValueLength(for: .withoutResponse) ?? 20, 500) }
    private var chunk: UInt16 { UInt16(max(17, writeLimit - 3)) }

    private func send(_ d: Data) {
        guard let watch, let control else { return }
        watch.writeValue(d, for: control, type: .withResponse)
    }

    private func syncFailed(_ message: String, code: String = "transfer") {
        let step = switch exchange { case .none: "write"; case .status: "status"; case .apps: "apps"; case .listing: "list"; case .file: "file" }
        onRecord?(.error(code, step: step))
        if isSyncing { onRecord?(.sync(began: syncBegan, bytes: syncBytes, ok: false)) }
        exchange = .none; answer = Data(); queue = []; current = nil; received = Data(); isSyncing = false; stall?.cancel()
        problem = message
    }

    private func watchForStall() {
        stall?.cancel()
        stall = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let self else { return }
            self.syncFailed("The watch is connected but stopped answering. Connecting again.", code: "silent")
            if let watch = self.watch { self.central?.cancelPeripheralConnection(watch) }   // the disconnect handler connects again
        }
    }

    private func next() {
        guard let file = queue.first else { return finish() }
        current = file; received = Data(); exchange = .file
        let have = readings.size(file.name)
        // At most 128 KB at a time, stored as it arrives, so a dropped link costs only the piece in flight.
        send(LinkProtocol.getCommand(name: file.name, offset: have, length: min(file.size - have, 131_072), chunk: chunk))
        watchForStall()
    }

    private func finish() {
        isSyncing = false; exchange = .none; stall?.cancel()
        onRecord?(.sync(began: syncBegan, bytes: syncBytes, ok: true))
        let now = Date()
        lastSynced = now
        UserDefaults.standard.set(now, forKey: "lastSynced")
        send(Data([LinkProtocol.synced]) + UInt32(now.timeIntervalSince1970).littleEndianData)
        // Tell the watch what is safely here, so it can delete past days.
        LinkProtocol.pieces(command: LinkProtocol.ack, lines: readings.names().map { "\($0),\(readings.size($0))" }, limit: writeLimit).forEach(send)
        readings.removeOld()
        onNewReadings?()
    }

    private func handle(_ frame: LinkProtocol.Frame) {
        switch frame {
        case .hint: sync()
        case .status(let d), .apps(let d): answer.append(d); watchForStall()
        case .error(let text): if isSyncing { syncFailed("The watch reported a problem: \(text)") }
        case .listing(let d): answer.append(d); watchForStall()
        case .fileData(let d): received.append(d); watchForStall()
        case .end(let total, let crc):
            let whole = answer
            switch exchange {
            case .none: return
            case .status, .apps:
                guard whole.count == total, CRC32.checksum(whole) == crc else { return syncFailed("An answer arrived damaged.") }
                if exchange == .apps { apps = SeenApp.parse(whole); return ask(.listing) }
                status = WatchStatus(whole, received: .now)
                if isSyncing { return ask(.apps) }
                exchange = .none; stall?.cancel()
                if syncWanted { sync() }
                return
            case .listing:
                guard whole.count == total else { return syncFailed("The file list arrived incomplete.") }
                queue = LinkProtocol.parseListing(whole).filter { readings.size($0.name) < $0.size }
                return next()
            case .file: break
            }
            guard let file = current else { return }
            guard received.count == total, total > 0, CRC32.checksum(received) == crc else { return syncFailed("A file arrived damaged. It will be fetched again.") }
            do { try readings.append(received, to: file.name) } catch { return syncFailed("Could not store readings: \(error.localizedDescription)") }
            syncBytes += total
            if readings.size(file.name) >= file.size { queue.removeFirst() }
            next()
        }
    }
}

// The central is created on the main queue, so every callback already arrives on the main actor.
extension WatchConnection: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn: connect()
        case .poweredOff: reset(); state = .bluetoothOff
        case .unauthorized: reset(); state = .notAllowed
        default: break
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        c.stopScan()
        watch = p; p.delegate = self; state = .connecting
        c.connect(p)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        state = .connecting
        p.discoverServices([LinkProtocol.service])
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        problem = error?.localizedDescription
        retryLater()
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        reset()
        if var s = session {
            s.ended = .now
            s.reason = switch (error as? CBError)?.code { case nil: "closed"; case .connectionTimeout: "range"; case .peripheralDisconnected: "watch"; case .peerRemovedPairingInformation: "unpaired"; default: "other" }
            session = nil; onRecord?(s)
        }
        guard state != .notPaired else { return }
        if (error as? CBError)?.code == .peerRemovedPairingInformation {
            problem = "The watch no longer knows this iPhone. In Settings > Bluetooth, forget the watch, then pair again."
            forgetKeepingProblem()
            return
        }
        state = .searching
        // Straight away when the link simply dropped, so iOS holds the request while the app sleeps.
        problem == nil ? c.connect(p) : retryLater()
    }

    func centralManager(_ c: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard let p = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first else { return }
        watch = p; p.delegate = self
    }

    private func forgetKeepingProblem() { let p = problem; forget(); problem = p }

    private func retryLater() {
        state = .searching
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.state == .searching else { return }
            self.connect()
        }
    }
}

extension WatchConnection: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == LinkProtocol.service }) else { return setupFailed("Open WatchLink on the watch, then try again.") }
        p.discoverCharacteristics([LinkProtocol.control, LinkProtocol.data, LinkProtocol.version], for: s)
    }

    func peripheral(_ p: CBPeripheral, didModifyServices invalidated: [CBService]) {
        reset(); state = .connecting
        p.discoverServices([LinkProtocol.service])   // the watch app restarted
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        control = s.characteristics?.first { $0.uuid == LinkProtocol.control }
        data = s.characteristics?.first { $0.uuid == LinkProtocol.data }
        versionCharacteristic = s.characteristics?.first { $0.uuid == LinkProtocol.version }
        guard let data, control != nil else { return setupFailed("The watch app looks out of date.") }
        p.setNotifyValue(true, for: data)   // encrypted, so this is the moment iOS asks to pair
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        if let error { return setupFailed("Pairing did not finish: \(error.localizedDescription)") }
        guard ch.isNotifying else { return }
        UserDefaults.standard.set(p.identifier.uuidString, forKey: Self.watchKey)
        // The version decides what can be asked, so read it before the first question.
        if let versionCharacteristic { p.readValue(for: versionCharacteristic) } else { ready(version: 1) }
    }

    private func ready(version: Int) {
        self.version = version
        problem = nil; state = .connected
        let s = LogRecord.session(); session = s; onRecord?(s)
        sync()
        sendContacts()
        onReady?()
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor ch: CBCharacteristic, error: Error?) {
        if let error, exchange != .none { syncFailed(error.localizedDescription, code: "write") }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        if ch.uuid == LinkProtocol.version { return ready(version: ch.value.map(LinkProtocol.versionNumber) ?? 1) }
        if error == nil, let v = ch.value, let frame = LinkProtocol.Frame(v) { handle(frame) }
    }
}
