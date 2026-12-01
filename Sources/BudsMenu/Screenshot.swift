import SwiftUI
import AppKit

/// Renders the panel offscreen with sample data, for the README.
///
/// Uses a real NSHostingView in an offscreen window rather than `ImageRenderer`, because
/// ImageRenderer cannot draw AppKit-backed controls (switches, menus, scroll views).
enum Screenshot {
    static func renderAll(to requested: String) {
        // The app is sandboxed and may not write to the requested folder; fall back to the
        // container's temp directory and print where the files went.
        var dir = requested
        if !FileManager.default.isWritableFile(atPath: dir) {
            dir = NSTemporaryDirectory() + "screenshots"
        }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        UserDefaults.standard.set(false, forKey: "expanded.touch")
        UserDefaults.standard.set(false, forKey: "expanded.devices")
        UserDefaults.standard.set(false, forKey: "expanded.more")
        render(PanelView(buds: Buds(sample: true)), to: "\(dir)/panel.png")
        UserDefaults.standard.set(true, forKey: "expanded.touch")
        render(PanelView(buds: Buds(sample: true)), to: "\(dir)/panel-touch.png")
        UserDefaults.standard.set(false, forKey: "expanded.touch")
        render(PanelView(buds: Buds(sample: false)), to: "\(dir)/panel-disconnected.png")
    }

    private static func render<V: View>(_ view: V, to path: String) {
        let root = view
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(24)
            .environment(\.colorScheme, .dark)

        let host = NSHostingView(rootView: root)
        host.appearance = NSAppearance(named: .darkAqua)
        let window = KeyWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 800, height: 1200),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)   // active controls draw in the accent colour

        // Let SwiftUI measure (the scroll area sizes itself from a geometry callback).
        for _ in 0..<4 {
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            window.setContentSize(host.fittingSize)
        }

        let bounds = host.bounds
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * scale), pixelsHigh: Int(bounds.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = bounds.size
        host.cacheDisplay(in: bounds, to: rep)
        do {
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        } catch {
            print("failed to write \(path): \(error.localizedDescription)")
            return
        }
        window.orderOut(nil)
        print("wrote \(path) \(Int(bounds.width))x\(Int(bounds.height))")
    }
}

/// Borderless windows can't become key by default, which makes controls draw inactive.
private final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    // Controls ask their window whether it is key to choose active vs. inactive styling.
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}
