import AppKit

struct SafariTab {
    let index: Int      // 1-based, as AppleScript counts
    let title: String
    let url: String
}

/// Talks to Safari through its AppleScript dictionary (needs Automation permission).
enum Safari {
    /// Tabs of Safari's front window, plus the index of the current tab.
    static func frontWindowTabs() -> (tabs: [SafariTab], current: Int) {
        let source = """
        tell application "Safari"
            if (count of windows) is 0 then return {0, {}, {}}
            set w to front window
            return {index of current tab of w, name of every tab of w, URL of every tab of w}
        end tell
        """
        guard let result = run(source), result.numberOfItems == 3 else { return ([], 0) }

        let current = Int(result.atIndex(1)?.int32Value ?? 0)
        let names = result.atIndex(2)
        let urls = result.atIndex(3)
        let count = names?.numberOfItems ?? 0

        var tabs: [SafariTab] = []
        for i in 1..<(count + 1) {
            let title = names?.atIndex(i)?.stringValue ?? ""
            let url = urls?.atIndex(i)?.stringValue ?? "" // "missing value" → nil → ""
            tabs.append(SafariTab(index: i, title: title.isEmpty ? "Untitled" : title, url: url))
        }
        return (tabs, current)
    }

    static func selectTab(_ index: Int) {
        _ = run("""
        tell application "Safari"
            set current tab of front window to tab \(index) of front window
        end tell
        """)
    }

    private static func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { NSLog("TabStop: AppleScript error: \(error)") }
        return result
    }
}
