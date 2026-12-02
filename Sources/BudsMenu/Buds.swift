import Foundation
import IOBluetooth
import Observation

/// Transport and observable state for one pair of earbuds.
///
/// Everything here runs on the main thread: IOBluetooth delivers RFCOMM callbacks on the
/// main run loop, and the only blocking calls (`openConnection`, `closeConnection`, the SDP
/// lookup) are pushed to a background queue and hop back.
@Observable
final class Buds: NSObject, IOBluetoothRFCOMMChannelDelegate {

    static let controlServiceUUID: [UInt8] = [
        0x00, 0x00, 0x07, 0x9A, 0xD1, 0x02, 0x11, 0xE1,
        0x9B, 0x23, 0x00, 0x02, 0x5B, 0x00, 0xA5, 0xA5,
    ]

    // MARK: Published state

    var name = "Earbuds"
    var isPaired = false
    var isLinkUp = false            // baseband / audio link
    var isReady = false             // control channel open and handshake answered
    var isBusy = false
    var status: String?

    var battery: [Side: Int] = [:]
    var charging: Set<Side> = []
    var placement: [Side: Placement] = [:]

    var noiseMode: NoiseMode?
    var ancLevel: ANCLevel = .smart
    /// The level Smart has currently settled on, when the buds report it.
    var smartEffectiveLevel: ANCLevel?

    var eq: EQPreset?
    var features: [Feature: Bool] = [:]
    var touch: [TouchRule] = []
    var firmware: String?
    var codec: String?
    var linkedDevices: [LinkedDevice] = []
    var isFinding = false

    /// Lowest earbud battery, for the menu bar.
    var summaryBattery: Int? {
        [battery[.left], battery[.right]].compactMap { $0 }.min()
    }

    var bothInEar: Bool {
        placement[.left] == .inEar && placement[.right] == .inEar
    }

    // MARK: Private

    @ObservationIgnored private var device: IOBluetoothDevice?
    @ObservationIgnored private var channel: IOBluetoothRFCOMMChannel?
    @ObservationIgnored private var isOpening = false
    @ObservationIgnored private var rx: [UInt8] = []
    @ObservationIgnored private var queue: [[UInt8]] = []
    @ObservationIgnored private var awaiting: (cmd: UInt8, type: UInt8)?
    @ObservationIgnored private var awaitTimer: Timer?
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var batteryTimer: Timer?
    @ObservationIgnored private var connectNote: IOBluetoothUserNotification?
    @ObservationIgnored private var disconnectNote: IOBluetoothUserNotification?
    @ObservationIgnored private var lastFrameAt = Date.distantPast
    /// Sticky user intent: after "Disconnect" we don't auto-reattach until "Connect".
    @ObservationIgnored private var userDisconnected = false
    /// When the current channel open started, for the watchdog in `tick()`.
    @ObservationIgnored private var openStartedAt = Date.distantPast
    /// Don't reopen before this: an RFCOMM close needs a moment to finish on the air,
    /// and reopening at once tends to hang the same way the last attempt did.
    @ObservationIgnored private var reopenNotBefore = Date.distantPast
    /// Bumped on every close, so a late SDP callback from an abandoned attempt is ignored.
    @ObservationIgnored private var openGeneration = 0
    /// Device address whose SDP query has completed in this process.
    @ObservationIgnored private var sdpDoneFor: String?
    /// Consecutive attempts that never became ready; drives the backoff.
    @ObservationIgnored private var failedOpens = 0

    /// Exponential backoff for reopen attempts: 2, 4, 8, 16, 32, then every 60 s.
    private func nextBackoff() -> TimeInterval {
        failedOpens += 1
        let delay = min(pow(2, Double(failedOpens)), 60)
        if trace { log("backoff: retry in \(Int(delay))s (attempt \(failedOpens))") }
        return delay
    }

