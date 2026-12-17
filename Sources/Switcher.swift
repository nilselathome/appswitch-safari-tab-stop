import AppKit
import SwiftUI

enum SwitcherItem: Identifiable {
    case tab(SafariTab, isCurrent: Bool)
    case app(NSRunningApplication)

    var id: String {
        switch self {
        case .tab(let t, _): return "tab-\(t.index)"
        case .app(let a): return "app-\(a.processIdentifier)"
        }
    }
}

final class SwitcherModel: ObservableObject {
    @Published var items: [SwitcherItem] = []
    @Published var selected = 0
}

/// Owns the switcher state and its floating panel. Main thread only.
final class SwitcherController {
    /// True from the moment ⌘-Tab is caught until the switch is done or cancelled.
    var isVisible = false

    private let model = SwitcherModel()
    private var panel: NSPanel?
    private var loaded = false          // Safari tabs have arrived
    private var pendingMoves = 0        // Tab presses before the tabs arrived
    private var commitWhenLoaded = false
    private var generation = 0
    private let scriptQueue = DispatchQueue(label: "tabstop.applescript")

    func show(apps: [NSRunningApplication], backwards: Bool) {
        isVisible = true
        loaded = false
        commitWhenLoaded = false
        pendingMoves = 0
        generation += 1
        let gen = generation

        // AppleScript can be slow (and the first call may show a permission
        // prompt), so keep it off the main thread where the event tap runs.
        scriptQueue.async {
            let (tabs, current) = Safari.frontWindowTabs()
            DispatchQueue.main.async {
                guard gen == self.generation, self.isVisible else { return }
                self.loaded = true

                var items: [SwitcherItem] = tabs.map { .tab($0, isCurrent: $0.index == current) }
                items += apps.map { .app($0) }
                guard !items.isEmpty else { self.cancel(); return }

                // Start one step away from the current tab, like ⌘-Tab starts one app away.
                let start = current > 0 ? current - 1 : -1
                var sel = start + (backwards ? -1 : 1) + self.pendingMoves
                sel = ((sel % items.count) + items.count) % items.count
                self.model.items = items
                self.model.selected = sel

                if self.commitWhenLoaded { self.commit() } else { self.presentPanel() }
            }
        }
    }

    func move(_ delta: Int) {
        guard loaded else { pendingMoves += delta; return }
        let n = model.items.count
        guard n > 0 else { return }
        model.selected = ((model.selected + delta) % n + n) % n
    }

    func commit() {
        guard isVisible else { return }
        guard loaded else { commitWhenLoaded = true; return }
        let items = model.items
        let sel = model.selected
        hide()
        guard items.indices.contains(sel) else { return }

        switch items[sel] {
        case .tab(let tab, let isCurrent):
            if !isCurrent { scriptQueue.async { Safari.selectTab(tab.index) } }
        case .app(let app):
            activate(app)
        }
    }

    func cancel() { hide() }

    private func hide() {
        isVisible = false
        loaded = false
        generation += 1
        panel?.orderOut(nil)
    }

    private func activate(_ app: NSRunningApplication) {
        // A background helper isn't always allowed to call activate() on others
        // (cooperative activation), so go through Launch Services like the Dock does.
        if let url = app.bundleURL {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, error in
                if error != nil { DispatchQueue.main.async { _ = app.activate() } }
            }
        } else {
            app.activate()
        }
    }

    // MARK: Panel

    private func presentPanel() {
        let panel = self.panel ?? makePanel()
        self.panel = panel

        let rowHeight: CGFloat = 34
        let visibleRows = min(model.items.count, 14)
        let size = NSSize(width: 560, height: CGFloat(visibleRows) * rowHeight + 20)
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let f = screen.visibleFrame
        panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = NSHostingView(rootView: SwitcherView(model: model))
        return panel
    }
}

// MARK: - View

private let safariIcon: NSImage = {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: safariBundleID) {
        return NSWorkspace.shared.icon(forFile: url.path)
    }
    return NSImage(systemSymbolName: "safari", accessibilityDescription: nil) ?? NSImage()
}()

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { i, item in
                        row(item, selected: i == model.selected)
                            .id(item.id)
                        if case .tab = item, i + 1 < model.items.count,
                           case .app = model.items[i + 1] {
                            Divider().padding(.vertical, 3)
                        }
                    }
                }
                .padding(10)
            }
            .onChange(of: model.selected) { _, new in
                if model.items.indices.contains(new) { proxy.scrollTo(model.items[new].id) }
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.15)))
    }

    @ViewBuilder
    private func row(_ item: SwitcherItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            switch item {
            case .tab(let tab, let isCurrent):
                Image(nsImage: safariIcon).resizable().frame(width: 20, height: 20)
                    .opacity(0.8)
                Text(tab.title).lineLimit(1).fontWeight(isCurrent ? .semibold : .regular)
                Spacer(minLength: 8)
                Text(host(tab.url)).lineLimit(1).foregroundStyle(.secondary).font(.callout)
            case .app(let app):
                Image(nsImage: app.icon ?? NSImage()).resizable().frame(width: 24, height: 24)
                Text(app.localizedName ?? "App").lineLimit(1)
                Spacer()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(selected ? Color.accentColor.opacity(0.85) : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .foregroundStyle(selected ? .white : .primary)
    }

    private func host(_ url: String) -> String {
        URL(string: url)?.host?.replacingOccurrences(of: "www.", with: "") ?? ""
    }
}
