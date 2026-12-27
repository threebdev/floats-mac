import AppKit

// A round window above everything: on every Space and over full-screen apps, and clicking it never takes focus.
final class FloatPanel: NSPanel {
    // The window is the circle plus a margin for its shadow, as in the Windows version.
    static func outer(_ circle: CGFloat) -> CGFloat { circle + 2 * max(2, (circle / 12).rounded()) }

    init(size: CGFloat) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: size, height: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class ButtonView: NSView {
    private(set) var item: Item?    // nil = the hub
    weak var floater: Floater?
    var image: NSImage?
    var color: NSColor?

    // A changed name, icon or colour, without making a new window.
    func update(_ it: Item) {
        item = it; image = Actions.icon(it); color = NSColor(hex: it.color); needsDisplay = true
    }
    private var pressed = false, moved = false
    private var downAt = NSPoint.zero, originAt = NSPoint.zero

    init(item: Item?, floater: Floater) {
        self.item = item
        self.floater = floater
        super.init(frame: .zero)
        if let item {
            image = Actions.icon(item)
            color = NSColor(hex: item.color)
        } else {
            color = NSColor(srgbRed: 0.12, green: 0.16, blue: 0.23, alpha: 1)
            image = NSImage(systemSymbolName: "circle.grid.2x2.fill", accessibilityDescription: "Floats")
        }
        registerForDraggedTypes([.fileURL, .URL])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirty: NSRect) {
        let m = max(2, (bounds.width / 14).rounded())
        let r = bounds.insetBy(dx: m, dy: m)
        let circle = NSBezierPath(ovalIn: r)
        if let color { color.setFill(); circle.fill() }
        if item == nil, let image {                                   // the hub: white symbol on dark
            let s = r.width * 0.5
            let tinted = NSImage(size: image.size, flipped: false) { b in
                image.draw(in: b); NSColor.white.set(); b.fill(using: .sourceAtop); return true }
            tinted.draw(in: NSRect(x: r.midX - s / 2, y: r.midY - s / 2, width: s, height: s))
        } else if let image {
            if item?.icon != nil {                                    // your own picture: cropped round
                NSGraphicsContext.saveGraphicsState(); circle.addClip()
                let sc = max(r.width / image.size.width, r.height / image.size.height)
                let w = image.size.width * sc, h = image.size.height * sc
                image.draw(in: NSRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h))
                NSGraphicsContext.restoreGraphicsState()
            } else {                                                  // an app icon keeps its own shape
                image.draw(in: color == nil ? r : r.insetBy(dx: r.width * 0.16, dy: r.width * 0.16))
            }
        } else {                                                      // no icon: initials
            if color == nil { NSColor(srgbRed: 0.15, green: 0.39, blue: 0.92, alpha: 1).setFill(); circle.fill() }
            let words = (item?.name ?? "?").split(separator: " ")
            let text = words.prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
            let font = NSFont.systemFont(ofSize: r.width * (text.count > 1 ? 0.34 : 0.42), weight: .semibold)
            let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let sz = (text as NSString).size(withAttributes: a)
            (text as NSString).draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: a)
        }
        if pressed { NSColor.black.withAlphaComponent(0.25).setFill(); circle.fill() }
    }

    override func mouseDown(with e: NSEvent) {
        if e.modifierFlags.contains(.control) { floater?.showMenu(self, e); return }     // Control-click is a right-click
        downAt = NSEvent.mouseLocation; originAt = window?.frame.origin ?? .zero
        moved = false; pressed = true; needsDisplay = true
    }

    override func mouseDragged(with e: NSEvent) {
        guard let window, let floater, pressed || moved else { return }
        let p = NSEvent.mouseLocation
        if !moved && hypot(p.x - downAt.x, p.y - downAt.y) < 4 { return }
        if !moved { moved = true; pressed = false; needsDisplay = true; floater.dragStarted(self) }
        window.setFrameOrigin(NSPoint(x: originAt.x + p.x - downAt.x, y: originAt.y + p.y - downAt.y))
        floater.dragMoved(self)
    }

    override func mouseUp(with e: NSEvent) {
        let wasPressed = pressed
        pressed = false; needsDisplay = true
        if moved { moved = false; floater?.dragEnded(self) } else if wasPressed { floater?.clicked(self) }
    }

    override func rightMouseDown(with e: NSEvent) { floater?.showMenu(self, e) }

    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation {
        floater?.dropHover(onHub: item == nil); return .copy
    }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { floater?.dropHover(onHub: false); return .copy }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let urls = s.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        guard !urls.isEmpty, let floater else { return false }
        DispatchQueue.main.async { floater.dropped(urls) }     // adding rebuilds the window this drop came from
        return true
    }
}