    /// Sample state for README screenshots; no Bluetooth is touched.
    init(sample connected: Bool) {
        super.init()
        name = "realme Buds Air7"
        isPaired = true
        guard connected else { return }
        isLinkUp = true; isReady = true
        battery = [.left: 90, .right: 90, .enclosure: 60]
        charging = [.enclosure]
        placement = [.left: .inEar, .right: .inEar]
        noiseMode = .anc; ancLevel = .smart; smartEffectiveLevel = .moderate
        eq = .clearBass
        features = [.gameMode: false, .spatialAudio: true, .inEarDetection: true, .dualConnection: true]
        touch = [
            TouchRule(side: 1, type: 1, gesture: 2, action: 1), TouchRule(side: 2, type: 1, gesture: 2, action: 1),
            TouchRule(side: 1, type: 1, gesture: 3, action: 6), TouchRule(side: 2, type: 1, gesture: 3, action: 6),
            TouchRule(side: 1, type: 1, gesture: 4, action: 8), TouchRule(side: 2, type: 1, gesture: 4, action: 8),
        ]
        firmware = "1.1.0.66"
        codec = "AAC"
        linkedDevices = [
            LinkedDevice(address: [1, 2, 3, 4, 5, 6], name: "MacBook Pro", state: 2, flags: 1),
            LinkedDevice(address: [6, 5, 4, 3, 2, 1], name: "iPhone", state: 2, flags: 0),
        ]
    }

