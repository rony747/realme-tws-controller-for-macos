import SwiftUI
import AppKit

@main
struct BudsMenuApp: App {
    @State private var buds = Buds()

    var body: some Scene {
        MenuBarExtra {
            PanelView(buds: buds)
        } label: {
            MenuBarLabel(buds: buds)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarLabel: View {
    var buds: Buds
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: buds.isLinkUp ? "earbuds" : "earbuds")
                .symbolRenderingMode(.hierarchical)
                .opacity(buds.isLinkUp ? 1 : 0.45)
            if buds.isLinkUp, let pct = buds.summaryBattery {
                Text("\(pct)%").monospacedDigit()
            }
        }
    }
}
