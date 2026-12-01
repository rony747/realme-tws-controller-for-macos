import SwiftUI
import AppKit
import Observation

@main
struct BudsMenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // The UI lives in an NSPopover owned by AppDelegate; SwiftUI needs at least one scene.
    var body: some Scene {
        Settings { EmptyView() }
    }
}

/// Menu bar item plus a popover anchored to it.
///
/// `MenuBarExtra(.window)` loses its anchor whenever the panel or the status item changes
/// size (e.g. buds closed → shorter panel and no battery text), and the window ends up
/// floating somewhere on screen. An NSPopover is always attached to the status button and
/// re-anchors itself on every resize.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private lazy var buds = Buds()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `BudsMenu --screenshot <dir>` renders README images with sample data and exits,
        // without touching Bluetooth.
        if let i = CommandLine.arguments.firstIndex(of: "--screenshot") {
            let dir = CommandLine.arguments.indices.contains(i + 1) ? CommandLine.arguments[i + 1] : "."
            Screenshot.renderAll(to: dir)
            exit(0)
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
        }

        let host = NSHostingController(rootView: PanelView(buds: buds))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true

        trackLabel()
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate()
        }
    }

    // MARK: Status item label

    private func trackLabel() {
        withObservationTracking {
            updateLabel()
        } onChange: { [weak self] in
            DispatchQueue.main.async { self?.trackLabel() }
        }
    }

    private func updateLabel() {
        guard let button = statusItem.button else { return }
        let image = NSImage(systemSymbolName: "earbuds", accessibilityDescription: "Earbuds")
        image?.isTemplate = true
        button.image = image
        button.appearsDisabled = !buds.isLinkUp

        if buds.isLinkUp, let pct = buds.summaryBattery {
            // Pad to three digits with figure spaces (digit-width) so "90%" and "100%" take
            // the same room and the popover anchor never shifts.
            let digits = String(pct)
            let pad = String(repeating: "\u{2007}", count: max(0, 3 - digits.count))
            button.title = " \(pad)\(digits)%"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        } else {
            button.title = ""
        }
        button.toolTip = buds.isLinkUp ? buds.name : "\(buds.name) — disconnected"
    }
}
