import SwiftUI
import AppKit
import ServiceManagement

// Fixed geometry: every width below is explicit so values changing (battery, labels,
// selections) can never reflow the columns or resize the popover sideways.
private let panelWidth: CGFloat = 560
private let compactWidth: CGFloat = 300
private let outerPadding: CGFloat = 14
private let gap: CGFloat = 12
private let columnWidth: CGFloat = (panelWidth - outerPadding * 2 - gap) / 2

struct PanelView: View {
    @Bindable var buds: Buds
    @State private var contentHeight: CGFloat = 300
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    // Secondary sections start collapsed; their state survives relaunches.
    @AppStorage("expanded.touch") private var showTouch = false
    @AppStorage("expanded.devices") private var showDevices = false
    @AppStorage("expanded.more") private var showMore = false

    /// Leave room for the menu bar and a margin; anything taller scrolls.
    private var maxScrollHeight: CGFloat {
        let visible = NSScreen.main?.visibleFrame.height ?? 800
        return max(300, visible - 160)
    }

    var body: some View {
        if buds.isReady {
            fullPanel
        } else {
            compactPanel
        }
    }

    // MARK: - Full panel

    private var fullPanel: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, outerPadding)
                .padding(.top, 12)
                .padding(.bottom, 10)

            Divider().opacity(0.5)

            ScrollView(.vertical) {
                VStack(spacing: gap) {
                    batteryCard
                    HStack(alignment: .top, spacing: gap) {
                        noiseCard.frame(width: columnWidth)
                        soundCard.frame(width: columnWidth)
                    }
                    .fixedSize(horizontal: false, vertical: true)   // equal-height cards
                    featuresCard
                    collapsible("Touch controls", symbol: "hand.tap", isExpanded: $showTouch,
                                summary: touchSummary) { touchGrid }
                    collapsible("Connected devices", symbol: "laptopcomputer.and.iphone",
                                isExpanded: $showDevices, summary: devicesSummary) { devicesList }
                    collapsible("More", symbol: "ellipsis.circle", isExpanded: $showMore,
                                summary: buds.firmware.map { "Firmware \($0)" }) { moreContent }
                }
                .padding(outerPadding)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollIndicators(.automatic)
            .frame(height: min(contentHeight, maxScrollHeight))

            Divider().opacity(0.5)

            footer
                .padding(.horizontal, outerPadding)
                .padding(.vertical, 8)
        }
        .frame(width: panelWidth)
    }

    // MARK: - Compact panel

    private var compactPanel: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            Divider().opacity(0.5)

            Group {
                if buds.isLinkUp {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(buds.status ?? "Opening control channel…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 70)
                } else {
                    disconnectedNote
                }
            }
            .padding(14)

            Divider().opacity(0.5)

            HStack {
                loginToggle
                Spacer()
                quitButton
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(width: compactWidth)
    }

    private var disconnectedNote: some View {
        VStack(spacing: 10) {
            Image(systemName: "earbuds.case")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
            Text(buds.isPaired
                 ? "Take the buds out of the case, then connect."
                 : "Pair your realme earbuds in System Settings › Bluetooth first.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if buds.isPaired {
                Button {
                    buds.connect()
                } label: {
                    HStack(spacing: 6) {
                        if buds.isBusy { ProgressView().controlSize(.small) }
                        Text(buds.isBusy ? "Connecting…" : "Connect")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(ProminentButtonStyle())
                .disabled(buds.isBusy)
            }
            if let s = buds.status, !buds.isBusy {
                Text(s).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: buds.isLinkUp
                                         ? [Color.accentColor.opacity(0.9), Color.accentColor.opacity(0.55)]
                                         : [Color.gray.opacity(0.5), Color.gray.opacity(0.3)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "earbuds")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 1) {
                Text(buds.name).font(.headline).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(connectionText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if buds.isReady {
                Button { buds.refreshAll() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(IconButtonStyle())
                .help("Refresh")
            }
            if buds.isPaired {
                Button {
                    buds.isLinkUp ? buds.disconnect() : buds.connect()
                } label: {
                    if buds.isBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "power")
                    }
                }
                .buttonStyle(IconButtonStyle(tint: buds.isLinkUp ? .accentColor : .secondary))
                .help(buds.isLinkUp ? "Disconnect earbuds" : "Connect earbuds")
                .disabled(buds.isBusy)
            }
        }
    }

    private var statusColor: Color {
        if buds.isBusy { return .orange }
        if buds.isReady { return .green }
        if buds.isLinkUp { return .yellow }
        return .secondary
    }

    private var connectionText: String {
        if !buds.isPaired { return "Not paired" }
        if buds.isBusy { return "Working…" }
        if !buds.isLinkUp { return "Disconnected" }
        if let s = buds.status { return s }
        if buds.isReady {
            return ["Connected", buds.codec].compactMap { $0 }.joined(separator: " · ")
        }
        return "Connecting…"
    }

    // MARK: - Battery

    private var batteryCard: some View {
        HStack(spacing: 0) {
            batteryGauge(.left, title: "Left", symbol: "earbuds")
            batteryGauge(.right, title: "Right", symbol: "earbuds")
            batteryGauge(.enclosure, title: "Case", symbol: "earbuds.case")
        }
        .padding(.vertical, 10)
        .cardBackground()
    }

    private func batteryGauge(_ side: Side, title: String, symbol: String) -> some View {
        let pct = buds.battery[side]
        let charging = buds.charging.contains(side)
        let tint = batteryColor(pct, charging: charging)
        var detail = title
        if side != .enclosure, let p = buds.placement[side] { detail += " · \(p.label)" }
        return HStack(spacing: 10) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: CGFloat(pct ?? 0) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.4), value: pct)
                Image(systemName: charging ? "bolt.fill" : symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(charging ? .green : .secondary)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 0) {
                Text(pct.map { "\($0)%" } ?? "—")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
    }

    private func batteryColor(_ pct: Int?, charging: Bool) -> Color {
        guard let pct else { return .secondary }
        if charging { return .green }
        if pct <= 15 { return .red }
        if pct <= 30 { return .orange }
        return .green
    }

    // MARK: - Noise control

    private var noiseCard: some View {
        Card(title: "Noise control", symbol: "waveform") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 5) {
                    ForEach(NoiseMode.allCases) { modeButton($0) }
                }
                SegmentedChips(
                    items: ANCLevel.allCases,
                    selection: buds.noiseMode == .anc ? buds.ancLevel : nil,
                    label: { $0.label },
                    action: { buds.setANCLevel($0) })
                    .opacity(buds.noiseMode == .anc ? 1 : 0.5)
                    .help("Noise cancellation strength")
                // Fixed-height hint line so the card never changes size.
                Text(noiseHint)
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var noiseHint: String {
        if !buds.bothInEar { return "ANC needs both buds in your ears" }
        if buds.noiseMode == .anc, buds.ancLevel == .smart, let eff = buds.smartEffectiveLevel {
            return "Smart is using \(eff.label)"
        }
        return " "
    }

    private func modeButton(_ mode: NoiseMode) -> some View {
        let selected = buds.noiseMode == mode
        return Button { buds.setNoise(mode) } label: {
            VStack(spacing: 4) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .frame(height: 16)
                Text(mode == .anc ? "ANC" : mode.label)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Color.accentColor.gradient)
                                   : AnyShapeStyle(Color.primary.opacity(0.06))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(mode.label)
        .animation(.easeOut(duration: 0.15), value: selected)
    }

    // MARK: - Sound

    private var soundCard: some View {
        Card(title: "Sound effects", symbol: "slider.vertical.3") {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(EQPreset.allCases) { preset in
                    let selected = buds.eq == preset
                    Button { buds.setEQ(preset) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: preset.symbol)
                                .font(.system(size: 11, weight: .medium))
                                .frame(width: 16)
                            Text(preset.label).lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .opacity(selected ? 1 : 0)
                        }
                        .font(.callout)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selected ? AnyShapeStyle(Color.accentColor.gradient)
                                               : AnyShapeStyle(Color.primary.opacity(0.05))))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Features (2×2 tiles)

    private var featuresCard: some View {
        LazyVGrid(columns: [GridItem(.fixed(columnWidth), spacing: gap),
                            GridItem(.fixed(columnWidth))], spacing: 8) {
            ForEach(Feature.allCases) { feature in
                HStack(spacing: 9) {
                    Image(systemName: feature.symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 26, height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.12)))
                    Text(feature.label).font(.callout).lineLimit(1)
                    Spacer(minLength: 4)
                    Toggle("", isOn: Binding(
                        get: { buds.features[feature] ?? false },
                        set: { buds.setFeature(feature, $0) }))
                        .labelsHidden()
                        .toggleStyle(PillSwitchStyle())
                        .disabled(buds.features[feature] == nil)
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .cardBackground()
                .help(feature.detail)
            }
        }
    }

    // MARK: - Touch controls

    private var touchSummary: String? {
        guard let hold = buds.action(side: .left, gesture: .hold),
              let double = buds.action(side: .left, gesture: .doubleTap) else { return nil }
        return "Double: \(double.label) · Hold: \(hold.label)"
    }

    private var touchGrid: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            GridRow {
                Color.clear.frame(width: 110, height: 1)
                Text("Left").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Text("Right").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            ForEach(Gesture.allCases) { gesture in
                GridRow {
                    Text(gesture.label).font(.callout).frame(width: 110, alignment: .leading)
                    touchPicker(.left, gesture)
                    touchPicker(.right, gesture)
                }
            }
        }
    }

    private func touchPicker(_ side: Side, _ gesture: Gesture) -> some View {
        let current = buds.action(side: side, gesture: gesture)
        return Menu {
            ForEach(gesture.actions) { action in
                Button {
                    buds.setTouch(side: side, gesture: gesture, action: action)
                } label: {
                    if action == current {
                        Label(action.label, systemImage: "checkmark")
                    } else {
                        Text(action.label)
                    }
                }
            }
        } label: {
            Text(current?.label ?? "—").lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .font(.caption)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .frame(width: 180, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
    }

    // MARK: - Devices

    private var devicesSummary: String? {
        guard !buds.linkedDevices.isEmpty else { return nil }
        let connected = buds.linkedDevices.filter(\.isConnected).count
        return "\(connected) of \(buds.linkedDevices.count) connected"
    }

    private var devicesList: some View {
        VStack(alignment: .leading, spacing: 7) {
            if buds.linkedDevices.isEmpty {
                Text("No devices reported").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(buds.linkedDevices) { d in
                HStack(spacing: 9) {
                    Image(systemName: deviceSymbol(d))
                        .font(.system(size: 13))
                        .foregroundStyle(d.isConnected ? Color.accentColor : .secondary)
                        .frame(width: 20)
                    Text(d.name.isEmpty ? d.addressString : d.name).font(.callout).lineLimit(1)
                    Text(d.isThisMac ? "This Mac" : (d.isConnected ? "Connected" : "Not connected"))
                        .font(.caption2)
                        .foregroundStyle(d.isConnected ? Color.green : Color.secondary)
                    Spacer(minLength: 4)
                    if !d.isThisMac {
                        Button(d.isConnected ? "Disconnect" : "Connect") {
                            buds.setLinked(d, connected: !d.isConnected)
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private func deviceSymbol(_ d: LinkedDevice) -> String {
        let n = d.name.lowercased()
        if d.isThisMac || n.contains("mac") { return "laptopcomputer" }
        if n.contains("ipad") || n.contains("tab") { return "ipad" }
        if n.contains("phone") || n.contains("realme") || n.contains("galaxy") { return "iphone" }
        return "display"
    }

    // MARK: - More

    private var moreContent: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                infoRow("Firmware", buds.firmware ?? "—")
                infoRow("Codec", buds.codec ?? "—")
            }
            .frame(width: columnWidth - 20)

            Divider().frame(height: 44)

            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.3")
                    .foregroundStyle(buds.isFinding ? .red : .secondary)
                    .symbolEffect(.variableColor.iterative, isActive: buds.isFinding)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Find my buds").font(.callout)
                    Text("Loud tone — take them out").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button(buds.isFinding ? "Stop" : "Play") { buds.find(!buds.isFinding) }
                    .controlSize(.small)
                    .tint(buds.isFinding ? .red : nil)
                    .buttonStyle(.borderedProminent)
                    .frame(width: 56)
            }
        }
    }

    private func infoRow(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).monospacedDigit().textSelection(.enabled).lineLimit(1)
        }
        .font(.callout)
    }

    // MARK: - Collapsible section

    private func collapsible<Content: View>(
        _ title: String, symbol: String, isExpanded: Binding<Bool>, summary: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) { isExpanded.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 18)
                    Text(title).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    if !isExpanded.wrappedValue, let summary {
                        Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded.wrappedValue ? 90 : 0))
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.wrappedValue {
                content()
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .cardBackground()
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Text("Buds Menu").font(.caption).foregroundStyle(.tertiary)
            Spacer()
            loginToggle.padding(.trailing, 8)
            quitButton
        }
    }

    private var quitButton: some View {
        Button("Quit") { NSApp.terminate(nil) }
            .buttonStyle(.borderless)
            .font(.caption)
            .keyboardShortcut("q")
    }

    private var loginToggle: some View {
        Toggle("Open at login", isOn: Binding(
            get: { openAtLogin },
            set: { on in
                do {
                    if on { try SMAppService.mainApp.register() }
                    else { try SMAppService.mainApp.unregister() }
                } catch {}
                openAtLogin = SMAppService.mainApp.status == .enabled
            }))
            .toggleStyle(.checkbox)
            .font(.caption)
    }
}

// MARK: - Building blocks

private struct Card<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(Color.accentColor)
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardBackground()
    }
}

private struct SegmentedChips<Item: Identifiable & Hashable>: View {
    let items: [Item]
    let selection: Item?
    let label: (Item) -> String
    let action: (Item) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let selected = item == selection
                Button { action(item) } label: {
                    Text(label(item))
                        .font(.caption2.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(selected ? Color.accentColor : Color.clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}

/// A switch drawn in SwiftUI so it keeps the accent colour regardless of window state.
private struct PillSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        return Capsule()
            .fill(on ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.18)))
            .frame(width: 34, height: 20)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    .padding(2)
            }
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.15), value: on)
            .contentShape(Capsule())
            .onTapGesture { configuration.isOn.toggle() }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(on ? "On" : "Off")
    }
}

private struct ProminentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.accentColor.gradient)
                    .opacity(configuration.isPressed ? 0.8 : (isEnabled ? 1 : 0.5)))
    }
}

private struct IconButtonStyle: ButtonStyle {
    var tint: Color = .secondary
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 28, height: 28)
            .background(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.07)))
    }
}

private extension View {
    func cardBackground() -> some View {
        background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)))
    }
}
