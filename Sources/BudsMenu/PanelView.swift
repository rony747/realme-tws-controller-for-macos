import SwiftUI
import AppKit
import ServiceManagement

private let panelWidth: CGFloat = 640
private let compactWidth: CGFloat = 300
private let columnSpacing: CGFloat = 14

struct PanelView: View {
    @Bindable var buds: Buds
    @State private var contentHeight: CGFloat = 400
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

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

    /// Everything, shown once the control channel is up.
    private var fullPanel: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 12)

            Divider().opacity(0.5)

            ScrollView(.vertical) {
                content
                    .padding(18)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollIndicators(.automatic)
            .frame(height: min(contentHeight, maxScrollHeight))

            Divider().opacity(0.5)

            footer
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
        }
        .frame(width: panelWidth)
    }

    /// Small panel while the buds are disconnected or still connecting.
    private var compactPanel: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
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
            .padding(16)

            Divider().opacity(0.5)

            compactFooter
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
        }
        .frame(width: compactWidth)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if !buds.isLinkUp {
            disconnectedNote
        } else if !buds.isReady {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(buds.status ?? "Opening control channel…")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            VStack(spacing: columnSpacing) {
                batteryCard
                HStack(alignment: .top, spacing: columnSpacing) {
                    VStack(spacing: columnSpacing) {
                        noiseCard
                        soundCard
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: columnSpacing) {
                        featuresCard
                        touchCard
                    }
                    .frame(maxWidth: .infinity)
                }
                HStack(alignment: .top, spacing: columnSpacing) {
                    devicesCard.frame(maxWidth: .infinity)
                    moreCard.frame(maxWidth: .infinity)
                }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: buds.isLinkUp
                                         ? [Color.accentColor.opacity(0.9), Color.accentColor.opacity(0.55)]
                                         : [Color.gray.opacity(0.5), Color.gray.opacity(0.3)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "earbuds")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(buds.name).font(.title3.weight(.semibold))
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(connectionText).font(.caption).foregroundStyle(.secondary)
                }
            }

            Spacer()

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
            var parts = ["Connected"]
            if let c = buds.codec { parts.append(c) }
            return parts.joined(separator: " · ")
        }
        return "Connecting…"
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
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(buds.isBusy)
            }
            if let s = buds.status, !buds.isBusy {
                Text(s).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Battery

    private var batteryCard: some View {
        HStack(spacing: 0) {
            batteryGauge(.left, title: "Left", symbol: "earbuds")
            batteryGauge(.right, title: "Right", symbol: "earbuds")
            batteryGauge(.enclosure, title: "Case", symbol: "earbuds.case")
        }
        .padding(.vertical, 14)
        .cardBackground()
    }

    private func batteryGauge(_ side: Side, title: String, symbol: String) -> some View {
        let pct = buds.battery[side]
        let charging = buds.charging.contains(side)
        let tint = batteryColor(pct, charging: charging)
        return HStack(spacing: 12) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: CGFloat(pct ?? 0) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.4), value: pct)
                Image(systemName: charging ? "bolt.fill" : symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(charging ? .green : .secondary)
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 1) {
                Text(pct.map { "\($0)%" } ?? "—")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(title).font(.caption.weight(.medium))
                if side != .enclosure, let p = buds.placement[side] {
                    Text(p.label).font(.caption2).foregroundStyle(.secondary)
                } else if side == .enclosure, pct == nil {
                    Text("Closed").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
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
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    ForEach(NoiseMode.allCases) { mode in
                        modeButton(mode)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Cancellation strength")
                        .font(.caption).foregroundStyle(.secondary)
                    SegmentedChips(
                        items: ANCLevel.allCases,
                        selection: buds.noiseMode == .anc ? buds.ancLevel : nil,
                        label: { $0.label },
                        action: { buds.setANCLevel($0) })
                    .opacity(buds.noiseMode == .anc ? 1 : 0.55)
                    if buds.noiseMode == .anc, buds.ancLevel == .smart, let eff = buds.smartEffectiveLevel {
                        Text("Smart is currently using \(eff.label)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }

                if !buds.bothInEar {
                    Label("Noise cancellation needs both buds in your ears",
                          systemImage: "info.circle")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func modeButton(_ mode: NoiseMode) -> some View {
        let selected = buds.noiseMode == mode
        return Button { buds.setNoise(mode) } label: {
            VStack(spacing: 6) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 17, weight: .medium))
                    .frame(height: 20)
                Text(mode.label)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Color.accentColor.gradient)
                                   : AnyShapeStyle(Color.primary.opacity(0.06))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: selected)
    }

    // MARK: - Sound

    private var soundCard: some View {
        Card(title: "Sound effects", symbol: "slider.vertical.3") {
            VStack(alignment: .leading, spacing: 8) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                          spacing: 6) {
                    ForEach(EQPreset.allCases) { preset in
                        let selected = buds.eq == preset
                        Button { buds.setEQ(preset) } label: {
                            HStack(spacing: 7) {
                                Image(systemName: preset.symbol)
                                    .font(.system(size: 12, weight: .medium))
                                    .frame(width: 16)
                                Text(preset.label).lineLimit(1)
                                Spacer(minLength: 0)
                                if selected {
                                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                }
                            }
                            .font(.callout)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(selected ? AnyShapeStyle(Color.accentColor.gradient)
                                                   : AnyShapeStyle(Color.primary.opacity(0.06))))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if buds.eq == nil {
                    Text("A custom EQ from realme Link is active.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Feature switches

    private var featuresCard: some View {
        Card(title: "Features", symbol: "switch.2") {
            VStack(spacing: 0) {
                ForEach(Array(Feature.allCases.enumerated()), id: \.element) { index, feature in
                    if index > 0 { Divider().padding(.leading, 38).opacity(0.6) }
                    HStack(spacing: 10) {
                        Image(systemName: feature.symbol)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.12)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(feature.label).font(.callout)
                            Text(feature.detail).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { buds.features[feature] ?? false },
                            set: { buds.setFeature(feature, $0) }))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .disabled(buds.features[feature] == nil)
                    }
                    .padding(.vertical, 7)
                }
            }
        }
    }

    // MARK: - Touch controls

    private var touchCard: some View {
        Card(title: "Touch controls", symbol: "hand.tap") {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Text("Left").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Text("Right").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                ForEach(Gesture.allCases) { gesture in
                    GridRow {
                        Text(gesture.label).font(.callout).lineLimit(1).fixedSize()
                        touchPicker(.left, gesture)
                        touchPicker(.right, gesture)
                    }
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
    }

    // MARK: - Devices

    private var devicesCard: some View {
        Card(title: "Connected devices", symbol: "laptopcomputer.and.iphone") {
            VStack(alignment: .leading, spacing: 8) {
                if buds.linkedDevices.isEmpty {
                    Text("No devices reported").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(buds.linkedDevices) { d in
                    HStack(spacing: 9) {
                        Image(systemName: deviceSymbol(d))
                            .font(.system(size: 13))
                            .foregroundStyle(d.isConnected ? Color.accentColor : .secondary)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(d.name.isEmpty ? d.addressString : d.name)
                                .font(.callout).lineLimit(1)
                            Text(d.isThisMac ? "This Mac" : (d.isConnected ? "Connected" : "Not connected"))
                                .font(.caption2)
                                .foregroundStyle(d.isConnected ? Color.green : Color.secondary)
                        }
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
    }

    private func deviceSymbol(_ d: LinkedDevice) -> String {
        let n = d.name.lowercased()
        if d.isThisMac || n.contains("mac") { return "laptopcomputer" }
        if n.contains("ipad") || n.contains("tab") { return "ipad" }
        if n.contains("phone") || n.contains("realme") || n.contains("galaxy") { return "iphone" }
        return "display"
    }

    // MARK: - More

    private var moreCard: some View {
        Card(title: "More", symbol: "ellipsis.circle") {
            VStack(alignment: .leading, spacing: 10) {
                infoRow("Firmware", buds.firmware ?? "—")
                infoRow("Codec", buds.codec ?? "—")
                Divider().opacity(0.6)
                HStack(spacing: 10) {
                    Image(systemName: "speaker.wave.3")
                        .foregroundStyle(buds.isFinding ? .red : .secondary)
                        .symbolEffect(.variableColor.iterative, isActive: buds.isFinding)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Find my buds").font(.callout)
                        Text("Loud tone — take them out first").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Button(buds.isFinding ? "Stop" : "Play") { buds.find(!buds.isFinding) }
                        .controlSize(.small)
                        .tint(buds.isFinding ? .red : nil)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func infoRow(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).monospacedDigit().textSelection(.enabled)
        }
        .font(.callout)
    }

    // MARK: - Footer

    private var compactFooter: some View {
        HStack {
            loginToggle
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
                .font(.caption)
                .keyboardShortcut("q")
        }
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

    private var footer: some View {
        HStack {
            Text("Buds Menu").font(.caption).foregroundStyle(.tertiary)
            Spacer()
            loginToggle
                .padding(.trailing, 8)
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
                .font(.caption)
                .keyboardShortcut("q")
        }
    }
}

// MARK: - Building blocks

private struct Card<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .labelStyle(CardTitleLabelStyle())
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}

private struct CardTitleLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(Color.accentColor)
            configuration.title
        }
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
                        .font(.caption.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(selected ? Color.accentColor : Color.clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}

private struct IconButtonStyle: ButtonStyle {
    var tint: Color = .secondary
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 30, height: 30)
            .background(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.07)))
    }
}

private extension View {
    func cardBackground() -> some View {
        background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)))
    }
}
