import SwiftUI
import CoreBluetooth

struct BraceletView: View {
    @EnvironmentObject var ble: BLEManager

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(ble.stateText)
                    if !ble.connectionText.isEmpty { Text(ble.connectionText).font(.callout) }
                    if ble.connected != nil {
                        Button("Disconnect", role: .destructive) { ble.disconnect() }
                        ShareLink("Share report", item: ble.report)
                    } else {
                        Button(ble.scanning ? "Stop scan" : "Scan for devices") {
                            ble.scanning ? ble.stopScan() : ble.scan()
                        }
                    }
                } header: { Text("Status") } footer: {
                    Text("This screen only reads. If the bracelet does not appear, force-quit QWatch Pro and scan again.")
                }

                if ble.connected == nil {
                    Section {
                        ForEach(ble.found) { device in
                            Button { ble.connect(device) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(device.name).font(.headline)
                                        Spacer()
                                        Text("\(device.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if !device.advertisement.isEmpty {
                                        Text(device.advertisement).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } header: { Text("Devices nearby (strongest signal first)") }
                } else {
                    ForEach(ble.services, id: \.uuid) { service in
                        Section {
                            ForEach(service.characteristics ?? [], id: \.uuid) { c in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.uuid.uuidString).font(.caption.monospaced())
                                    Text(BLEManager.describe(c.properties)).font(.caption).foregroundStyle(.secondary)
                                    if let v = ble.values[c.uuid.uuidString] {
                                        Text(BLEManager.hex(v)).font(.caption2.monospaced()).foregroundStyle(.tint)
                                    }
                                }
                            }
                        } header: { Text("Service \(service.uuid.uuidString)") }
                    }
                    Section {
                        if ble.log.isEmpty { Text("No notifications yet.").foregroundStyle(.secondary) }
                        ForEach(Array(ble.log.prefix(100).enumerated()), id: \.offset) { _, line in
                            Text(line).font(.caption2.monospaced())
                        }
                    } header: { Text("Raw notifications") }
                }
            }
            .navigationTitle("Bracelet")
            .onAppear { ble.start() }
        }
    }
}
