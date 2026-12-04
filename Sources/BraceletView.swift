import SwiftUI
import CoreBluetooth

struct BraceletView: View {
    @EnvironmentObject var ble: BLEManager
    @EnvironmentObject var band: BandData

    var body: some View {
        Group {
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
                    Text("Disconnect also makes the app forget the bracelet.")
                }

                if ble.isBand {
                    Section {
                        LabeledContent("Battery", value: band.battery.map { "\($0)%" + (band.charging ? " (charging)" : "") } ?? "–")
                        LabeledContent("Last sync", value: band.lastSync.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "never")
                        if ble.syncing {
                            HStack { ProgressView(); Text("Syncing, about 30 seconds…") }
                        } else {
                            Button("Sync now") { ble.sync() }
                        }
                        Button(ble.measuring ? "Measuring, keep still…" : "Measure heart rate now") { ble.measureHeartRate() }
                            .disabled(ble.measuring || ble.syncing)
                        if let bpm = ble.liveHR { LabeledContent("Live heart rate", value: "\(bpm) bpm") }
                    } header: { Text("H59 bracelet") }

                    Section {
                        LabeledContent("Bracelet clock", value: "set on every sync")
                        Button(ble.heartRateLoggingSet ? "24/7 heart-rate recording: on" : "Turn on 24/7 heart-rate recording") { ble.enableHeartRateLogging() }
                            .disabled(ble.syncing || ble.measuring)
                    } header: { Text("Running without QWatch Pro") } footer: {
                        Text("This app now keeps the bracelet's clock right and can keep heart rate recording every 5 minutes, the two jobs QWatch Pro did in the background. Stress, HRV and blood-oxygen monitoring keep the settings they already have on the bracelet. Do not tap Détacher in QWatch Pro: unpairing there may reset the bracelet.")
                    }

                    Section {
                        TextField("Bracelet account email", text: Binding(get: { ble.account }, set: { ble.account = $0 }))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.emailAddress)
                    } header: { Text("Sleep and blood oxygen") } footer: {
                        Text("The bracelet only releases sleep stages and SpO2 history after a sign-in message carrying the account name it was first registered with (the email you used in QWatch Pro). Only the part before the @ is sent, to the bracelet, never to the internet. No password is needed.")
                    }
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
                    } header: { Text("Raw packets") }
                }
            }
            .navigationTitle("Bracelet")
            .onAppear { ble.start() }
        }
    }
}
