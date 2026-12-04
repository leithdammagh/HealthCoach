import Foundation
import CoreBluetooth

struct FoundDevice: Identifiable {
    let id: UUID
    let peripheral: CBPeripheral
    var name: String
    var rssi: Int
    var advertisement: String
}

/// Milestone 2: discover the bracelet, connect, and show its real GATT table.
/// Read-only: it never writes to the bracelet.
final class BLEManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var stateText = "Bluetooth not started"
    @Published var scanning = false
    @Published var found: [FoundDevice] = []
    @Published var connected: CBPeripheral?
    @Published var connectionText = ""
    @Published var services: [CBService] = []
    @Published var values: [String: Data] = [:]
    @Published var log: [String] = []

    private var central: CBCentralManager?

    /// Services used to look for a bracelet that another app (QWatch Pro) already
    /// holds connected. The first is the Nordic UART service that OpenH59 found
    /// on a related band; whether the GX17 has it is what this screen verifies.
    private let probeServices = [
        CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"),
        CBUUID(string: "180A"), CBUUID(string: "180D"), CBUUID(string: "180F"),
    ]

    func start() {
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
    }

    func scan() {
        guard let central, central.state == .poweredOn else { return }
        found.removeAll()
        scanning = true
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        for p in central.retrieveConnectedPeripherals(withServices: probeServices) {
            upsert(p, name: p.name ?? "(no name)", rssi: 0, advertisement: "Already connected to this iPhone by another app")
        }
    }

    func stopScan() {
        central?.stopScan()
        scanning = false
    }

    func connect(_ device: FoundDevice) {
        stopScan()
        services = []
        values = [:]
        log = []
        connectionText = "Connecting to \(device.name)…"
        device.peripheral.delegate = self
        connected = device.peripheral
        central?.connect(device.peripheral, options: nil)
    }

    func disconnect() {
        if let p = connected { central?.cancelPeripheralConnection(p) }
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
        if log.count > 500 { log.removeLast() }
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
        var lines = ["Device: \(connected?.name ?? "?")  id: \(connected?.identifier.uuidString ?? "?")", ""]
        for s in services {
            lines.append("SERVICE \(s.uuid.uuidString)")
            for c in s.characteristics ?? [] {
                lines.append("  CHAR \(c.uuid.uuidString) [\(Self.describe(c.properties))]")
                if let v = values[c.uuid.uuidString] { lines.append("    value: \(Self.hex(v))") }
            }
        }
        lines.append("")
        lines.append("NOTIFICATIONS (newest first)")
        lines.append(contentsOf: log)
        return lines.joined(separator: "\n")
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: stateText = "Bluetooth on"
        case .poweredOff: stateText = "Bluetooth is off"
        case .unauthorized: stateText = "Bluetooth permission denied (Settings > Leith Bracelet)"
        case .unsupported: stateText = "Bluetooth LE not supported"
        default: stateText = "Bluetooth starting…"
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
        }
        objectWillChange.send()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        values[characteristic.uuid.uuidString] = data
        if characteristic.isNotifying {
            note("\(characteristic.uuid.uuidString.prefix(8))  \(Self.hex(data))")
        }
    }
}
