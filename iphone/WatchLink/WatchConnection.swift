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
    /// Called after new readings were stored.
    var onNewReadings: (() -> Void)?

    private let readings: ReadingStore
    private var central: CBCentralManager?
    private var watch: CBPeripheral?
    private var control: CBCharacteristic?
    private var data: CBCharacteristic?

    private var listing: Data?   // non-nil while the file list is arriving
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
        if Self.hasPairedBefore { start() }
    }

    func start() {
        problem = nil
        if central == nil {
            state = .searching
            central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionRestoreIdentifierKey: "watchlink.central"])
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
        problem = nil; isSyncing = true; listing = Data()
        send(LinkProtocol.listCommand(chunk: chunk))
        watchForStall()
    }

    func syncIfDue() {
        if let lastSynced, Date().timeIntervalSince(lastSynced) < 300 { return }
        sync()
    }

    func sendContacts() {
        LinkProtocol.pieces(command: LinkProtocol.contacts, lines: ContactsSender.lines(), limit: writeLimit).forEach(send)
    }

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
        } else {
            state = .searching
            central.scanForPeripherals(withServices: [LinkProtocol.service])
        }
    }

    private func reset() {
        control = nil; data = nil; listing = nil; queue = []; current = nil; received = Data()
        isSyncing = false; stall?.cancel()
    }

    private func setupFailed(_ message: String) {
        problem = message
        if let watch { central?.cancelPeripheralConnection(watch) }   // the disconnect handler tries again
    }

    // MARK: Sync

    private var writeLimit: Int { min(watch?.maximumWriteValueLength(for: .withoutResponse) ?? 20, 500) }
    private var chunk: UInt16 { UInt16(max(17, writeLimit - 3)) }

    private func send(_ d: Data) {
        guard let watch, let control else { return }
        watch.writeValue(d, for: control, type: .withResponse)
    }

    private func syncFailed(_ message: String) {
        listing = nil; queue = []; current = nil; received = Data(); isSyncing = false; stall?.cancel()
        problem = message
    }

    private func watchForStall() {
        stall?.cancel()
        stall = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { self?.syncFailed("The watch stopped answering. It will try again shortly.") }
        }
    }

    private func next() {
        guard let file = queue.first else { return finish() }
        current = file; received = Data()
        let have = readings.size(file.name)
        // At most 128 KB at a time, stored as it arrives, so a dropped link costs only the piece in flight.
        send(LinkProtocol.getCommand(name: file.name, offset: have, length: min(file.size - have, 131_072), chunk: chunk))
        watchForStall()
    }

    private func finish() {
        isSyncing = false; stall?.cancel()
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
        case .error(let text): if isSyncing { syncFailed("The watch reported a problem: \(text)") }
        case .listing(let d): listing?.append(d); watchForStall()
        case .fileData(let d): received.append(d); watchForStall()
        case .end(let total, let crc):
            if let whole = listing {
                listing = nil
                guard whole.count == total else { return syncFailed("The file list arrived incomplete.") }
                queue = LinkProtocol.parseListing(whole).filter { readings.size($0.name) < $0.size }
                return next()
            }
            guard let file = current else { return }
            guard received.count == total, total > 0, CRC32.checksum(received) == crc else { return syncFailed("A file arrived damaged. It will be fetched again.") }
            do { try readings.append(received, to: file.name) } catch { return syncFailed("Could not store readings: \(error.localizedDescription)") }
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
        p.discoverCharacteristics([LinkProtocol.control, LinkProtocol.data], for: s)
    }

    func peripheral(_ p: CBPeripheral, didModifyServices invalidated: [CBService]) {
        reset(); state = .connecting
        p.discoverServices([LinkProtocol.service])   // the watch app restarted
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        control = s.characteristics?.first { $0.uuid == LinkProtocol.control }
        data = s.characteristics?.first { $0.uuid == LinkProtocol.data }
        guard let data, control != nil else { return setupFailed("The watch app looks out of date.") }
        p.setNotifyValue(true, for: data)   // encrypted, so this is the moment iOS asks to pair
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        if let error { return setupFailed("Pairing did not finish: \(error.localizedDescription)") }
        guard ch.isNotifying else { return }
        UserDefaults.standard.set(p.identifier.uuidString, forKey: Self.watchKey)
        problem = nil; state = .connected
        sync()
        sendContacts()
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor ch: CBCharacteristic, error: Error?) {
        if let error, isSyncing { syncFailed(error.localizedDescription) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        if error == nil, let v = ch.value, let frame = LinkProtocol.Frame(v) { handle(frame) }
    }
}