// One button and where it is gliding to.
final class Btn {
    var item: Item
    let panel: FloatPanel, view: ButtonView
    var target = NSPoint.zero, targetAlpha: CGFloat = 0
    init(_ item: Item, _ panel: FloatPanel, _ view: ButtonView) { self.item = item; self.panel = panel; self.view = view }
}

// The hub and its buttons, which fan out around it while the pointer is on it.
final class Floater: NSObject, NSMenuDelegate {
    let store: Store
    var hub: FloatPanel!
    var buttons: [Btn] = []
    var expanded = false, dragging = false, menuOpen = false
    var dragged: Btn?                       // a button being dragged by hand (not animated)
    var animTimer: Timer?
    let bin = Bin()
    var seen = Date.distantPast
    var openedAt = Date.distantPast         // a click just after pointing opened the fan doesn't close it again
    var heldShut = false                    // closed by a click: pointing doesn't reopen it until the pointer leaves the hub
    var reach: CGFloat = 0
    var activeID: UUID?
    var ticks = 0
    let tip = Tip()
    let toast = Toast()
    var tipFor: NSWindow?, tipSince = Date()

    init(store: Store) {
        self.store = store
        super.init()
        makeHub()
        rebuild()
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(appChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        ws.addObserver(self, selector: #selector(appChanged), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        ws.addObserver(self, selector: #selector(appChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // .common: keeps running while a menu or a dialog is open
        RunLoop.main.add(Timer(timeInterval: 0.05, target: self, selector: #selector(tick), userInfo: nil, repeats: true), forMode: .common)
    }

    func makeHub() {
        let s = FloatPanel.outer(CGFloat(store.config.hubSize))
        hub?.orderOut(nil)
        hub = FloatPanel(size: s)
        hub.contentView = ButtonView(item: nil, floater: self)
        if let x = store.config.hubX, let y = store.config.hubY {
            hub.setFrameOrigin(NSPoint(x: x, y: y))
        } else if let v = NSScreen.main?.visibleFrame {           // the right-hand side, halfway down
            hub.setFrameOrigin(NSPoint(x: v.maxX - s - 8, y: v.midY - s / 2))
        }
        keepOnScreen()
        hub.orderFrontRegardless()
    }

    // After any change in the manager: new buttons, sizes and shortcut keys.
    func rebuild() {
        if hub.frame.width != FloatPanel.outer(CGFloat(store.config.hubSize)) {
            let c = center
            let s = FloatPanel.outer(CGFloat(store.config.hubSize))
            hub.setFrame(NSRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s), display: true)
            hub.contentView?.needsDisplay = true
            keepOnScreen()
        }
        // A button that is still there keeps its window (no flicker, an open fan stays open);
        // only new ones, or ones whose size changed, get a new window.
        var old = Dictionary(buttons.map { ($0.item.id, $0) }, uniquingKeysWith: { a, _ in a })
        buttons = store.config.items.map { it in
            let s = FloatPanel.outer(CGFloat(it.size ?? store.config.buttonSize))
            if let b = old.removeValue(forKey: it.id), b.panel.frame.width == s {
                if b.item != it { b.item = it; b.view.update(it) }
                return b
            }
            let p = FloatPanel(size: s)
            let v = ButtonView(item: it, floater: self)
            p.contentView = v
            return Btn(it, p, v)
        }
        old.values.forEach { $0.panel.orderOut(nil) }
        if let d = dragged, !buttons.contains(where: { $0 === d }) { dragged = nil }
        if AppDelegate.shared?.manager?.keyMonitor == nil { HotKeys.register(store.config.items) }
        watchActive(force: true)
        layout()
    }

    var center: CGPoint { CGPoint(x: hub.frame.midX, y: hub.frame.midY) }

    func area(_ p: CGPoint) -> CGRect {
        (NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main)?.visibleFrame ?? .zero
    }

    func keepOnScreen() {
        let f = hub.frame
        guard !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(f.insetBy(dx: f.width / 3, dy: f.height / 3)) }),
              let v = NSScreen.screens.first?.visibleFrame else { return }
        hub.setFrameOrigin(NSPoint(x: v.maxX - f.width - 8, y: v.midY - f.height / 2))
    }

    // A screen came or went: the hub goes back to your spot if that is there again, else to the main screen.
    @objc func screensChanged() {
        if !dragging, let x = store.config.hubX, let y = store.config.hubY { hub.setFrameOrigin(NSPoint(x: x, y: y)) }
        keepOnScreen(); layout()
    }

    // The button of the app in front stays out next to the hub.
    // Like Windows, it goes by the window you're using: once the app's windows are minimised or
    // hidden, its button tucks back in. While the fan is open nothing moves; it settles on closing.
    @objc func appChanged() { watchActive(force: true) }

    func watchActive(force: Bool = false) {
        guard let front = NSWorkspace.shared.frontmostApplication else { return }
        if front.processIdentifier == ProcessInfo.processInfo.processIdentifier { return }   // our own manager or alert
        var id: UUID?
        if let bid = front.bundleIdentifier, !front.isHidden, Actions.hasWindowOnScreen(front.processIdentifier) {
            id = buttons.first { Actions.bundleID($0.item) == bid }?.item.id ?? Actions.frontWebItem(front)
        }
        if id == activeID && !force { return }
        activeID = id
        if !expanded { layout() }
    }

    // Sets where each button should be; animate() glides them there. A new target simply replaces the old
    // one, so moving in and out quickly never leaves a button stuck out.
    func layout() {
        let c = center, a = area(c)
        let slots = expanded ? groupSlots(c, a) : []
        for (i, b) in buttons.enumerated() where b !== dragged {
            let w = b.panel.frame.width
            var t: CGPoint?
            if expanded { t = slots[i] } else if b.item.id == activeID && !(dragging && dragged == nil) { t = activeSpot(c, w, a) }
            if let t {
                if !b.panel.isVisible {                                   // it comes out from under the hub
                    b.panel.setFrameOrigin(NSPoint(x: c.x - w / 2, y: c.y - w / 2))
                    b.panel.alphaValue = 0
                    b.panel.orderFrontRegardless()
                }
                b.target = NSPoint(x: (t.x - w / 2).rounded(), y: (t.y - w / 2).rounded()); b.targetAlpha = 1
            } else {
                b.target = NSPoint(x: (c.x - w / 2).rounded(), y: (c.y - w / 2).rounded()); b.targetAlpha = 0
            }
        }
        hub.orderFrontRegardless()            // the buttons slide out from under the hub
        if animTimer == nil {
            let t = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(animate), userInfo: nil, repeats: true)
            RunLoop.main.add(t, forMode: .common)
            animTimer = t
        }
    }

