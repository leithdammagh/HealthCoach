import Foundation

/// Wire format of the H59 band (QWatch Pro family), ported from the open-source
/// OpenH59 project, which decoded it against the official app. Everything here
/// is pure encoding/decoding with no Bluetooth calls.
enum H59 {
    static let service = "6E40FFF0-B5A3-F393-E0A9-E50E24DCCA9E"
    static let rx = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"        // commands (write)
    static let tx = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"        // replies (notify)
    static let bcWrite = "DE5BF72A-D711-4E47-AF26-65E3012A5DC7"   // sleep / SpO2 channel
    static let bcNotify = "DE5BF729-D711-4E47-AF26-65E3012A5DC7"

    static let cmdSetTime: UInt8 = 1
    static let cmdHeartRateLog: UInt8 = 22
    static let cmdBattery: UInt8 = 3
    static let cmdHeartRate: UInt8 = 21
    static let cmdStress: UInt8 = 55
    static let cmdHRV: UInt8 = 57
    static let cmdSteps: UInt8 = 67
    static let cmdRealtime: UInt8 = 105
    static let cmdRealtimeStop: UInt8 = 106
    static let bcLogin: UInt8 = 0x4A
    static let bcInit: UInt8 = 0x30
    static let bcSleep: UInt8 = 0x27
    static let bcSpO2: UInt8 = 0x2A

    // MARK: Encoding

    /// 16-byte frame: command, up to 14 payload bytes, checksum (sum of first 15 & 0xFF).
    static func packet(_ cmd: UInt8, _ sub: [UInt8] = []) -> Data {
        var p = [UInt8](repeating: 0, count: 16)
        p[0] = cmd
        for (i, b) in sub.prefix(14).enumerated() { p[i + 1] = b }
        p[15] = UInt8(p[0..<15].reduce(0) { $0 + Int($1) } & 0xFF)
        return Data(p)
    }

    static func crc16(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for b in bytes {
            crc ^= UInt16(b)
            for _ in 0..<8 { crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xA001 : crc >> 1 }
        }
        return crc
    }

    /// Variable-length frame: 0xBC, type, length (LE), CRC-16/MODBUS of body (LE), body.
    static func bcFrame(_ type: UInt8, _ body: [UInt8] = []) -> Data {
        let crc = crc16(body)
        let head: [UInt8] = [0xBC, type, UInt8(body.count & 0xFF), UInt8(body.count >> 8),
                             UInt8(crc & 0xFF), UInt8(crc >> 8)]
        return Data(head + body)
    }

    static func loginBody(account: String) -> [UInt8] {
        let text = account.data(using: .utf16LittleEndian) ?? Data()
        return [0x01, 0x01, 0x00, 0xFF, 0xFE] + [UInt8](text)
    }

