import AppKit

// TabStop: while Safari is the frontmost app, ⌘-Tab shows a switcher that
// lists Safari's tabs (front window) followed by your other apps.
// Everywhere else, ⌘-Tab is left untouched and goes to macOS's own switcher.

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // no Dock icon, no menu bar
app.run()