    // Each frame, every moving button goes part of the way to its spot (ease-out), as in the Windows version.
    @objc func animate() {
        var busy = false
        for b in buttons where b.panel.isVisible && b !== dragged {
            let o = b.panel.frame.origin, al = b.panel.alphaValue
            let dx = b.target.x - o.x, dy = b.target.y - o.y, da = b.targetAlpha - al
            // The last couple of points snap: positions are rounded to pixels, so tiny steps would never land.
            let nx = abs(dx) < 2 ? b.target.x : o.x + dx * 0.4, ny = abs(dy) < 2 ? b.target.y : o.y + dy * 0.4
            let na = abs(da) < 0.05 ? b.targetAlpha : al + da * 0.4
            if nx != o.x || ny != o.y { b.panel.setFrameOrigin(NSPoint(x: nx, y: ny)) }
            b.panel.alphaValue = na
            if b.targetAlpha == 0 && na == 0 { b.panel.orderOut(nil); continue }
            if nx != b.target.x || ny != b.target.y || na != b.targetAlpha { busy = true }
        }
        if !busy { animTimer?.invalidate(); animTimer = nil }
    }

    // Fan closed: straight above the hub, or below it when the hub is in the top half of the screen.
    func activeSpot(_ c: CGPoint, _ w: CGFloat, _ a: CGRect) -> CGPoint {
        let away = hub.frame.width / 2 + w / 2 + 5
        return CGPoint(x: max(a.minX + w / 2, min(a.maxX - w / 2, c.x)), y: c.y > a.midY ? c.y - away : c.y + away)
    }

