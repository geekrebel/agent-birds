import AppKit
import Combine
import SwiftUI

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { true }   // needed for context menus
    override var canBecomeMain: Bool { false }
    /// The empty space for the top pet's bubble may reach past the menu bar. Left alone,
    /// macOS would push a tall column down to the bottom of the screen to make it fit.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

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

extension Notification.Name {
    static let openAgentBirdsSettings = Notification.Name("com.agentbirds.openSettings")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var panel: PetPanel!
    var statusItem: NSStatusItem!
    var settings: NSWindow?
    /// How far you dragged the pets from their usual place; kept over restarts.
    var moved = CGSize(width: UserDefaults.standard.double(forKey: "movedX"), height: UserDefaults.standard.double(forKey: "movedY"))
    /// The screen you dragged them to; nil is the main one (with the menu bar). They only change screens when you drag them.
    var screenId = UserDefaults.standard.string(forKey: "screen")
    var dragOrigin = NSPoint.zero
    var scaleBefore = 1.0
    /// While resizing near the left edge: where the column's left side stays put.
    var resizeLeft: CGFloat?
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
            self.dragOrigin = NSPoint(x: self.columnX, y: self.panel.frame.minY)
        }
        panel.onDrag = { [weak self] in self?.drag($0) }
        panel.onHandle = { [weak self] in self?.isOnHandle($0) ?? false }
        panel.onResizeStart = { [weak self] in self?.startResize() }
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

        let close = NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        edit.addItem(close)

        Prefs.shared.objectWillChange.sink { [weak self] _ in
            // After the new value is in place.
            DispatchQueue.main.async {
                guard let self, !self.panel.dragging else { return }   // `resize` does its own layout
                self.store.reload()
                self.layout()
            }
        }.store(in: &bag)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(openSettings), name: .openAgentBirdsSettings, object: nil)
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
        // Column on the right edge; the lowest pet sits 10% of the screen up from the bottom.
        if let screen = petScreen {
            let vf = screen.visibleFrame
            let fit = max(1, Int((vf.maxY - bottomY(screen) - 68) / petRowHeight))
            if store.maxVisible != fit { store.maxVisible = fit }
        }
        let n = min(store.visible.count, store.maxVisible)
        let count = store.attentionCount
        statusItem.button?.title = count > 0 ? "🐦 \(count)" : "🐦"
        if menu { rebuildMenu() }
        guard n > 0, !hidden, !store.muted, let screen = petScreen else { panel.orderOut(nil); return }
        let vf = screen.visibleFrame
        if store.tucked {
            // The tab stays on the screen edge, level with where the pets were.
            let y = min(max(bottomY(screen) + offset.height, vf.minY + 4), vf.maxY - tabSize.height)
            panel.setFrame(NSRect(x: vf.maxX - tabSize.width, y: y, width: tabSize.width, height: tabSize.height), display: true)
            panel.orderFrontRegardless()
            return
        }
        let height = CGFloat(n) * petRowHeight + bubbleOverhang
        panel.setFrame(NSRect(origin: place(height, screen), size: CGSize(width: panelWidth, height: height)), display: true)
        panel.orderFrontRegardless()
    }

    /// A name for a display that stays the same when it's unplugged and plugged back in.
    static func id(_ screen: NSScreen) -> String? {
        guard let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// The screen you dragged them to, if it's connected.
    var chosenScreen: NSScreen? { screenId.flatMap { id in NSScreen.screens.first { Self.id($0) == id } } }
    /// The screen they stand on. Not `NSScreen.main`: that is wherever you're typing.
    var petScreen: NSScreen? { chosenScreen ?? NSScreen.screens.first }
    /// While their screen is unplugged they wait in the main screen's corner.
    var offset: CGSize { screenId != nil && chosenScreen == nil ? .zero : moved }

    /// Follow the pointer, onto another screen too.
    func drag(_ d: CGSize) {
        let p = panel.pointer()
        guard !store.tucked, let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) ?? petScreen else { return }
        screenId = screen == NSScreen.screens.first ? nil : Self.id(screen)
        let home = home(screen)
        moved = CGSize(width: dragOrigin.x + d.width - home.x, height: dragOrigin.y + d.height - home.y)
        panel.setFrameOrigin(place(panel.frame.height, screen))
        panel.contentView?.layoutSubtreeIfNeeded()   // changing sides: move the pets along with the window
    }

    /// Left side of the column of pets (the window is wider: it has room for a bubble).
    var columnX: CGFloat { store.flipped ? panel.frame.minX : panel.frame.maxX - petColumnWidth }

    /// Where the pets stand until you drag them: the bottom left of their column.
    func home(_ screen: NSScreen) -> NSPoint {
        NSPoint(x: screen.visibleFrame.maxX - petColumnWidth - 2, y: bottomY(screen))
    }

    /// The window's corner for where they stand now: pets always whole on the screen, with
    /// room for a bubble on the left, or on the right when there isn't enough on the left.
    func place(_ height: CGFloat, _ screen: NSScreen) -> NSPoint {
        let vf = screen.visibleFrame, home = home(screen)
        let column = max(min(home.x + offset.width, vf.maxX - petColumnWidth), vf.minX)
        let bubbleRoom = panelWidth - petColumnWidth
        let flipped = column - bubbleRoom < vf.minX
        if store.flipped != flipped { store.flipped = flipped }
        let x = flipped ? column : column - bubbleRoom
        let y = max(min(home.y + offset.height, vf.maxY - (height - bubbleOverhang) - 4), vf.minY + 4)
        // Room for the top pet's bubble; near the top of the screen its text gets shorter.
        let room = min(bubbleOverhang, vf.maxY - (y + height - bubbleOverhang))
        if store.headroom != room { store.headroom = room }
        return NSPoint(x: x, y: y)
    }

    func saveMoved() {
        UserDefaults.standard.set(moved.width, forKey: "movedX")
        UserDefaults.standard.set(moved.height, forKey: "movedY")
        UserDefaults.standard.set(screenId, forKey: "screen")
        layout()
    }

    /// The top corner of any pet's spot, on the side its bubble opens.
    func isOnHandle(_ p: NSPoint) -> Bool {
        let f = panel.frame, row = petRowHeight
        guard !store.tucked, f.contains(p) else { return false }
        let fromBottom = floor((p.y - f.minY) / row)
        guard Int(fromBottom) < min(store.visible.count, store.maxVisible) else { return false }
        let left = store.flipped ? f.minX + petColumnWidth - handleSize : columnX, top = f.minY + (fromBottom + 1) * row
        return p.x >= left && p.x <= left + handleSize && p.y >= top - handleSize
    }

    func startResize() {
        scaleBefore = Prefs.shared.scale
        resizeLeft = store.flipped ? columnX : nil
    }

    /// Up and toward the bubble's side is bigger, the other way is smaller.
    func resize(_ d: CGSize) {
        let s = scaleBefore + Double(d.height + (resizeLeft == nil ? -d.width : d.width)) / 2 / 96
        Prefs.shared.scale = min(max(s, Prefs.scales.lowerBound), Prefs.scales.upperBound)
        if let left = resizeLeft, let screen = petScreen { moved.width = left - home(screen).x }
        layout(menu: false)
    }

    @objc func normalSize() { Prefs.shared.scale = 1 }

    @objc func moveHome() { moved = .zero; screenId = nil; saveMoved() }

    func bottomY(_ screen: NSScreen) -> CGFloat {
        max(screen.visibleFrame.minY + 4, screen.frame.minY + screen.frame.height * 0.10)
    }

    /// Hover = pointer over a pet or its label; it stays while the pointer moves
    /// sideways onto that pet's bubble (so the bubble can be read and clicked).
    func updateHover() {
        var id: String? = nil
        let f = panel.frame
        let m = NSEvent.mouseLocation
        if panel.isVisible, !store.tucked, !panel.dragging, f.contains(m) {
            let shown = Array(store.visible.prefix(store.maxVisible))
            // Rows are laid out top-down from the first pet, bottom row on the panel's bottom edge.
            let fromBottom = Int(floor((m.y - f.minY) / petRowHeight))
            let idx = shown.count - 1 - fromBottom
            let onPet = m.x >= columnX && m.x <= columnX + petColumnWidth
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
        if moved != .zero || screenId != nil {
            let back = NSMenuItem(title: "Move pets back to the corner", action: #selector(moveHome), keyEquivalent: "")
            back.target = self
            menu.addItem(back)
        }
        if Prefs.shared.scale != 1 {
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
        let prefs = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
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
        Prefs.shared.sound = lvl
        rebuildMenu()
        store.sampleCall()   // at the new level
    }
    @objc func openSettings() {
        Decks.shared.refresh()
        if settings == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Agent Birds Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(store: store) { [weak self] in self?.moveHome() })
            w.setContentSize(NSSize(width: 440, height: 640))
            w.center()
            settings = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
        settings?.orderFrontRegardless()   // macOS may refuse to bring the app forward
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
