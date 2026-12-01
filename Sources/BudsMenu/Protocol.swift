import Foundation

// OPOv1 — the control protocol realme / OPPO / OnePlus earbuds speak over the
// `oppointeraction` RFCOMM service (SDP UUID 0000079A-D102-11E1-9B23-00025B00A5A5).
//
//     aa <len:varint> 00 00 <cmd> <type> <seq> <payloadLen:u16le> <payload…>
//
// `len` counts every byte after itself. No checksum. A reply echoes `seq` and sets the
// high bit on the type (request 01 → reply 81, set 04 → ack 84). Byte 0 of a reply
// payload is a status: 00 ok, 01 declined.
//
// Values below were confirmed against a realme Buds Air7 (fw 1.1.0.66) by probing the
// getters, and cross-checked with realmeLink 5.9.8 (EQ ids), Gadgetbridge's OPPO driver
// (setter ids) and the Realme-TWS-Mac-Controller / OnePlusBuds4Mac projects.

enum MessageType: UInt8 {
    case request = 0x01
    case notification = 0x02
    case set = 0x04
    case push = 0x05
    case reply = 0x81
    case setAck = 0x84
}

/// Getter ids (message type 0x01).
enum Getter: UInt8 {
    case hello = 0x00
    case firmware = 0x05
    case battery = 0x06
    case touch = 0x08
    case wear = 0x09
    case anc = 0x0c
    case features = 0x0d
    case eq = 0x0f
    case linkedDevices = 0x12
    case codec = 0x14
}

/// Setter ids (message type 0x04) — a different namespace from the getters.
enum Setter: UInt8 {
    case find = 0x00
    case touch = 0x01
    case feature = 0x03
    case anc = 0x04
    case eq = 0x06
    case linkedDevice = 0x0b
}

// MARK: - Domain values

enum NoiseMode: String, CaseIterable, Identifiable {
    case anc, transparency, off
    var id: String { rawValue }
    var label: String {
        switch self {
        case .anc: return "Noise Cancel"
        case .transparency: return "Transparency"
        case .off: return "Off"
        }
    }
    var symbol: String {
        switch self {
        case .anc: return "waveform.slash"
        case .transparency: return "ear"
        case .off: return "circle.slash"
        }
    }
}

/// realmeLink's four noise-cancellation strengths. The strength *is* the mode byte.
enum ANCLevel: UInt8, CaseIterable, Identifiable {
    case smart = 0x20
    case max = 0x08
    case moderate = 0x10
    case mild = 0x04
    var id: UInt8 { rawValue }
    var label: String {
        switch self {
        case .smart: return "Smart"
        case .max: return "Max"
        case .moderate: return "Moderate"
        case .mild: return "Mild"
        }
    }
}

enum NoiseValue {
    static let off: UInt8 = 0x01
    static let transparency: UInt8 = 0x02

    static func decode(_ v: UInt8) -> (NoiseMode, ANCLevel?)? {
        switch v {
        case off: return (.off, nil)
        case transparency: return (.transparency, nil)
        default:
            if let level = ANCLevel(rawValue: v) { return (.anc, level) }
            return nil
        }
    }
}

/// Sound effect presets. Ids from realmeLink's own table:
/// ITEM_PURE_RAW → 0, ITEM_BASS_FAT → 1, ITEM_PURE_VOICE → 2, ITEM_BASS_PURE → 3.
enum EQPreset: UInt8, CaseIterable, Identifiable {
    case balanced = 0
    case bassBoost = 1
    case clearVocals = 2
    case clearBass = 3
    var id: UInt8 { rawValue }
    var label: String {
        switch self {
        case .balanced: return "Balanced"
        case .bassBoost: return "Bass Boost"
        case .clearVocals: return "Clear Vocals"
        case .clearBass: return "Clear Bass"
        }
    }
    var symbol: String {
        switch self {
        case .balanced: return "slider.horizontal.3"
        case .bassBoost: return "speaker.wave.3.fill"
        case .clearVocals: return "person.wave.2"
        case .clearBass: return "waveform"
        }
    }
}

/// On/off feature switches, read with getter 0x0d and written with setter 0x03.
enum Feature: UInt8, CaseIterable, Identifiable {
    case gameMode = 0x06
    case spatialAudio = 0x1b
    case inEarDetection = 0x04
    case dualConnection = 0x11
    var id: UInt8 { rawValue }
    var label: String {
        switch self {
        case .gameMode: return "Game mode"
        case .spatialAudio: return "Spatial audio"
        case .inEarDetection: return "In-ear detection"
        case .dualConnection: return "Dual connection"
        }
    }
    var detail: String {
        switch self {
        case .gameMode: return "Low-latency audio"
        case .spatialAudio: return "3D sound effect"
        case .inEarDetection: return "Pause when a bud is removed"
        case .dualConnection: return "Stay connected to two devices"
        }
    }
    var symbol: String {
        switch self {
        case .gameMode: return "gamecontroller"
        case .spatialAudio: return "dot.radiowaves.left.and.right"
        case .inEarDetection: return "ear.badge.checkmark"
        case .dualConnection: return "laptopcomputer.and.iphone"
        }
    }
}

enum Side: UInt8 { case left = 0x01, right = 0x02, enclosure = 0x03 }

enum Placement: UInt8 {
    case inCase = 0x00
    case outOfEar = 0x01
    case inEar = 0x03
    var label: String {
        switch self {
        case .inCase: return "In case"
        case .outOfEar: return "Out"
        case .inEar: return "In ear"
        }
    }
}

