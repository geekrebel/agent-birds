import AppKit
import Combine
import SwiftUI

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { true }   // needed for context menus
    override var canBecomeMain: Bool { false }

    /// Two-finger swipe over the pets: true = to the right (away), false = to the left (back).
    var onSwipe: ((Bool) -> Void)?
    private var travel: CGFloat = 0
    private var fired = false
    private var lastScroll: TimeInterval = 0

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .scrollWheel:
            track(event)
            return
        case .leftMouseDown:
            pressedAt = pointer()
            dragging = false
        case .leftMouseDragged:
            guard let from = pressedAt else { break }
            let p = pointer()
            let moved = CGSize(width: p.x - from.x, height: p.y - from.y)
            if !dragging {
                if hypot(moved.width, moved.height) < 5 { return }   // a slightly shaky click
                dragging = true
                resizing = onHandle?(from) ?? false
                if resizing { onResizeStart?() } else { onDragStart?() }
                // Let go outside the window, so the press doesn't count as a click on a pet.
                for type in [NSEvent.EventType.leftMouseDragged, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: -9999, y: -9999), modifierFlags: [],
                                                  timestamp: event.timestamp, windowNumber: windowNumber, context: nil,
                                                  eventNumber: event.eventNumber, clickCount: 1, pressure: 0) { super.sendEvent(e) }
                }
            }
            if resizing { onResize?(moved) } else { onDrag?(moved) }
            return
        case .leftMouseUp:
            pressedAt = nil
            if dragging { dragging = false; onDragEnd?(); return }
        default: break
        }
        super.sendEvent(event)
    }

    /// Dragging a pet moves them all. The size is how far the pointer went since the press.
    var onDragStart: (() -> Void)?
    var onDrag: ((CGSize) -> Void)?
    var onDragEnd: (() -> Void)?
    /// A drag that starts on the resize handle changes the size instead.
    var onHandle: ((NSPoint) -> Bool)?
    var onResizeStart: (() -> Void)?
    var onResize: ((CGSize) -> Void)?
    private var resizing = false
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    private var pressedAt: NSPoint?
    private(set) var dragging = false

    private func track(_ e: NSEvent) {
        guard e.momentumPhase.isEmpty else { return }   // the glide after the fingers lift
        if e.phase == .began || e.timestamp - lastScroll > 0.4 { travel = 0; fired = false }
        lastScroll = e.timestamp
        guard abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) else { return }
        // Follow the fingers, whichever way "natural scrolling" is set.
        travel += e.isDirectionInvertedFromDevice ? e.scrollingDeltaX : -e.scrollingDeltaX
        if !fired, abs(travel) > 30 { fired = true; onSwipe?(travel > 0) }
    }
}

