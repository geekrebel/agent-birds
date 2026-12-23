import AppKit
import ApplicationServices

/// Which Claude desktop session is on screen right now. The app's web view
/// carries the open session's title ("<title> - Claude Code"), readable through
/// the Accessibility API. Needs Accessibility permission for Agent Birds.
enum FocusWatch {
    static let claudeBundle = "com.anthropic.claudefordesktop"

    /// Ask once (shows the macOS prompt that leads to Privacy & Security › Accessibility).
    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// The Claude app's process id while it's in front, else nil.
    static var claudeInFront: pid_t? {
        guard permitted, let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == claudeBundle else { return nil }
        return app.processIdentifier
    }

    static var permitted: Bool { AXIsProcessTrusted() }

    /// Titles of the Claude sessions visible in the frontmost Claude window (more than
    /// one in split view). `pid` is the Claude app's. Safe to call off the main thread.
    static func viewedClaudeTitles(pid: pid_t) -> [String] {
        let axApp = AXUIElementCreateApplication(pid)
        var win: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &win) == .success,
              let window = win else { return [] }
        var titles: [String] = []
        var budget = 600
        func walk(_ el: AXUIElement, _ depth: Int) {
            budget -= 1
            guard budget > 0, depth < 14 else { return }
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &role)
            if (role as? String) == "AXWebArea" {
                var t: CFTypeRef?
                AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &t)
                if let s = t as? String, !s.isEmpty { titles.append(clean(s)) }
                return   // don't descend into the page itself
            }
            var kids: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &kids) == .success,
                  let list = kids as? [AXUIElement] else { return }
            for k in list { walk(k, depth + 1) }
        }
        walk(window as! AXUIElement, 0)
        return titles
    }

    static func clean(_ s: String) -> String {
        var t = s
        for suffix in [" - Claude Code", " - Claude", " – Claude Code", " – Claude"] where t.hasSuffix(suffix) {
            t = String(t.dropLast(suffix.count))
        }
        return t.trimmingCharacters(in: .whitespaces)
    }
}
