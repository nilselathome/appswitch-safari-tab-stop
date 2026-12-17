import AppKit
import ApplicationServices
import ServiceManagement

let safariBundleID = "com.apple.Safari"

private enum Key {
    static let tab: Int64 = 48
    static let escape: Int64 = 53
    static let left: Int64 = 123
    static let right: Int64 = 124
    static let down: Int64 = 125
    static let up: Int64 = 126
    static let returnKey: Int64 = 36
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var eventTap: CFMachPort?
    private var permissionTimer: Timer?
    private let switcher = SwitcherController()
    private let recentApps = RecentApps()

    func applicationDidFinishLaunching(_ notification: Notification) {
        registerLoginItemOnce()
        recentApps.start()
        if !installEventTap() {
            // Ask for Accessibility once, then keep retrying until granted.
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
                if self?.installEventTap() == true { t.invalidate() }
            }
        }
    }

    // MARK: Login item

    /// Adds TabStop to Login Items on first launch only, so that removing it in
    /// System Settings → General → Login Items sticks.
    private func registerLoginItemOnce() {
        let key = "didRegisterLoginItem"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        do {
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: key)
            NSLog("TabStop: registered as login item")
        } catch {
            NSLog("TabStop: login item registration failed: \(error)")
        }
    }

    // MARK: Event tap

    private func installEventTap() -> Bool {
        guard eventTap == nil else { return true }
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,          // before the WindowServer handles ⌘-Tab
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                let me = Unmanaged<AppDelegate>.fromOpaque(refcon!).takeUnretainedValue()
                return me.handle(type: type, event: event)
            },
            userInfo: refcon
        ) else { return false }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        NSLog("TabStop: event tap installed")
        return true
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS disables slow/idle taps; turn it back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        let flags = event.flags
        let cmd = flags.contains(.maskCommand)

        if type == .flagsChanged {
            if switcher.isVisible && !cmd {
                DispatchQueue.main.async { self.switcher.commit() }
            }
            return Unmanaged.passUnretained(event)
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

        if switcher.isVisible {
            // While our switcher is up, swallow every key and drive the selection.
            if type == .keyDown {
                let shift = flags.contains(.maskShift)
                DispatchQueue.main.async {
                    switch keyCode {
                    case Key.tab: self.switcher.move(shift ? -1 : 1)
                    case Key.right, Key.down: self.switcher.move(1)
                    case Key.left, Key.up: self.switcher.move(-1)
                    case Key.escape: self.switcher.cancel()
                    case Key.returnKey: self.switcher.commit()
                    default: break
                    }
                }
            }
            return nil
        }

        // ⌘-Tab (no ⌃/⌥) while Safari is in front → our switcher.
        if type == .keyDown, keyCode == Key.tab, cmd,
           !flags.contains(.maskControl), !flags.contains(.maskAlternate),
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier == safariBundleID {
            let shift = flags.contains(.maskShift)
            switcher.isVisible = true // claim follow-up keys right away
            DispatchQueue.main.async {
                self.switcher.show(apps: self.recentApps.ordered(excluding: safariBundleID),
                                   backwards: shift)
            }
            return nil
        }

        return Unmanaged.passUnretained(event)
    }
}

/// Keeps apps in most-recently-used order, like the system switcher.
final class RecentApps {
    private var order: [pid_t] = []

    func start() {
        if let front = NSWorkspace.shared.frontmostApplication {
            order = [front.processIdentifier]
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.order.removeAll { $0 == app.processIdentifier }
            self?.order.insert(app.processIdentifier, at: 0)
        }
    }

    func ordered(excluding bundleID: String) -> [NSRunningApplication] {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != bundleID && !$0.isTerminated
        }
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        // Known-recent apps first (in MRU order), then the rest in launch order.
        return running.enumerated().sorted { a, b in
            let ra = rank[a.element.processIdentifier] ?? Int.max
            let rb = rank[b.element.processIdentifier] ?? Int.max
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
    }
}
