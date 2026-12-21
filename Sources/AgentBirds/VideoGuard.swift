import AppKit
import CoreGraphics

/// True while a video app (or a browser, which is usually playing video when
/// full screen) is frontmost with a window covering a whole display.
/// Window bounds don't need Screen Recording permission.
enum VideoGuard {
    static let videoApps: Set<String> = [
        "com.apple.TV", "com.apple.QuickTimePlayerX", "org.videolan.vlc",
        "com.colliderli.iina", "com.firecore.infuse", "tv.plex.desktop", "tv.plex.plexamp",
        "com.netflix.Netflix", "com.disney.disneyplus", "com.amazon.aiv.AIVApp",
        "com.movist.MovistPro", "com.westbridge.stremio5-mac", "com.stremio.stremio", "com.Eltima.ElmediaPlayer", "io.mpv", "com.google.ios.youtube",
        // Browsers: full screen there almost always means a video.
        "com.apple.Safari", "com.google.Chrome", "company.thebrowser.Browser",
        "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser",
    ]

    static func isActive() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bid = app.bundleIdentifier, videoApps.contains(bid) else { return false }
        let pid = app.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        // Full-screen windows on a notched display stop below the notch, so
        // allow the height to be short by the screen's top safe-area inset.
        let screens = NSScreen.screens.map { ($0.frame.size, $0.safeAreaInsets.top) }
        for w in list {
            guard (w[kCGWindowOwnerPID as String] as? Int32) == pid,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let width = b["Width"], let height = b["Height"] else { continue }
            if screens.contains(where: { size, notch in
                abs(size.width - width) < 2 && height <= size.height + 2 && height >= size.height - notch - 2
            }) {
                return true
            }
        }
        return false
    }
}