    // Where each button pops out, in manager order: rings around the hub that open away from the screen
    // edges (half a circle at the side, a quarter in a corner, all round in the open). When a ring is full
    // the next buttons go into a bigger ring. Worked out with y pointing down, as in the Windows original.
    func groupSlots(_ c: CGPoint, _ a: CGRect) -> [CGPoint] {
        let count = buttons.count
        guard count > 0 else { return [] }
        let hw = hub.frame.width
        let bw = buttons.map { $0.panel.frame.width }.max()!
        let half = Double(bw / 2), gap = 5.0, deg = Double.pi / 180
        let cx = Double(c.x), cy = Double(-c.y)
        let L = Double(a.minX), R = Double(a.maxX), T = Double(-a.maxY), B = Double(-a.minY)
        let mx = (L + R) / 2, my = (T + B) / 2
        let toMid = abs(mx - cx) + abs(my - cy) < Double(bw) ? 180 : atan2(my - cy, mx - cx) / deg
        var out: [CGPoint] = [], left = count, rad = Double(hw) / 2 + half + gap, rings = 0

        func room(_ rad: Double) -> (full: Bool, span: Double, mid: Double, need: Double, cap: Int) {
            var fits = [Bool](), full = true
            for d in 0..<360 {
                let x = cx + rad * cos(Double(d) * deg), y = cy + rad * sin(Double(d) * deg)
                let ok = x - half >= L && x + half <= R && y - half >= T && y + half <= B
                fits.append(ok); if !ok { full = false }
            }
            let need = 2 * asin(min(1, (Double(bw) + gap) / (2 * rad))) / deg
            if full { return (true, 360, 0, need, Int(360 / need)) }
            let z = fits.firstIndex(of: false)!
            var streak = 0, streakAt = 0, best = 0, bestAt = 0
            for k in 1...360 {
                if fits[(z + k) % 360] {
                    if streak == 0 { streakAt = z + k }
                    streak += 1
                    if streak > best { best = streak; bestAt = streakAt }
                } else { streak = 0 }
            }
            if best == 0 { return (false, 0, 0, need, 0) }
            return (false, Double(best - 1), Double(bestAt) + Double(best - 1) / 2, need, Int(Double(best - 1) / need) + 1)
        }

        while left > 0 && rings < 12 {
            rings += 1
            var rr = room(rad)
            if rr.cap < left {                    // would a slightly wider ring hold them all?
                var r2 = rad + 3
                while r2 <= rad * 1.35 { let t = room(r2); if t.cap >= left { rad = r2; rr = t; break }; r2 += 3 }
            }
            if rr.cap == 0 { rad += Double(bw) + gap; continue }
            var mid = rr.full ? toMid : rr.mid
            let n = min(left, rr.cap)
            let even = rr.full && (n == rr.cap || (out.isEmpty && n > 3))
            var s: Double
            if even { s = 360 / Double(n); mid = 270 + Double(n - 1) * s / 2 }
            else if rr.full { s = min(rr.need * 1.12, 360 / Double(n)) }
            else { s = n > 1 ? min(rr.need * 1.12, rr.span / Double(n - 1)) : 0 }
            var ring = (1...n).map { i -> CGPoint in
                let ang = (mid + (Double(i) - Double(n + 1) / 2) * s) * deg
                return CGPoint(x: cx + rad * cos(ang), y: cy + rad * sin(ang))
            }
            let upDown = abs(sin(mid * deg)) > abs(cos(mid * deg))       // a fan reads top first (or left first)
            if !even && n > 1 && (upDown ? ring[0].x > ring[n - 1].x : ring[0].y > ring[n - 1].y) { ring.reverse() }
            out += ring
            reach = CGFloat(rad + half)
            left -= n; rad += Double(bw) + gap
        }
        while out.count < count { out.append(CGPoint(x: cx, y: cy)) }
        return out.map { CGPoint(x: $0.x, y: -$0.y) }
    }

