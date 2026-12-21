import AppKit
import Combine
import SwiftUI

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { true }   // needed for context menus
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var panel: PetPanel!
    var statusItem: NSStatusItem!
    var hidden = false
    var videoTimer: Timer?
    var hoverTimer: Timer?
    var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ note: Notification) {
        panel = PetPanel(contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: petRowHeight),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        let host = NSHostingView(rootView: PetsView(store: store))
        host.wantsLayer = true
        host.layer?.backgroundColor = .clear
        panel.contentView = host

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🐦"
        rebuildMenu()

        store.$snoozes.sink { [weak self] _ in
            DispatchQueue.main.async { self?.layout() }
        }.store(in: &bag)
        store.$visible.sink { [weak self] _ in
            DispatchQueue.main.async { self?.layout() }
        }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.layout() }.store(in: &bag)

        store.start()
        layout()

        hoverTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHover() }
        }

        // Hide (and mute) while a video app is full screen.
        videoTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.store.inCall = MicGuard.isActive()
                let v = VideoGuard.isActive()
                if v != self.store.muted { self.store.muted = v; self.layout() }
            }
        }
    }

    func layout() {
        // Column on the right edge; the lowest pet sits 10% of the screen up from the bottom.
        if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            let fit = max(1, Int((vf.maxY - bottomY(screen) - bubbleOverhang - 8) / petRowHeight))
            if store.maxVisible != fit { store.maxVisible = fit }
        }
        let n = min(store.visible.count, store.maxVisible)
        let count = store.attentionCount
        statusItem.button?.title = count > 0 ? "🐦 \(count)" : "🐦"
        rebuildMenu()
        guard n > 0, !hidden, !store.muted, let screen = NSScreen.main else { panel.orderOut(nil); return }
        let vf = screen.visibleFrame
        let height = CGFloat(n) * petRowHeight + bubbleOverhang
        let frame = NSRect(x: vf.maxX - panelWidth - 2, y: bottomY(screen), width: panelWidth, height: height)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    func bottomY(_ screen: NSScreen) -> CGFloat {
        max(screen.visibleFrame.minY + 4, screen.frame.minY + screen.frame.height * 0.10)
    }

    /// Hover = pointer over a pet or its label; it stays while the pointer moves
    /// left onto that pet's bubble (so the bubble can be read and clicked).
    func updateHover() {
        var id: String? = nil
        let f = panel.frame
        let m = NSEvent.mouseLocation
        if panel.isVisible, f.contains(m) {
            let shown = Array(store.visible.prefix(store.maxVisible))
            // Rows are laid out top-down from the first pet, bottom row on the panel's bottom edge.
            let fromBottom = Int(floor((m.y - f.minY) / petRowHeight))
            let idx = shown.count - 1 - fromBottom
            let onPet = m.x >= f.maxX - petColumnWidth
            if idx >= 0, idx < shown.count {
                let candidate = shown[idx].id
                if onPet || store.hoveredId == candidate { id = candidate }
            }
            if id == nil, !onPet, let current = store.hoveredId { id = current }   // on a tall bubble's edge
        }
        if store.hoveredId != id { store.hoveredId = id }
    }

    func rebuildMenu() {
        let menu = NSMenu()
        let header = NSMenuItem(title: "Agent Birds — \(store.visible.count) agent(s), \(store.attentionCount) need you",
                                action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        let toggle = NSMenuItem(title: hidden ? "Show pets" : "Hide pets", action: #selector(toggleHidden), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        if let until = store.allSnoozedUntil {
            let f = DateFormatter(); f.timeStyle = .short; f.dateStyle = .none
            let wake = NSMenuItem(title: "Wake all pets (snoozed until \(f.string(from: Date(timeIntervalSince1970: until))))",
                                  action: #selector(wakeAll), keyEquivalent: "")
            wake.target = self
            menu.addItem(wake)
        } else {
            let snooze = NSMenuItem(title: "Snooze all pets", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for (label, mins) in [("15 minutes", 15), ("1 hour", 60), ("3 hours", 180)] {
                let item = NSMenuItem(title: label, action: #selector(snoozeAll(_:)), keyEquivalent: "")
                item.target = self
                item.tag = mins
                sub.addItem(item)
            }
            snooze.submenu = sub
            menu.addItem(snooze)
        }
        let sound = NSMenuItem(title: "Sound", action: nil, keyEquivalent: "")
        let soundMenu = NSMenu()
        for lvl in BirdCall.Level.allCases {
            let item = NSMenuItem(title: lvl.rawValue, action: #selector(setSound(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = lvl.rawValue
            item.state = BirdCall.level == lvl ? .on : .off
            soundMenu.addItem(item)
        }
        soundMenu.addItem(.separator())
        let note = NSMenuItem(title: "Always silent while a mic is in use", action: nil, keyEquivalent: "")
        note.isEnabled = false
        soundMenu.addItem(note)
        sound.submenu = soundMenu
        menu.addItem(sound)
        let folder = NSMenuItem(title: "Open sessions folder", action: #selector(openFolder), keyEquivalent: "")
        folder.target = self
        menu.addItem(folder)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Agent Birds", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        statusItem.menu = menu
    }

    @objc func toggleHidden() { hidden.toggle(); store.hidden = hidden; layout() }
    @objc func snoozeAll(_ sender: NSMenuItem) { store.snoozeAll(minutes: Double(sender.tag)) }
    @objc func wakeAll() { store.wakeAll() }
    @objc func setSound(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let lvl = BirdCall.Level(rawValue: raw) else { return }
        BirdCall.level = lvl
        rebuildMenu()
        if lvl != .off { BirdCall.play("australian-magpie") }   // a sample at the new level
    }
    @objc func openFolder() { NSWorkspace.shared.open(Paths.sessions) }

    func applicationWillTerminate(_ note: Notification) {
        try? FileManager.default.removeItem(at: Paths.pid)
    }
}

@MainActor
func runApp() {
    // Single instance via pid file.
    if let s = try? String(contentsOf: Paths.pid, encoding: .utf8), let pid = Int32(s.trimmingCharacters(in: .whitespacesAndNewlines)),
       pid != getpid(), kill(pid, 0) == 0 {
        print("Agent Birds is already running (pid \(pid)).")
        exit(0)
    }
    try? FileManager.default.createDirectory(at: Paths.root, withIntermediateDirectories: true)
    try? "\(getpid())".write(to: Paths.pid, atomically: true, encoding: .utf8)

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