    /// The band keeps a local-time clock, so "midnight" is local midnight encoded as if UTC.
    static func bandMidnight(day: Int) -> [UInt8] {
        let mid = Date().addingDays(-day).dayStart
        let value = UInt32(Int(mid.timeIntervalSince1970) + TimeZone.current.secondsFromGMT(for: mid))
        return [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
    }

    private static func toBCD(_ v: Int) -> UInt8 { UInt8(((v / 10) << 4) | (v % 10)) }

    /// Payload for the set-clock command: local date and time in BCD.
    static func clockPayload(_ date: Date = Date()) -> [UInt8] {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return [toBCD((c.year ?? 2000) % 100), toBCD(c.month ?? 1), toBCD(c.day ?? 1),
                toBCD(c.hour ?? 0), toBCD(c.minute ?? 0), toBCD(c.second ?? 0), 1]
    }

    static func bcd(_ b: UInt8) -> Int { Int((b >> 4) & 15) * 10 + Int(b & 15) }

    private static func epoch(_ date: Date) -> Int { Int(date.timeIntervalSince1970) }

    // MARK: Decoding (16-byte channel)

    /// Heart rate every 5 minutes for one day. Returns epoch seconds -> bpm.
    static func parseHeartRate(_ packets: [[UInt8]], day: Int) -> [Int: Int] {
        var raw: [Int] = []
        var index = 0
        for p in packets where p.count >= 16 {
            let sub = p[1]
            if sub == 0xFF { return [:] }
            if sub == 0 {
                raw = [Int](repeating: 0, count: Int(p[2]) * 13)
                index = 0
            } else {
                let values: [UInt8] = sub == 1 ? Array(p[6..<15]) : Array(p[2..<15])
                for v in values {
                    if index < raw.count { raw[index] = Int(v) }
                    index += 1
                }
            }
        }
        let base = Date().addingDays(-day).dayStart
        var out: [Int: Int] = [:]
        for (i, bpm) in raw.prefix(288).enumerated() where bpm > 0 {
            out[epoch(base.addingTimeInterval(Double(i) * 300))] = bpm
        }
        return out
    }

    /// Stress (cmd 55) and HRV (cmd 57): one value per slot, usually 30 minutes.
    static func parseSlots(_ packets: [[UInt8]], day: Int) -> [Int: Int] {
        var interval = 30
        var slots: [Int: Int] = [:]
        for p in packets where p.count >= 16 {
            let sub = p[1]
            if sub == 0xFF { return [:] }
            if sub == 0 {
                interval = p[3] == 0 ? 30 : Int(p[3])
            } else {
                for (i, v) in p[2..<15].enumerated() where v > 0 {
                    slots[(Int(sub) - 1) * 13 + i] = Int(v)
                }
            }
        }
        let base = Date().addingDays(-day).dayStart
        var out: [Int: Int] = [:]
        for (slot, v) in slots {
            out[epoch(base.addingTimeInterval(Double(slot * interval) * 60))] = v
        }
        return out
    }

    /// Steps, calories and distance per 15-minute slot.
    static func parseSteps(_ packets: [[UInt8]]) -> [Int: StepSlot] {
        var out: [Int: StepSlot] = [:]
        for p in packets where p.count >= 16 {
            if p[1] == 0xFF || p[1] == 0xF0 { continue }
            var c = DateComponents()
            c.year = 2000 + bcd(p[1])
            c.month = bcd(p[2])
            c.day = bcd(p[3])
            c.hour = Int(p[4]) / 4
            c.minute = (Int(p[4]) % 4) * 15
            guard let date = Calendar.current.date(from: c) else { continue }
            out[epoch(date)] = StepSlot(steps: Int(p[9]) | Int(p[10]) << 8,
                                        cal: Int(p[7]) | Int(p[8]) << 8,
                                        dist: Int(p[11]) | Int(p[12]) << 8)
        }
        return out
    }

    // MARK: Decoding (bc channel)

    /// All stored nights in one blob: count, then per night a 6-byte header
    /// [index][?][start u16][end u16] (minutes after midnight) and (stage, minutes) pairs.
    static func parseSleep(_ body: [UInt8]) -> [SleepNight] {
        guard body.count >= 8 else { return [] }
        var out: [SleepNight] = []
        var i = 1
        for _ in 0..<Int(body[0]) {
            guard i + 6 <= body.count else { break }
            let idx = Int(body[i])
            let startMin = Int(body[i + 2]) | Int(body[i + 3]) << 8
            let endMin = Int(body[i + 4]) | Int(body[i + 5]) << 8
            let duration = ((endMin - startMin) % 1440 + 1440) % 1440
            i += 6
            var segments: [SleepSegment] = []
            var acc = 0
            while i + 2 <= body.count, acc < duration {
                let stage = Int(body[i]), minutes = Int(body[i + 1])
                guard (2...5).contains(stage) else { break }
                if minutes > 0 { segments.append(SleepSegment(stage: stage, minutes: minutes)) }
                acc += minutes
                i += 2
            }
            guard !segments.isEmpty else { continue }
            let wakeDay = Date().addingDays(-idx).dayStart
            // Fell asleep before midnight: the start belongs to the previous calendar day.
            let startDay = startMin > endMin ? wakeDay.addingDays(-1) : wakeDay
            out.append(SleepNight(start: startDay.addingTimeInterval(Double(startMin) * 60), segments: segments))
        }
        return out
    }

    /// Hourly SpO2: day byte, then 24 (min, max) pairs. Returns epoch -> max %.
    static func parseSpO2(_ body: [UInt8], day: Int) -> [Int: Int] {
        guard body.count >= 3 else { return [:] }
        let pairs = Array(body.dropFirst())
        let base = Date().addingDays(-day).dayStart
        var out: [Int: Int] = [:]
        for h in 0..<min(24, pairs.count / 2) where pairs[2 * h + 1] > 0 {
            out[epoch(base.addingTimeInterval(Double(h) * 3600))] = Int(pairs[2 * h + 1])
        }
        return out
    }
}