/// Without this the first click on a pet, coming from another app, only wakes the window.
final class PetHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var panel: PetPanel!
    var statusItem: NSStatusItem!
    /// How far you dragged the pets from their usual place; kept over restarts.
    var moved = CGSize(width: UserDefaults.standard.double(forKey: "movedX"), height: UserDefaults.standard.double(forKey: "movedY"))
    var movedBefore = CGSize.zero
    var scaleBefore: CGFloat = 1
    var hidden = false
    var permitted: Bool?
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
        let host = PetHost(rootView: PetsView(store: store))
        host.wantsLayer = true
        host.layer?.backgroundColor = .clear
        panel.contentView = host

        panel.onSwipe = { [weak self] away in self?.store.tucked = away }

        panel.onDragStart = { [weak self] in
            guard let self else { return }
            self.store.hoveredId = nil
            // From where they are on screen, not from a spot the screen edge kept them out of.
            if let screen = NSScreen.main, !self.store.tucked {
                let home = self.home(screen)
                self.moved = CGSize(width: self.panel.frame.minX - home.x, height: self.panel.frame.minY - home.y)
            }
            self.movedBefore = self.moved
        }
        panel.onDrag = { [weak self] d in
            guard let self, !self.store.tucked, let screen = NSScreen.main else { return }
            self.moved = CGSize(width: self.movedBefore.width + d.width, height: self.movedBefore.height + d.height)
            self.panel.setFrameOrigin(self.place(self.panel.frame.height, screen))
        }
        panel.onHandle = { [weak self] in self?.isOnHandle($0) ?? false }
        panel.onResizeStart = { [weak self] in self.map { $0.scaleBefore = $0.store.scale } }
        panel.onResize = { [weak self] in self?.resize($0) }
        panel.onDragEnd = { [weak self] in self?.saveMoved() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🐦"
        rebuildMenu()

        // Never shown, but it makes copy, paste and select all work in the rename field.
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector((action)), keyEquivalent: key)
        }
        let editItem = NSMenuItem()
        editItem.submenu = edit
        NSApp.mainMenu = NSMenu()
        NSApp.mainMenu?.addItem(editItem)

        store.$snoozes.sink { [weak self] _ in
            DispatchQueue.main.async { self?.layout() }
        }.store(in: &bag)
        store.$tucked.sink { [weak self] _ in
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
                let ok = FocusWatch.permitted
                if ok != self.permitted {
                    self.permitted = ok
                    // For troubleshooting: what macOS says about this running copy.
                    try? (ok ? "allowed\n" : "not allowed\n").write(to: Paths.access, atomically: true, encoding: .utf8)
                    self.rebuildMenu()
                }
                let v = VideoGuard.isActive()
                if v != self.store.muted { self.store.muted = v; self.layout() }
            }
        }
    }

    func layout(menu: Bool = true) {
        // Column on the right edge; the lowest pet sits 25% of the screen up from the bottom.
        if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            let fit = max(1, Int((vf.maxY - bottomY(screen) - 68) / store.rowHeight))
            if store.maxVisible != fit { store.maxVisible = fit }
        }
        let n = min(store.visible.count, store.maxVisible)
        let count = store.attentionCount
        statusItem.button?.title = count > 0 ? "🐦 \(count)" : "🐦"
        if menu { rebuildMenu() }
        guard n > 0, !hidden, !store.muted, let screen = NSScreen.main else { panel.orderOut(nil); return }
        let vf = screen.visibleFrame
        if store.tucked {
            // The tab stays on the screen edge, level with where the pets were.
            let y = min(max(bottomY(screen) + moved.height, vf.minY + 4), vf.maxY - tabSize.height)
            panel.setFrame(NSRect(x: vf.maxX - tabSize.width, y: y, width: tabSize.width, height: tabSize.height), display: true)
            panel.orderFrontRegardless()
            return
        }
        let height = CGFloat(n) * store.rowHeight + store.overhang
        panel.setFrame(NSRect(origin: place(height, screen), size: CGSize(width: store.fullWidth, height: height)), display: true)
        panel.orderFrontRegardless()
    }

    /// Where the pets stand until you drag them.
    func home(_ screen: NSScreen) -> NSPoint {
        NSPoint(x: screen.visibleFrame.maxX - store.fullWidth - 2, y: bottomY(screen))
    }

    /// Where they stand now: always whole on the screen, with room for a bubble on the left.
    func place(_ height: CGFloat, _ screen: NSScreen) -> NSPoint {
        let vf = screen.visibleFrame, home = home(screen)
        let x = min(max(home.x + moved.width, vf.minX), vf.maxX - store.fullWidth)
        let y = max(min(home.y + moved.height, vf.maxY - (height - store.overhang) - 4), vf.minY + 4)
        // Room for the top pet's bubble; near the top of the screen its text gets shorter.
        let room = min(store.overhang, vf.maxY - (y + height - store.overhang))
        if store.headroom != room { store.headroom = room }
        return NSPoint(x: x, y: y)
    }

    func saveMoved() {
        UserDefaults.standard.set(moved.width, forKey: "movedX")
        UserDefaults.standard.set(moved.height, forKey: "movedY")
        UserDefaults.standard.set(Double(store.scale), forKey: "petScale")
        layout()
    }

    /// The top left corner of any pet's spot.
    func isOnHandle(_ p: NSPoint) -> Bool {
        let f = panel.frame, row = store.rowHeight
        guard !store.tucked, row > 0, f.contains(p) else { return false }
        let fromBottom = floor((p.y - f.minY) / row)
        guard Int(fromBottom) < min(store.visible.count, store.maxVisible) else { return false }
        let left = f.maxX - store.columnWidth, top = f.minY + (fromBottom + 1) * row
        return p.x >= left && p.x <= left + handleSize && p.y >= top - handleSize
    }

    /// Away from the corner they stand in (up and left) is bigger, toward it is smaller.
    func resize(_ d: CGSize) {
        let s = scaleBefore + (d.height - d.width) / 2 / petColumnWidth
        store.scale = min(max(s, Store.sizes.lowerBound), Store.sizes.upperBound)
        layout(menu: false)
    }

    @objc func normalSize() { store.scale = 1; saveMoved() }

    @objc func moveHome() { moved = .zero; saveMoved() }

    func bottomY(_ screen: NSScreen) -> CGFloat {
        max(screen.visibleFrame.minY + 4, screen.frame.minY + screen.frame.height * 0.25)
    }

    /// Hover = pointer over a pet or its label; it stays while the pointer moves
    /// left onto that pet's bubble (so the bubble can be read and clicked).
    func updateHover() {
        var id: String? = nil
        let f = panel.frame
        let m = NSEvent.mouseLocation
        if panel.isVisible, !store.tucked, !panel.dragging, f.contains(m) {
            let shown = Array(store.visible.prefix(store.maxVisible))
            // Rows are laid out top-down from the first pet, bottom row on the panel's bottom edge.
            let fromBottom = Int(floor((m.y - f.minY) / store.rowHeight))
            let idx = shown.count - 1 - fromBottom
            let onPet = m.x >= f.maxX - store.columnWidth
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
        if moved != .zero {
            let back = NSMenuItem(title: "Move pets back to the corner", action: #selector(moveHome), keyEquivalent: "")
            back.target = self
            menu.addItem(back)
        }
        if store.scale != 1 {
            let normal = NSMenuItem(title: "Normal pet size", action: #selector(normalSize), keyEquivalent: "")
            normal.target = self
            menu.addItem(normal)
        }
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
        let look = NSMenuItem(title: "Look", action: nil, keyEquivalent: "")
        let lookMenu = NSMenu()
        for l in Store.Look.allCases {
            let item = NSMenuItem(title: l.rawValue, action: #selector(setLook(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = l.rawValue
            item.state = store.look == l ? .on : .off
            lookMenu.addItem(item)
        }
        look.submenu = lookMenu
        menu.addItem(look)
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
        // Never asked for on its own: every new build would ask again.
        if !FocusWatch.permitted {
            let ask = NSMenuItem(title: "Allow Accessibility…", action: #selector(askAccessibility), keyEquivalent: "")
            ask.target = self
            menu.addItem(ask)
        }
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
    @objc func setLook(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let l = Store.Look(rawValue: raw) else { return }
        store.look = l
        rebuildMenu()
    }
    @objc func setSound(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let lvl = BirdCall.Level(rawValue: raw) else { return }
        BirdCall.level = lvl
        rebuildMenu()
        if lvl != .off { BirdCall.play("australian-magpie") }   // a sample at the new level
    }
    @objc func askAccessibility() { FocusWatch.requestPermission() }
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