    // Ten times a second: open the fan while the pointer is on the hub, close it a moment after it leaves,
    // and show a button's name after a short hover.
    @objc func tick() {
        ticks += 1
        if ticks % 5 == 0 { watchActive() }
        let m = NSEvent.mouseLocation, now = Date()
        let down = NSEvent.pressedMouseButtons & 1 != 0
        let overHub = hub.frame.contains(m)
        let over = buttons.first { $0.panel.isVisible && $0.panel.alphaValue > 0.5 && $0.panel.frame.contains(m) }
        if !overHub { heldShut = false }
        if overHub && !expanded && !down && !dragging && !heldShut { expanded = true; seen = now; openedAt = now; layout() }
        if expanded {
            if menuOpen || dragging || overHub || over != nil || hypot(m.x - center.x, m.y - center.y) <= reach + 14 { seen = now }
            else if now.timeIntervalSince(seen) > 0.45 { expanded = false; layout() }
        }
        if let over, !down, !menuOpen {
            if tipFor !== over.panel { tipFor = over.panel; tipSince = now; tip.hide() }
            else if !tip.isVisible && now.timeIntervalSince(tipSince) > 0.3 {
                tip.show(over.item.name + (over.item.keyText.map { "   \($0)" } ?? ""), above: over.panel.frame)
            }
        } else if tipFor != nil { tipFor = nil; tip.hide() }
    }