    override init() {
        super.init()
        connectNote = IOBluetoothDevice.register(
            forConnectNotifications: self, selector: #selector(deviceDidConnect(_:device:)))
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.tick()
        }
        pollTimer?.tolerance = 1
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self, self.isReady else { return }
            self.enqueue(OPO.get(.battery))
            self.enqueue(OPO.get(.wear))
        }
        tick()
    }

    // MARK: - Discovery and link

    private static func findDevice() -> IOBluetoothDevice? {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        if let forced = ProcessInfo.processInfo.environment["BUDSMENU_ADDRESS"],
           let d = paired.first(where: { $0.addressString?.lowercased() == forced.lowercased() }) {
            return d
        }
        let uuid = IOBluetoothSDPUUID(bytes: controlServiceUUID, length: 16)
        let speaking = paired.filter { $0.getServiceRecord(for: uuid) != nil }
        // Prefer one that is connected right now, then anything named realme.
        return speaking.first(where: { $0.isConnected() })
            ?? speaking.first(where: { ($0.name ?? "").lowercased().contains("realme") })
            ?? speaking.first
            ?? paired.first(where: { ($0.name ?? "").lowercased().contains("realme buds") })
    }

    private func tick() {
        if device == nil || !(device!.isConnected()) {
            // Re-discover in case another matching device is the one that is up now.
            if let found = Self.findDevice() { device = found }
        }
        isPaired = device != nil
        if let n = device?.name, !n.isEmpty { name = n }

        // Watchdog. Right after the buds connect they are still booting: the channel open
        // may never complete, or the hello may be ignored. Without this the app waited
        // forever on "Opening control channel…".
        if channel != nil || isOpening {
            let deviceUp = device?.isConnected() ?? false
            if !isReady, Date().timeIntervalSince(openStartedAt) > 8 {
                if trace { log("watchdog: channel not ready after 8s, retrying") }
                // A stuck attempt may come from stale SDP state: query afresh once.
                if failedOpens == 1 { sdpDoneFor = nil }
                closeControlChannel(cooldown: nextBackoff())
            } else if !deviceUp, Date().timeIntervalSince(lastFrameAt) > 45 {
                // The link went away without a disconnect notification, and pings went
                // unanswered. (`isConnected()` alone lags and under-reports, so it is never
                // trusted on its own to tear down a channel.)
                if trace { log("watchdog: link gone, closing channel") }
                closeControlChannel()
            } else if !deviceUp, isReady, Date().timeIntervalSince(lastFrameAt) > 20 {
                enqueue(OPO.get(.battery))   // ping: any answer keeps the channel
            } else if !isReady, !isOpening, channel != nil {
                enqueue(OPO.get(.hello))   // the first hello may have been dropped
            }
        }

        // Only forgive past failures once the channel has stayed up for a minute, so a
        // channel that opens and then gets dropped again keeps backing off.
        if isReady, failedOpens > 0, Date().timeIntervalSince(openStartedAt) > 60 { failedOpens = 0 }

        let streamLive = Date().timeIntervalSince(lastFrameAt) < 20
        let up = (device?.isConnected() ?? false) || channel != nil || streamLive
        if up != isLinkUp { isLinkUp = up }

        if up, !userDisconnected {
            if disconnectNote == nil, let device {
                disconnectNote = device.register(
                    forDisconnectNotification: self, selector: #selector(deviceDidDisconnect(_:device:)))
            }
            openControlChannel()
        } else if !up {
            resetDeviceState()
        }
    }

    @objc private func deviceDidConnect(_ note: IOBluetoothUserNotification, device connected: IOBluetoothDevice) {
        let uuid = IOBluetoothSDPUUID(bytes: Self.controlServiceUUID, length: 16)
        let matches = connected.addressString == device?.addressString
            || connected.getServiceRecord(for: uuid) != nil
        guard matches else { return }
        device = connected
        userDisconnected = false
        failedOpens = 0
        reopenNotBefore = .distantPast
        disconnectNote?.unregister()
        disconnectNote = nil
        // Give the audio profiles a moment before opening our channel.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.tick() }
    }

    @objc private func deviceDidDisconnect(_ note: IOBluetoothUserNotification, device gone: IOBluetoothDevice) {
        guard gone.addressString == device?.addressString else { return }
        disconnectNote = nil
        closeControlChannel()
        lastFrameAt = .distantPast
        isLinkUp = false
        resetDeviceState()
    }

    func connect() {
        guard !isBusy else { return }
        if device == nil { device = Self.findDevice() }
        guard let device else { status = "No paired realme earbuds found"; return }
        userDisconnected = false
        failedOpens = 0
        reopenNotBefore = .distantPast
        isBusy = true
        status = "Connecting…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = device.openConnection()
            DispatchQueue.main.async {
                self.isBusy = false
                if result == kIOReturnSuccess {
                    self.status = nil
                    self.tick()
                } else {
                    self.status = "Couldn't connect — open the case near the Mac"
                }
            }
        }
    }

    func disconnect() {
        guard !isBusy, let device else { return }
        userDisconnected = true
        isBusy = true
        closeControlChannel()
        lastFrameAt = .distantPast
        DispatchQueue.global(qos: .userInitiated).async {
            _ = device.closeConnection()
            DispatchQueue.main.async {
                self.isBusy = false
                self.isLinkUp = false
                self.resetDeviceState()
            }
        }
    }

    private func resetDeviceState() {
        isReady = false
        battery = [:]; charging = []; placement = [:]
        noiseMode = nil; smartEffectiveLevel = nil
        eq = nil; features = [:]; touch = []; linkedDevices = []
        isFinding = false
    }

    // MARK: - Control channel

    private func openControlChannel() {
        guard channel == nil, !isOpening, let device, Date() >= reopenNotBefore else { return }
        isOpening = true
        openStartedAt = Date()
        // The channel open never completes unless SDP has run in this process, and it
        // can stall if it races the query, so wait for the query to finish first.
        if sdpDoneFor != device.addressString, device.performSDPQuery(self) == kIOReturnSuccess {
            if trace { log("SDP query started") }
            return   // continues in sdpQueryComplete
        }
        openRFCOMM(on: device)
    }

    @objc func sdpQueryComplete(_ queried: IOBluetoothDevice!, status: IOReturn) {
        if trace { log("SDP query complete: \(status)") }
        guard let device, queried?.addressString == device.addressString else { return }
        if status == kIOReturnSuccess { sdpDoneFor = device.addressString }
        // Only continue if this is still the attempt that asked (not closed meanwhile).
        guard isOpening, channel == nil else { return }
        openRFCOMM(on: device)
    }

    private func openRFCOMM(on device: IOBluetoothDevice) {
        let generation = openGeneration
        let uuid = IOBluetoothSDPUUID(bytes: Self.controlServiceUUID, length: 16)
        var channelID: BluetoothRFCOMMChannelID = 0
        guard device.getServiceRecord(for: uuid)?.getRFCOMMChannelID(&channelID) == kIOReturnSuccess else {
            isOpening = false
            reopenNotBefore = Date().addingTimeInterval(3)
            status = "These earbuds don't expose the control service"
            return
        }
        var opened: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&opened, withChannelID: channelID, delegate: self)
        if trace { log("RFCOMM open on \(channelID) → \(result)") }
        guard generation == openGeneration else {
            // Closed while opening (only possible if the delegate fired synchronously).
            opened?.setDelegate(nil); opened?.close(); return
        }
        if result == kIOReturnSuccess {
            channel = opened
        } else {
            opened?.setDelegate(nil); opened?.close()
            isOpening = false
            reopenNotBefore = Date().addingTimeInterval(nextBackoff())
            status = "Control channel busy — quit other earbud apps"
        }
    }

    private func closeControlChannel(cooldown: TimeInterval = 1.5) {
        openGeneration += 1
        reopenNotBefore = Date().addingTimeInterval(cooldown)
        channel?.setDelegate(nil)
        channel?.close()
        channel = nil
        isOpening = false
        isReady = false
        rx.removeAll()
        queue.removeAll()
        awaiting = nil
        awaitTimer?.invalidate()
    }

    func rfcommChannelOpenComplete(_ ch: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        if trace { log("RFCOMM open complete: \(error)") }
        // Ignore callbacks from a channel we already abandoned.
        guard ch === channel || (channel == nil && isOpening) else { return }
        if channel == nil { channel = ch }
        isOpening = false
        guard error == kIOReturnSuccess else {
            closeControlChannel(cooldown: nextBackoff())
            status = "Control channel busy — quit other earbud apps"
            return
        }
        status = nil
        openStartedAt = Date()   // give the handshake its own 8s from here
        lastFrameAt = Date()
        enqueue(OPO.get(.hello))
        // Ask for every push family the app understands.
        enqueue(OPO.frame(cmd: 0x05, type: .notification, payload: [0x09, 0x01, 0x02, 0x03, 0x05, 0x06]))
        refreshAll()
    }

    func refreshAll() {
        enqueue(OPO.get(.battery))
        enqueue(OPO.get(.wear))
        enqueue(OPO.get(.anc, [0x01, 0x01]))
        enqueue(OPO.get(.anc, [0x04, 0x01]))
        enqueue(OPO.get(.eq))
        enqueue(OPO.get(.features, [UInt8(Feature.allCases.count)] + Feature.allCases.map(\.rawValue)))
        enqueue(OPO.get(.touch))
        enqueue(OPO.get(.firmware))
        enqueue(OPO.get(.codec))
        enqueue(OPO.get(.linkedDevices))
        // The codec getter is sometimes dropped right after the handshake; ask again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            if self.codec == nil, self.isReady { self.enqueue(OPO.get(.codec)) }
        }
    }

    func rfcommChannelData(_ ch: IOBluetoothRFCOMMChannel!, data ptr: UnsafeMutableRawPointer!, length n: Int) {
        guard let ptr, n > 0, ch === channel else { return }
        rx += Array(UnsafeBufferPointer(start: ptr.assumingMemoryBound(to: UInt8.self), count: n))
        // A misbehaving peer must not grow memory without bound.
        if rx.count > 64 * 1024 { rx.removeAll() }
        lastFrameAt = Date()
        if !isLinkUp { isLinkUp = true }
        for frame in OPO.drain(&rx) { handle(frame) }
    }

    func rfcommChannelClosed(_ ch: IOBluetoothRFCOMMChannel!) {
        guard ch === channel else { return }
        if trace { log("RFCOMM closed by peer") }
        openGeneration += 1
        // With two hosts connected the buds (or the phone's app) may take the control
        // channel back. Reopening right away fights over it and can make the buds drop a
        // link, so back off unless the channel had been stable for a while.
        let stable = isReady && Date().timeIntervalSince(openStartedAt) > 60
        if stable { failedOpens = 0 }
        reopenNotBefore = Date().addingTimeInterval(stable ? 3 : nextBackoff())
        awaitTimer?.invalidate()
        rx.removeAll()
        channel = nil
        isOpening = false
        isReady = false
        awaiting = nil
        queue.removeAll()
    }

    // MARK: - Command queue
    //
    // One request in flight at a time; the next goes when its reply arrives or after a
    // short timeout. The firmware drops requests that arrive back-to-back.

    private func enqueue(_ packet: [UInt8]) {
        queue.append(packet)
        pump()
    }

    private func pump() {
        guard awaiting == nil, !queue.isEmpty, let channel else { return }
        var packet = queue.removeFirst()
        // Skip sync + varint length + two reserved bytes to reach cmd/type.
        var h = 1
        while packet[h] & 0x80 != 0 { h += 1 }
        h += 3
        let cmd = packet[h], type = packet[h + 1]
        awaiting = (cmd, type | 0x80)
        let result = channel.writeSync(&packet, length: UInt16(packet.count))
        if trace { log("TX \(OPO.hex(packet)) → \(result)") }
        awaitTimer?.invalidate()
        awaitTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
            self?.awaiting = nil
            self?.pump()
        }
    }

    private func replyArrived(_ frame: Frame) {
        if let a = awaiting, a.cmd == frame.cmd, a.type == frame.type {
            awaiting = nil
            awaitTimer?.invalidate()
            // Leave a small gap; the buds also push a status frame after most sets.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.pump() }
        }
    }

    // MARK: - Commands

    func setNoise(_ mode: NoiseMode) {
        let value: UInt8
        switch mode {
        case .off: value = NoiseValue.off
        case .transparency: value = NoiseValue.transparency
        case .anc: value = ancLevel.rawValue
        }
        noiseMode = mode   // optimistic; the push that follows confirms it
        enqueue(OPO.set(.anc, [0x01, 0x01, value]))
        enqueue(OPO.get(.anc, [0x01, 0x01]))
    }

    func setANCLevel(_ level: ANCLevel) {
        ancLevel = level
        noiseMode = .anc
        enqueue(OPO.set(.anc, [0x01, 0x01, level.rawValue]))
        enqueue(OPO.get(.anc, [0x01, 0x01]))
    }

    func setEQ(_ preset: EQPreset) {
        eq = preset
        enqueue(OPO.set(.eq, [preset.rawValue]))
        enqueue(OPO.get(.eq))
    }

    func setFeature(_ feature: Feature, _ on: Bool) {
        features[feature] = on
        enqueue(OPO.set(.feature, [feature.rawValue, on ? 1 : 0]))
        enqueue(OPO.get(.features, [0x01, feature.rawValue]))
    }

    func action(side: Side, gesture: Gesture) -> TouchAction? {
        touch.first { $0.side == side.rawValue && $0.type == 0x01 && $0.gesture == gesture.rawValue }
            .flatMap { TouchAction(rawValue: $0.action) }
    }

    func setTouch(side: Side, gesture: Gesture, action: TouchAction) {
        if let i = touch.firstIndex(where: { $0.side == side.rawValue && $0.type == 0x01 && $0.gesture == gesture.rawValue }) {
            touch[i].action = action.rawValue
        } else {
            touch.append(TouchRule(side: side.rawValue, type: 0x01, gesture: gesture.rawValue, action: action.rawValue))
        }
        enqueue(OPO.set(.touch, [0x01, side.rawValue, 0x01, gesture.rawValue, action.rawValue]))
        enqueue(OPO.get(.touch))
    }

    @ObservationIgnored private var findTimer: Timer?

    func find(_ start: Bool) {
        isFinding = start
        findTimer?.invalidate()
        enqueue(OPO.set(.find, [start ? 0x01 : 0x00]))
        if start {
            // Don't leave the tone ringing if the panel is closed and forgotten.
            findTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
                guard let self, self.isFinding else { return }
                self.find(false)
            }
        }
    }

    /// Ask the buds to connect (true) or drop (false) one of their other paired hosts.
    func setLinked(_ device: LinkedDevice, connected: Bool) {
        enqueue(OPO.set(.linkedDevice, [0x01] + device.address + [connected ? 0x01 : 0x00]))
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { self.enqueue(OPO.get(.linkedDevices)) }
    }

    // MARK: - Decoding

    private func handle(_ f: Frame) {
        if trace { log("RX cmd=\(String(format: "%02x", f.cmd)) type=\(String(format: "%02x", f.type)) [\(OPO.hex(f.payload))]") }
        replyArrived(f)
        // Any answer means the channel is working, even if the hello reply was lost.
        if !isReady, f.type == MessageType.reply.rawValue || f.type == MessageType.notification.rawValue {
            isReady = true
        }
        if isReady { status = nil }

        switch (f.type, f.cmd) {
        case (MessageType.reply.rawValue, Getter.hello.rawValue):
            isReady = true
        case (MessageType.reply.rawValue, Getter.battery.rawValue):
            if let b = f.body { applyBattery(b) }
        case (MessageType.reply.rawValue, Getter.wear.rawValue):
            if let b = f.body { applyWear(b) }
        case (MessageType.reply.rawValue, Getter.anc.rawValue):
            if let b = f.body { applyANC(b) }
        case (MessageType.reply.rawValue, Getter.eq.rawValue):
            if let v = f.body?.first { eq = EQPreset(rawValue: v) }
        case (MessageType.reply.rawValue, Getter.features.rawValue):
            if let b = f.body {
                for (id, v) in OPO.pairs(b) {
                    if let feat = Feature(rawValue: id) { features[feat] = v == 1 }
                }
            }
        case (MessageType.reply.rawValue, Getter.touch.rawValue):
            if let b = f.body { applyTouch(b) }
        case (MessageType.reply.rawValue, Getter.firmware.rawValue):
            if let b = f.body { applyFirmware(b) }
        case (MessageType.reply.rawValue, Getter.codec.rawValue):
            if let id = f.body?.first { codec = Self.codecName(id) }
        case (MessageType.reply.rawValue, Getter.linkedDevices.rawValue):
            if let b = f.body, let list = Self.parseLinked(b) { linkedDevices = list }

        case (MessageType.notification.rawValue, 0x04):
            // Status push: payload[0] is the topic, the rest is the getter body.
            guard let topic = f.payload.first else { return }
            let body = Array(f.payload.dropFirst())
            switch topic {
            case 0x01: applyBattery(body)
            case 0x02: applyWear(body)
            case 0x03: applyANC(body)
            case 0x05: enqueue(OPO.get(.features, [0x01, Feature.gameMode.rawValue]))
            case 0x06: if let list = Self.parseLinked(body) { linkedDevices = list }
            default: break
            }
        case (MessageType.push.rawValue, 0x04):
            // EQ changed elsewhere (phone, other host).
            if let v = f.payload.first { eq = EQPreset(rawValue: v) }
        case (MessageType.setAck.rawValue, Setter.find.rawValue):
            if f.payload.first != 0x00 { isFinding = false }
        default:
            break
        }
    }

    private func applyBattery(_ body: [UInt8]) {
        for (id, raw) in OPO.pairs(body) {
            guard let side = Side(rawValue: id) else { continue }
            let pct = Int(raw & 0x7f)
            battery[side] = pct == 0 ? nil : pct
            if raw & 0x80 != 0 { charging.insert(side) } else { charging.remove(side) }
        }
    }

    private func applyWear(_ body: [UInt8]) {
        for (id, v) in OPO.pairs(body) {
            guard let side = Side(rawValue: id), side != .enclosure else { continue }
            placement[side] = Placement(rawValue: v)
            // A bud in the case drops out of battery reports rather than reading 0.
        }
    }

    /// `[type][count][value]` — type 01 is the mode, 04 the level Smart picked.
    private func applyANC(_ body: [UInt8]) {
        guard body.count >= 3 else { return }
        let type = body[0], value = body[2]
        switch type {
        case 0x01:
            guard let (mode, level) = NoiseValue.decode(value) else { return }
            noiseMode = mode
            if let level { ancLevel = level }
            if level != .smart { smartEffectiveLevel = nil }
        case 0x04:
            smartEffectiveLevel = ANCLevel(rawValue: value)
        default:
            break
        }
    }

    private func applyTouch(_ body: [UInt8]) {
        guard let count = body.first else { return }
        var rules: [TouchRule] = []
        var i = 1
        for _ in 0..<Int(count) {
            guard i + 3 < body.count else { break }
            rules.append(TouchRule(side: body[i], type: body[i + 1], gesture: body[i + 2], action: body[i + 3]))
            i += 4
        }
        touch = rules
    }

    /// ASCII triples `side,component,version,…`; component 2 is the main firmware.
    private func applyFirmware(_ body: [UInt8]) {
        let text = String(decoding: body.dropFirst(), as: UTF8.self)
        let parts = text.split(separator: ",").map(String.init)
        var versions: [String] = []
        var i = 0
        while i + 2 < parts.count {
            if parts[i + 1] == "2", parts[i].count == 1, ["1", "2"].contains(parts[i]) { versions.append(parts[i + 2]) }
            i += 3
        }
        let unique = Array(Set(versions)).sorted()
        firmware = unique.isEmpty ? nil : unique.joined(separator: " / ")
    }

    private static func codecName(_ id: UInt8) -> String? {
        switch id {
        case 1: return "SBC"
        case 2: return "AAC"
        case 3: return "LDAC"
        case 4: return "aptX"
        case 5: return "aptX HD"
        case 6: return "aptX Adaptive"
        case 7, 8: return "LHDC"
        default: return nil
        }
    }

    /// `[count]` then `[addr 6][len][state][flags][nameLen][name]`, striding by `len`.
    static func parseLinked(_ body: [UInt8]) -> [LinkedDevice]? {
        guard let count = body.first else { return nil }
        var out: [LinkedDevice] = []
        var i = 1
        for _ in 0..<Int(count) {
            guard i + 10 <= body.count else { return nil }
            let addr = Array(body[i..<(i + 6)])
            let len = Int(body[i + 6])
            let state = body[i + 7], flags = body[i + 8]
            let nameLen = Int(body[i + 9])
            guard len == nameLen + 3, i + 10 + nameLen <= body.count else { return nil }
            var nameBytes = Array(body[(i + 10)..<(i + 10 + nameLen)])
            while nameBytes.last == 0 { nameBytes.removeLast() }
            if addr != [0, 0, 0, 0, 0, 0] {
                out.append(LinkedDevice(address: addr, name: String(decoding: nameBytes, as: UTF8.self),
                                        state: state, flags: flags))
            }
            i += 7 + len
        }
        return out
    }

    // MARK: - Debug

    @ObservationIgnored private let trace = ProcessInfo.processInfo.environment["BUDSMENU_TRACE"] != nil

    private func log(_ s: String) {
        FileHandle.standardError.write(Data("[\(Date().formatted(.dateTime.hour().minute().second()))] \(s)\n".utf8))
    }
}