enum Gesture: UInt8, CaseIterable, Identifiable {
    case doubleTap = 0x02
    case tripleTap = 0x03
    case hold = 0x04
    var id: UInt8 { rawValue }
    var label: String {
        switch self {
        case .doubleTap: return "Double tap"
        case .tripleTap: return "Triple tap"
        case .hold: return "Touch & hold"
        }
    }
    /// What realmeLink offers for each gesture on the Air7 (AudionConfiguration.json).
    var actions: [TouchAction] {
        switch self {
        case .doubleTap: return [.playPause, .next, .voiceAssistant, .none]
        case .tripleTap: return [.previous, .next, .volumeUp, .volumeDown, .voiceAssistant, .gameMode, .none]
        case .hold: return [.noiseControl, .voiceAssistant, .gameMode, .none]
        }
    }
}

enum TouchAction: UInt8, CaseIterable, Identifiable {
    case none = 0x00
    case playPause = 0x01
    case voiceAssistant = 0x04
    case previous = 0x05
    case next = 0x06
    case noiseControl = 0x08
    case volumeUp = 0x0b
    case volumeDown = 0x0c
    case gameMode = 0x11
    var id: UInt8 { rawValue }
    var label: String {
        switch self {
        case .none: return "Off"
        case .playPause: return "Play / pause"
        case .voiceAssistant: return "Voice assistant"
        case .previous: return "Previous track"
        case .next: return "Next track"
        case .noiseControl: return "Noise control"
        case .volumeUp: return "Volume up"
        case .volumeDown: return "Volume down"
        case .gameMode: return "Game mode"
        }
    }
}

struct TouchRule: Equatable {
    var side: UInt8
    var type: UInt8
    var gesture: UInt8
    var action: UInt8
}

struct LinkedDevice: Identifiable, Equatable {
    var address: [UInt8]          // as sent on the wire (little-endian)
    var name: String
    var state: UInt8              // 0 not connected, 1 connecting, 2 connected, 4 disconnecting
    var flags: UInt8
    var id: String { addressString }
    var addressString: String { address.reversed().map { String(format: "%02X", $0) }.joined(separator: ":") }
    var isConnected: Bool { state == 2 }
    var isThisMac: Bool { flags & 0x01 != 0 }
}

// MARK: - Framing

struct Frame {
    var cmd: UInt8
    var type: UInt8
    var seq: UInt8
    var payload: [UInt8]

    /// Payload past the leading status byte, or nil when the device declined.
    var body: [UInt8]? {
        guard payload.first == 0x00 else { return nil }
        return Array(payload.dropFirst())
    }
}

enum OPO {
    private static var sequence: UInt8 = 0

    static func frame(cmd: UInt8, type: MessageType, payload: [UInt8] = []) -> [UInt8] {
        sequence &+= 1
        var out: [UInt8] = [0xaa]
        out += varint(7 + payload.count)
        out += [0x00, 0x00, cmd, type.rawValue, sequence,
                UInt8(payload.count & 0xff), UInt8((payload.count >> 8) & 0xff)]
        out += payload
        return out
    }

    static func get(_ g: Getter, _ payload: [UInt8] = []) -> [UInt8] {
        frame(cmd: g.rawValue, type: .request, payload: payload)
    }

    static func set(_ s: Setter, _ payload: [UInt8]) -> [UInt8] {
        frame(cmd: s.rawValue, type: .set, payload: payload)
    }

    static func varint(_ value: Int) -> [UInt8] {
        var v = value, out: [UInt8] = []
        repeat {
            var b = UInt8(v & 0x7f); v >>= 7
            if v > 0 { b |= 0x80 }
            out.append(b)
        } while v > 0
        return out
    }

    /// Pulls every complete frame out of `buffer`; RFCOMM both splits and coalesces.
    static func drain(_ buffer: inout [UInt8]) -> [Frame] {
        var frames: [Frame] = []
        while true {
            guard let start = buffer.firstIndex(of: 0xaa) else { buffer.removeAll(); break }
            if start > 0 { buffer.removeFirst(start) }
            guard buffer.count >= 2 else { break }

            var length = 0, shift = 0, vlen = 0, complete = false
            for b in buffer.dropFirst().prefix(5) {
                length |= Int(b & 0x7f) << shift; vlen += 1; shift += 7
                if b & 0x80 == 0 { complete = true; break }
            }
            if !complete {
                if buffer.count >= 6 { buffer.removeFirst(); continue }   // poison varint
                break                                                       // short read
            }
            guard length >= 7, length <= 7 + 0xffff else { buffer.removeFirst(); continue }
            let total = 1 + vlen + length
            guard buffer.count >= total else { break }

            let h = 1 + vlen
            let plen = Int(buffer[h + 5]) | Int(buffer[h + 6]) << 8
            if h + 7 + plen == total {
                frames.append(Frame(cmd: buffer[h + 2], type: buffer[h + 3], seq: buffer[h + 4],
                                    payload: Array(buffer[(h + 7)..<total])))
                buffer.removeFirst(total)
            } else {
                buffer.removeFirst()
            }
        }
        return frames
    }

    /// `[count] (id value)*` — the shape battery, wear and feature replies share.
    static func pairs(_ body: [UInt8]) -> [(UInt8, UInt8)] {
        guard let count = body.first else { return [] }
        var out: [(UInt8, UInt8)] = []
        var i = 1
        for _ in 0..<Int(count) {
            guard i + 1 < body.count else { break }
            out.append((body[i], body[i + 1])); i += 2
        }
        return out
    }

    static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }
}
