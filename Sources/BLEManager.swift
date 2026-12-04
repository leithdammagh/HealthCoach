import Foundation
import CoreBluetooth

struct FoundDevice: Identifiable {
    let id: UUID
    let peripheral: CBPeripheral
    var name: String
    var rssi: Int
    var advertisement: String
}

/// Bluetooth link to the bracelet: scan, connect, GATT inspection, and data sync
/// using the H59 protocol. Besides reading data it sets the bracelet's clock
/// on each sync and can switch on continuous heart-rate recording.
final class BLEManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = BLEManager()
    @Published var stateText = "Bluetooth not started"
    @Published var scanning = false
    @Published var found: [FoundDevice] = []
    @Published var connected: CBPeripheral?
    @Published var connectionText = ""
    @Published var services: [CBService] = []
    @Published var values: [String: Data] = [:]
    @Published var log: [String] = []
    @Published var isBand = false
    @Published var syncing = false
    @Published var syncText = ""
    @Published var measuring = false
    @Published var liveHR: Int?
    @Published var liveSpO2: Int?
    @Published var measureFailed = false

    private var central: CBCentralManager?
    private var rxChar: CBCharacteristic?
    private var txChar: CBCharacteristic?
    private var bcWriteChar: CBCharacteristic?
    private var bcNotifyChar: CBCharacteristic?

    private struct Job {
        let wait: Double
        let start: () -> Void
        let finish: () -> Void
    }
    private var jobs: [Job] = []
    private var running = false
    private var generation = 0
    private var collected: [[UInt8]] = []
    private var bcBuffer: [UInt8] = []
    private var bcFrames: [(UInt8, [UInt8])] = []
    private var liveSamples: [Int] = []
    private var measureKind: UInt8 = 1
    private var syncedThisConnection = false

    private let defaults = UserDefaults.standard
    var savedBandID: UUID? { defaults.string(forKey: "bandID").flatMap { UUID(uuidString: $0) } }
    var account: String {
        get { defaults.string(forKey: "qwatchAccount") ?? "" }
        set { defaults.set(newValue, forKey: "qwatchAccount"); objectWillChange.send() }
    }

    private var probeServices: [CBUUID] {
        [CBUUID(string: H59.service), CBUUID(string: "180A"), CBUUID(string: "180D"), CBUUID(string: "180F")]
    }

    // MARK: Lifecycle

    func start() {
        // The restore identifier lets iOS relaunch the app in the background when the
        // bracelet reconnects or sends data.
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main,
                                       options: [CBCentralManagerOptionRestoreIdentifierKey: "leith-bracelet-central"])
        }
    }

    /// Called at launch: only touches Bluetooth once a bracelet has been paired in the app.
    func startIfPaired() {
        if savedBandID != nil { start() }
        autoConnect()
    }

    func autoConnect() {
        guard let central, central.state == .poweredOn, connected == nil else { return }
        if let id = savedBandID, let p = central.retrievePeripherals(withIdentifiers: [id]).first {
            attach(p, name: p.name ?? "bracelet")
        } else if let p = central.retrieveConnectedPeripherals(withServices: [CBUUID(string: H59.service)]).first {
            attach(p, name: p.name ?? "bracelet")
        }
    }

    func scan() {
        guard let central, central.state == .poweredOn else { return }
        found.removeAll()
        scanning = true
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        for p in central.retrieveConnectedPeripherals(withServices: probeServices) {
            upsert(p, name: p.name ?? "(no name)", rssi: 0, advertisement: "Already connected to this iPhone")
        }
    }

    func stopScan() {
        central?.stopScan()
        scanning = false
    }

    func connect(_ device: FoundDevice) { attach(device.peripheral, name: device.name) }

    private func attach(_ p: CBPeripheral, name: String) {
        stopScan()
        resetLink()
        services = []
        values = [:]
        log = []
        connectionText = "Connecting to \(name)…"
        p.delegate = self
        connected = p
        central?.connect(p, options: nil)
    }

    func disconnect() {
        defaults.removeObject(forKey: "bandID")
        if let p = connected { central?.cancelPeripheralConnection(p) }
    }

    private func resetLink() {
        generation += 1
        jobs = []
        running = false
        rxChar = nil; txChar = nil; bcWriteChar = nil; bcNotifyChar = nil
        isBand = false
        syncing = false
        measuring = false
        syncedThisConnection = false
        bcBuffer = []
    }

    private func upsert(_ p: CBPeripheral, name: String, rssi: Int, advertisement: String) {
        if let i = found.firstIndex(where: { $0.id == p.identifier }) {
            found[i].rssi = rssi
            found[i].name = name
        } else {
            found.append(FoundDevice(id: p.identifier, peripheral: p, name: name, rssi: rssi, advertisement: advertisement))
        }
        found.sort { $0.rssi > $1.rssi }
    }

    private func note(_ line: String) {
        let stamp = Date().formatted(date: .omitted, time: .standard)
        log.insert("\(stamp)  \(line)", at: 0)
        if log.count > 600 { log.removeLast() }
    }

    static func describe(_ p: CBCharacteristicProperties) -> String {
        var out: [String] = []
        if p.contains(.read) { out.append("read") }
        if p.contains(.write) { out.append("write") }
        if p.contains(.writeWithoutResponse) { out.append("write-no-response") }
        if p.contains(.notify) { out.append("notify") }
        if p.contains(.indicate) { out.append("indicate") }
        return out.joined(separator: ", ")
    }

    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined(separator: " ") }

    /// Plain-text dump to send back for protocol analysis.
    var report: String {
        var lines = ["Device: \(connected?.name ?? "?")  id: \(connected?.identifier.uuidString ?? "?")",
                     "H59 protocol detected: \(isBand)  sleep channel: \(bcWriteChar != nil)", ""]
        for s in services {
            lines.append("SERVICE \(s.uuid.uuidString)")
            for c in s.characteristics ?? [] {
                lines.append("  CHAR \(c.uuid.uuidString) [\(Self.describe(c.properties))]")
                if let v = values[c.uuid.uuidString] { lines.append("    value: \(Self.hex(v))") }
            }
        }
        lines.append("")
        lines.append("PACKETS (newest first; > sent, < received)")
        lines.append(contentsOf: log)
        return lines.joined(separator: "\n")
    }

    // MARK: Request queue

    private func write(_ data: Data, to characteristic: CBCharacteristic?) {
        guard let p = connected, let c = characteristic else { return }
        note("> \(Self.hex(data))")
        p.writeValue(data, for: c, type: c.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse)
    }

    private func pump() {
        guard !running, !jobs.isEmpty else { return }
        running = true
        let job = jobs.removeFirst()
        let gen = generation
        job.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + job.wait) {
            guard gen == self.generation else { return }
            job.finish()
            self.running = false
            self.pump()
        }
    }

    private func uart(_ cmd: UInt8, _ sub: [UInt8] = [], wait: Double, _ done: @escaping ([[UInt8]]) -> Void) {
        jobs.append(Job(wait: wait, start: {
            self.collected = []
            self.write(H59.packet(cmd, sub), to: self.rxChar)
        }, finish: {
            done(self.collected.filter { $0.first == cmd })
        }))
    }

    private func bc(_ type: UInt8, _ body: [UInt8] = [], wait: Double, _ done: @escaping ([UInt8]) -> Void) {
        jobs.append(Job(wait: wait, start: {
            self.bcFrames = []
            self.write(H59.bcFrame(type, body), to: self.bcWriteChar)
        }, finish: {
            let bodies = self.bcFrames.filter { $0.0 == type }.map { $0.1 }
            done(bodies.max(by: { $0.count < $1.count }) ?? [])
        }))
    }

    // MARK: Sync

    /// Downloads history from the bracelet: today and yesterday by default,
    /// or the whole week it keeps in memory.
    func sync(days: Int = 2) {
        guard isBand, !syncing, !measuring else { return }
        syncing = true
        syncText = "Syncing…"
        let data = BandData.shared

        // Keep the bracelet's clock right, as its own app would; history is stamped with it.
        uart(H59.cmdSetTime, H59.clockPayload(), wait: 1.0) { _ in }
        uart(H59.cmdBattery, wait: 1.2) { packets in
            if let p = packets.last, p.count >= 3 {
                data.battery = Int(p[1])
                data.charging = p[2] != 0
            }
        }
        for day in 0..<max(1, days) {
            let d = UInt8(day)
            uart(H59.cmdSteps, [d, 0x0F, 0x00, 0x5F, 0x01], wait: 3) { packets in
                data.steps.merge(H59.parseSteps(packets)) { _, new in new }
            }
            uart(H59.cmdHeartRate, H59.bandMidnight(day: day), wait: 3.5) { packets in
                data.hr.merge(H59.parseHeartRate(packets, day: day)) { _, new in new }
            }
            uart(H59.cmdStress, [d], wait: 3) { packets in
                data.stress.merge(H59.parseSlots(packets, day: day)) { _, new in new }
            }
            uart(H59.cmdHRV, [d], wait: 3) { packets in
                data.hrv.merge(H59.parseSlots(packets, day: day)) { _, new in new }
            }
        }
        let name = account.split(separator: "@").first.map(String.init) ?? ""
        if bcWriteChar != nil {
            // The sign-in is only sent when an account name is set; without one the
            // requests are still tried in case this firmware answers anyway.
            if !name.isEmpty { bc(H59.bcLogin, H59.loginBody(account: name), wait: 0.5) { _ in } }
            bc(H59.bcInit, wait: 0.5) { _ in }
            bc(H59.bcSleep, [0xFF, 0x01], wait: 4) { body in
                data.mergeNights(H59.parseSleep(body))
            }
            for day in 0..<max(1, days) {
                bc(H59.bcSpO2, [UInt8(truncatingIfNeeded: -day)], wait: 4) { body in
                    data.spo2.merge(H59.parseSpO2(body, day: day)) { _, new in new }
                }
            }
        }
        jobs.append(Job(wait: 0.1, start: {}, finish: {
            data.lastSync = Date()
            data.save()
            self.syncing = false
            self.syncText = "Synced at \(Date().timeText)"
            Alerts.evaluate()
        }))
        pump()
    }

    /// Turns on round-the-clock heart-rate recording, one reading every 5 minutes.
    func enableHeartRateLogging() {
        guard isBand, !syncing, !measuring else { return }
        write(H59.packet(H59.cmdHeartRateLog, [2, 1, 5]), to: rxChar)
        defaults.set(true, forKey: "hrLoggingSet")
        objectWillChange.send()
    }

    var heartRateLoggingSet: Bool { defaults.bool(forKey: "hrLoggingSet") }

    /// Syncs when the app comes to the front and the last sync is over 10 minutes old.
    func syncIfStale() {
        if let last = BandData.shared.lastSync, Date().timeIntervalSince(last) < 600 { return }
        sync()
    }

    /// One on-demand reading (median of up to 6 samples, 45 s limit).
    /// Kind 1 is heart rate, kind 3 is blood oxygen.
    func measure(kind: UInt8) {
        guard isBand, !syncing, !measuring else { return }
        measuring = true
        measureKind = kind
        liveSamples = []
        let gen = generation
        write(H59.packet(H59.cmdRealtime, [kind, 1]), to: rxChar)
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) {
            if gen == self.generation, self.measuring { self.finishMeasure() }
        }
    }

    func measureHeartRate() { measure(kind: 1) }
    func measureSpO2() { measure(kind: 3) }

    private func finishMeasure() {
        write(H59.packet(H59.cmdRealtimeStop, [measureKind, 0, 0]), to: rxChar)
        measuring = false
        let sorted = liveSamples.sorted()
        guard !sorted.isEmpty else { measureFailed = true; return }
        measureFailed = false
        let value = sorted[sorted.count / 2]
        let key = Int(Date().timeIntervalSince1970)
        if measureKind == 3 {
            liveSpO2 = value
            BandData.shared.spo2[key] = value
        } else {
            liveHR = value
            BandData.shared.hr[key] = value
        }
        BandData.shared.save()
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            stateText = "Bluetooth on"
            if let p = connected {
                // Restored by iOS after a background relaunch.
                if p.state == .connected { p.discoverServices(nil) } else { central.connect(p, options: nil) }
            } else {
                autoConnect()
            }
        case .poweredOff: stateText = "Bluetooth is off"
        case .unauthorized: stateText = "Bluetooth permission denied (Settings > Leith Bracelet)"
        case .unsupported: stateText = "Bluetooth LE not supported"
        default: stateText = "Bluetooth starting…"
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        if let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral], let p = restored.first {
            p.delegate = self
            connected = p
            connectionText = "Reconnecting to bracelet…"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "(no name)"
        var parts: [String] = []
        if let uuids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID], !uuids.isEmpty {
            parts.append("services: " + uuids.map { $0.uuidString }.joined(separator: ", "))
        }
        if let m = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data {
            parts.append("mfr: " + Self.hex(m))
        }
        upsert(peripheral, name: name, rssi: RSSI.intValue, advertisement: parts.joined(separator: "\n"))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectionText = "Connected to \(peripheral.name ?? "device"). Discovering services…"
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connectionText = "Failed to connect: \(error?.localizedDescription ?? "unknown error")"
        connected = nil
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connectionText = "Disconnected" + (error.map { ": \($0.localizedDescription)" } ?? "")
        connected = nil
        resetLink()
        // Keep a standing request open so iOS reconnects when the bracelet is back in range.
        if savedBandID == peripheral.identifier {
            peripheral.delegate = self
            connected = peripheral
            connectionText = "Waiting for bracelet…"
            central.connect(peripheral, options: nil)
        }
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        services = peripheral.services ?? []
        connectionText = "Connected. \(services.count) services."
        for s in services { peripheral.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            if c.properties.contains(.read) { peripheral.readValue(for: c) }
            if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: c)
            }
            switch c.uuid {
            case CBUUID(string: H59.rx): rxChar = c
            case CBUUID(string: H59.tx): txChar = c
            case CBUUID(string: H59.bcWrite): bcWriteChar = c
            case CBUUID(string: H59.bcNotify): bcNotifyChar = c
            default: break
            }
        }
        objectWillChange.send()
        if rxChar != nil, txChar != nil, !syncedThisConnection {
            syncedThisConnection = true
            isBand = true
            defaults.set(peripheral.identifier.uuidString, forKey: "bandID")
            connectionText = "Connected to \(peripheral.name ?? "bracelet")."
            let gen = generation
            // Give the notification subscriptions a moment before the first request.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if gen == self.generation {
                    // First time on this phone: pull the full week the bracelet stores.
                    let first = !self.defaults.bool(forKey: "weekSynced")
                    self.defaults.set(true, forKey: "weekSynced")
                    self.sync(days: first ? 7 : 2)
                }
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        if characteristic.uuid == txChar?.uuid {
            note("< \(Self.hex(data))")
            if bytes.first == H59.cmdRealtime {
                if measuring, bytes.count >= 4, bytes[1] == measureKind {
                    if bytes[2] != 0 {
                        finishMeasure()
                    } else if bytes[3] > 0 {
                        liveSamples.append(Int(bytes[3]))
                        if liveSamples.count >= 6 { finishMeasure() }
                    }
                }
            } else {
                collected.append(bytes)
            }
        } else if characteristic.uuid == bcNotifyChar?.uuid {
            note("< bc \(Self.hex(data))")
            bcBuffer += bytes
            while true {
                guard let i = bcBuffer.firstIndex(of: 0xBC) else { bcBuffer = []; break }
                if i > 0 { bcBuffer.removeFirst(i) }
                guard bcBuffer.count >= 6 else { break }
                let total = 6 + Int(bcBuffer[2]) + Int(bcBuffer[3]) << 8
                guard bcBuffer.count >= total else { break }
                bcFrames.append((bcBuffer[1], Array(bcBuffer[6..<total])))
                bcBuffer.removeFirst(total)
            }
        } else {
            values[characteristic.uuid.uuidString] = data
            if characteristic.isNotifying { note("\(characteristic.uuid.uuidString.prefix(8))  \(Self.hex(data))") }
        }
    }
}