    func clicked(_ v: ButtonView) {
        guard let item = v.item else { clickedHub(); return }
        tip.hide()
        if let b = buttons.first(where: { $0.view === v }) {
            b.panel.alphaValue = 0.6                                     // a brief dim, so the click is felt
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { if b.targetAlpha == 1 { b.panel.alphaValue = 1 } }
            if expanded {
                if (item.isApp || item.isWeb) && !Actions.isInFront(item) { activeID = item.id }   // coming forward: it stays out
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                    guard let self, self.expanded else { return }
                    self.expanded = false; self.layout()
                }
            }
        }
        Actions.click(item)
    }

    // A click on the hub opens the fan, or closes it (and it stays closed while the pointer rests there).
    func clickedHub() {
        let now = Date()
        if !expanded { expanded = true; heldShut = false; seen = now; openedAt = now; layout() }
        else if now.timeIntervalSince(openedAt) > 0.6 { expanded = false; heldShut = true; tip.hide(); layout() }
    }

    // The hub: moves and remembers the spot. A button: shows the bin; let go on the bin to remove it,
    // on another button's spot in the fan to swap the two, anywhere else and it slides back.
    func dragStarted(_ v: ButtonView) {
        dragging = true; tip.hide()
        if v.item == nil { expanded = false; layout(); return }
        dragged = buttons.first { $0.view === v }
        dragged?.panel.alphaValue = 1
        bin.show(on: area(NSEvent.mouseLocation))
        dragged?.panel.orderFrontRegardless()                  // above the bin, not under it
    }

    func saveHub() {
        store.config.hubX = Double(hub.frame.minX); store.config.hubY = Double(hub.frame.minY)
        store.save(notify: false)
    }

    func dragMoved(_ v: ButtonView) {
        guard dragged != nil else { return }
        let m = NSEvent.mouseLocation, a = area(m)
        if !a.contains(bin.panel.frame.origin) { bin.show(on: a); dragged?.panel.orderFrontRegardless() }   // dragged to another screen
        bin.highlight(bin.contains(m))
    }

    func dragEnded(_ v: ButtonView) {
        dragging = false
        let m = NSEvent.mouseLocation, overBin = bin.contains(m)
        bin.hide()
        guard let b = dragged else {                              // the hub
            keepOnScreen(); saveHub()
            layout(); return
        }
        dragged = nil
        if overBin {                                             // after this mouse-up is over: removing tears down this very window
            let id = b.item.id
            b.panel.orderOut(nil)
            DispatchQueue.main.async { self.remove(id) }
            return
        }
        if expanded, let i = buttons.firstIndex(where: { $0 === b }) {
            let slots = groupSlots(center, area(center))
            if let j = slots.indices.first(where: { $0 != i && hypot(slots[$0].x - m.x, slots[$0].y - m.y) < b.panel.frame.width / 2 }) {
                store.config.items.swapAt(i, j)
                store.save()                                    // the buttons keep their windows, in the new order
            }
        }
        seen = Date()
        layout()
    }

    // Right-click: this button's own commands, then the ones the menu-bar icon has too.
    func showMenu(_ v: ButtonView, _ e: NSEvent) {
        let m = NSMenu()
        func add(_ t: String, _ a: Selector, _ id: UUID? = nil) {
            let mi = m.addItem(withTitle: t, action: a, keyEquivalent: ""); mi.target = self; mi.representedObject = id
        }
        if let item = v.item {
            add(Actions.isInFront(item) ? "Minimise" : "Open", #selector(menuOpenItem(_:)), item.id)
            add("Edit This Button…", #selector(menuEdit(_:)), item.id)
            add("Remove from Floats", #selector(menuRemove(_:)), item.id)
        } else {
            add("Show the Buttons", #selector(menuShowFan))
            // The Dock can't hand its icons to other apps, so the app you're using can be added from here.
            if let front = NSWorkspace.shared.frontmostApplication, let u = front.bundleURL,
               front.processIdentifier != ProcessInfo.processInfo.processIdentifier, !store.contains(u.path) {
                let mi = m.addItem(withTitle: "Add “\(front.localizedName ?? u.lastPathComponent)” to Floats",
                                   action: #selector(menuAddApp(_:)), keyEquivalent: "")
                mi.target = self; mi.representedObject = u
            }
        }
        m.addItem(.separator())
        AppDelegate.shared.addCommonItems(m)
        m.delegate = self; menuOpen = true; tip.hide()
        NSMenu.popUpContextMenu(m, with: e, for: v)         // (opens upwards near the bottom of the screen)
    }

    // Comes before the chosen command runs, so a window that command opens doesn't hold the fan open.
    func menuDidClose(_ m: NSMenu) { menuOpen = false; seen = Date() }

    private func item(_ s: NSMenuItem) -> Item? { store.config.items.first { $0.id == s.representedObject as? UUID } }
    @objc func menuOpenItem(_ s: NSMenuItem) { if let it = item(s) { Actions.click(it) } }
    @objc func menuEdit(_ s: NSMenuItem) { if let it = item(s) { AppDelegate.shared.manager.show(select: it.id) } }
    @objc func menuRemove(_ s: NSMenuItem) { if let it = item(s) { remove(it.id) } }
    @objc func menuAddApp(_ s: NSMenuItem) { if let u = s.representedObject as? URL { store.add([u]) } }
    @objc func menuShowFan() { expanded = true; seen = Date(); layout() }

    // Takes a button off Floats (the app or file itself is never touched), with Undo for a few seconds.
    func remove(_ id: UUID) {
        let items = store.config.items
        if let mgr = AppDelegate.shared?.manager, mgr.selID == id, let k = items.firstIndex(where: { $0.id == id }) {
            mgr.selID = items.indices.contains(k + 1) ? items[k + 1].id : (k > 0 ? items[k - 1].id : nil)
        }
        guard let (it, i) = store.remove(id) else { return }
        toast.show("Removed “\(it.name)” from Floats", on: area(NSEvent.mouseLocation),
                   undo: { [weak self] in self?.store.restore(it, at: i) },
                   done: { [weak self] in self?.store.deleteIcon(it.icon) })
    }

    // Something dragged in from Finder or a browser: the fan opens so it can go on any button.
    func dropHover(onHub: Bool) {
        if onHub && !expanded { expanded = true; layout() }
        seen = Date()
    }

    func dropped(_ urls: [URL]) {
        if store.add(urls) == 0 { toast.show("Already in Floats", on: area(NSEvent.mouseLocation)) }
    }

    // The hub back to its first spot: the right-hand side of the main screen.
    func resetHub() {
        store.config.hubX = nil; store.config.hubY = nil; store.save(notify: false)
        if let v = NSScreen.screens.first?.visibleFrame {
            hub.setFrameOrigin(NSPoint(x: v.maxX - hub.frame.width - 8, y: v.midY - hub.frame.height / 2))
        }
        expanded = false; layout()
    }
}

// A button's name, shown above it after a short hover.
final class Tip {
    let panel = FloatPanel(size: 10)
    let label = NSTextField(labelWithString: "")
    var isVisible: Bool { panel.isVisible }

    init() {
        panel.hasShadow = true
        panel.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        let bg = NSView()
        bg.wantsLayer = true
        bg.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.9).cgColor
        bg.layer?.cornerRadius = 6
        label.textColor = .white
        label.font = .systemFont(ofSize: 12, weight: .medium)
        bg.addSubview(label)
        panel.contentView = bg
        panel.ignoresMouseEvents = true
    }

    func show(_ text: String, above f: NSRect) {
        label.stringValue = text
        label.sizeToFit()
        let w = label.frame.width + 16, h = label.frame.height + 8
        label.setFrameOrigin(NSPoint(x: 8, y: 4))
        let a = (NSScreen.screens.first { $0.frame.contains(NSPoint(x: f.midX, y: f.midY)) } ?? NSScreen.main)?.visibleFrame ?? .infinite
        let y = f.maxY + 4 + h <= a.maxY ? f.maxY + 4 : f.minY - 4 - h          // below the button at the top of the screen
        let x = max(a.minX + 2, min(a.maxX - w - 2, f.midX - w / 2))
        panel.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}

// The bin at the bottom of the screen, only while a button is dragged. The pointer goes straight through it.
final class Bin {
    let panel = FloatPanel(size: 64)
    let view = NSImageView()
    init() {
        panel.ignoresMouseEvents = true
        let bg = NSView(); bg.wantsLayer = true
        bg.layer?.cornerRadius = 32
        panel.contentView = bg
        view.image = NSImage(systemSymbolName: "trash.fill", accessibilityDescription: "Remove")
        view.contentTintColor = .white
        view.imageScaling = .scaleProportionallyUpOrDown
        view.frame = NSRect(x: 18, y: 18, width: 28, height: 28)
        bg.addSubview(view)
        highlight(false)
    }
    func show(on a: CGRect) {
        panel.setFrameOrigin(NSPoint(x: a.midX - 32, y: a.minY + 24))
        highlight(false); panel.orderFrontRegardless()
    }
    func hide() { panel.orderOut(nil) }
    func contains(_ p: NSPoint) -> Bool { panel.isVisible && panel.frame.insetBy(dx: -12, dy: -12).contains(p) }
    func highlight(_ on: Bool) {
        panel.contentView?.layer?.backgroundColor = (on ? NSColor.systemRed : NSColor(white: 0.15, alpha: 0.85)).cgColor
    }
}

// A short message at the bottom of the screen for a few seconds, with Undo when there is something to undo.
final class Toast: NSObject {
    let panel = FloatPanel(size: 10)
    let label = NSTextField(labelWithString: "")
    let undoLabel = NSTextField(labelWithString: "Undo")
    private var undo: (() -> Void)?, done: (() -> Void)?
    private var timer: Timer?

    override init() {
        super.init()
        panel.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        let bg = ClickView(); bg.wantsLayer = true
        bg.onClick = { [weak self] in self?.undoClicked() }
        bg.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.94).cgColor
        bg.layer?.cornerRadius = 10
        label.textColor = .white
        label.font = .systemFont(ofSize: 13, weight: .medium)
        // Own colours: a standard button is drawn faded in a window that is never active, so it can't be seen here.
        undoLabel.textColor = NSColor(srgbRed: 0.45, green: 0.75, blue: 1, alpha: 1)
        undoLabel.font = .systemFont(ofSize: 13, weight: .bold)
        bg.addSubview(label); bg.addSubview(undoLabel)
        panel.contentView = bg
    }

    func show(_ text: String, on a: CGRect, undo: (() -> Void)? = nil, done: (() -> Void)? = nil) {
        end()                                               // an earlier message ends (and is kept) first
        self.undo = undo; self.done = done
        label.stringValue = text; label.sizeToFit()
        undoLabel.isHidden = undo == nil; undoLabel.sizeToFit()
        let pad: CGFloat = 14, h: CGFloat = 40
        let bw = undo == nil ? 0 : undoLabel.frame.width + 16
        let w = label.frame.width + bw + 2 * pad
        label.setFrameOrigin(NSPoint(x: pad, y: (h - label.frame.height) / 2))
        undoLabel.setFrameOrigin(NSPoint(x: pad + label.frame.width + 16, y: (h - undoLabel.frame.height) / 2))
        panel.setFrame(NSRect(x: a.midX - w / 2, y: a.minY + 100, width: w, height: h), display: true)
        panel.orderFrontRegardless()
        let t = Timer(timeInterval: undo == nil ? 2.5 : 6, target: self, selector: #selector(timeUp), userInfo: nil, repeats: false)
        RunLoop.main.add(t, forMode: .common); timer = t
    }

    @objc private func timeUp() { end() }

    private func undoClicked() {
        guard let u = undo else { return }
        undo = nil; done = nil; finish()
        u()
    }

    func end() { let d = done; done = nil; undo = nil; finish(); d?() }

    private func finish() { timer?.invalidate(); timer = nil; panel.orderOut(nil) }
}

// The whole message is one click target, and works on the first click in a window that never becomes active.
final class ClickView: NSView {
    var onClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { super.hitTest(p) == nil ? nil : self }
    override func mouseDown(with e: NSEvent) {}
    override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { onClick?() } }
}
