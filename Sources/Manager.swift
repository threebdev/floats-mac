import AppKit
import Carbon
import ServiceManagement
import UniformTypeIdentifiers

// The manager: the list of buttons on the left, the chosen button's settings on the right,
// sizes and start at login below.
final class Manager: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let store: Store
    var window: NSWindow!
    let table = NSTableView()
    let nameF = NSTextField(), opensF = NSTextField(), sizeF = NSTextField()
    let colorWell = NSColorWell(style: .minimal)
    let noCircle = NSButton(checkboxWithTitle: "No circle", target: nil, action: nil)
    let keyBtn = NSButton(title: "Record…", target: nil, action: nil)
    let iconPreview = NSImageView()
    let defSizeF = NSTextField(), hubSizeF = NSTextField()
    let loginBox = NSButton(checkboxWithTitle: "Start Floats at login", target: nil, action: nil)
    let axLabel = NSTextField(labelWithString: "")
    let axBtn = NSButton(title: "Allow…", target: nil, action: nil)
    var form: NSView!
    var keyMonitor: Any?
    var addBtn: NSButton!
    var selID: UUID?                // the chosen button, kept by id so changes elsewhere don't move it
    private var reloading = false
    private var shownID: UUID?      // whose settings are in the fields now

    init(store: Store) { self.store = store; super.init() }

    var items: [Item] { store.config.items }
    var sel: Int? { let r = table.selectedRow; return r >= 0 && r < items.count ? r : nil }

    func show(select id: UUID? = nil) {
        if window == nil { build() }
        commit()
        if store.useWebApps() { store.save() }
        if let id { selID = id }
        reload()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action); b.bezelStyle = .rounded; return b
    }
    private func label(_ s: String) -> NSTextField { let l = NSTextField(labelWithString: s); l.alignment = .right; return l }
    private func field(_ f: NSTextField, _ action: Selector, width: CGFloat? = nil) -> NSTextField {
        f.target = self; f.action = action; f.cell?.sendsActionOnEndEditing = true
        if let width { f.widthAnchor.constraint(equalToConstant: width).isActive = true }
        return f
    }

    func build() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 440),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Floats"
        window.isReleasedWhenClosed = false
        window.delegate = self

        // The list
        let col = NSTableColumn(identifier: .init("b")); col.width = 230
        table.addTableColumn(col)
        table.headerView = nil
        table.rowHeight = 30
        table.dataSource = self; table.delegate = self
        table.registerForDraggedTypes([.fileURL, .URL])
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.widthAnchor.constraint(equalToConstant: 250).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 250).isActive = true

        let add = button("Add…", #selector(addMenu(_:))); addBtn = add
        let rows = NSStackView(views: [add, button("Remove", #selector(removeItem)), button("↑", #selector(up)), button("↓", #selector(down))])
        let left = NSStackView(views: [scroll, rows]); left.orientation = .vertical; left.alignment = .leading

        // The chosen button
        opensF.lineBreakMode = .byTruncatingMiddle
        colorWell.target = self; colorWell.action = #selector(colorChanged)
        colorWell.isContinuous = false                      // one change when you let go, not dozens while dragging
        noCircle.target = self; noCircle.action = #selector(colorChanged)
        keyBtn.target = self; keyBtn.action = #selector(recordKey)
        iconPreview.widthAnchor.constraint(equalToConstant: 40).isActive = true
        iconPreview.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let grid = NSGridView(views: [
            [label("Name:"), field(nameF, #selector(nameChanged), width: 300)],
            [label("Opens:"), NSStackView(views: [field(opensF, #selector(opensChanged), width: 220), button("Choose…", #selector(chooseTarget))])],
            [label("Icon:"), NSStackView(views: [iconPreview, button("Choose…", #selector(chooseIcon)), button("Default", #selector(defaultIcon))])],
            [label("Colour:"), NSStackView(views: [colorWell, noCircle])],
            [label("Size:"), NSStackView(views: [field(sizeF, #selector(sizeChanged), width: 50), NSTextField(labelWithString: "points (empty = default)")])],
            [label("Shortcut:"), NSStackView(views: [keyBtn, button("Clear", #selector(clearKey))])],
        ])
        grid.rowSpacing = 10; grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 0).width = 70; grid.column(at: 1).width = 320        // fixed, so nothing moves as texts change
        grid.rowAlignment = .none; grid.yPlacement = .center
        for i in 0..<grid.numberOfRows { grid.row(at: i).height = i == 2 ? 40 : 26 }   // else they stretch; 2 = the icon
        form = grid

        let top = NSStackView(views: [left, grid]); top.alignment = .top; top.spacing = 20

        // Everything
        axBtn.target = self; axBtn.action = #selector(allowAX)
        loginBox.target = self; loginBox.action = #selector(loginChanged)
        let sizes = NSStackView(views: [NSTextField(labelWithString: "Default button size:"), field(defSizeF, #selector(defaultsChanged), width: 50),
                                        NSTextField(labelWithString: "Hub size:"), field(hubSizeF, #selector(defaultsChanged), width: 50)])
        let ax = NSStackView(views: [axLabel, axBtn])
        let bottom = NSStackView(views: [sizes, loginBox, ax]); bottom.orientation = .vertical; bottom.alignment = .leading

        let all = NSStackView(views: [top, bottom]); all.orientation = .vertical; all.alignment = .leading; all.spacing = 16
        all.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        window.contentView = all
        window.setContentSize(all.fittingSize)              // no spare room to spread the rows over
        window.center()
    }

    func reload() {
        guard window != nil else { return }
        reloading = true
        table.reloadData()
        let row = items.firstIndex { $0.id == selID } ?? (items.isEmpty ? nil : 0)
        if let row { table.selectRowIndexes([row], byExtendingSelection: false); table.scrollRowToVisible(row) }
        else { table.deselectAll(nil) }
        reloading = false
        selID = sel.map { items[$0].id }
        fill()
    }

    // A field being typed in is left alone, so a refresh never throws away what you're typing.
    private func put(_ f: NSTextField, _ v: String) { if f.currentEditor() == nil { f.stringValue = v } }

    func fill() {
        put(defSizeF, String(Int(store.config.buttonSize)))
        put(hubSizeF, String(Int(store.config.hubSize)))
        loginBox.state = SMAppService.mainApp.status == .enabled ? .on : .off
        let ok = AXIsProcessTrusted()
        axLabel.stringValue = ok ? "Minimising apps: allowed (Accessibility)." : "To minimise apps, Floats needs Accessibility permission. Without it, apps are hidden instead."
        axBtn.isHidden = ok
        let id = sel.map { items[$0].id }
        if id != shownID {                                  // typed or being recorded for another button
            shownID = id
            [nameF, opensF, sizeF].forEach { $0.abortEditing() }
            stopRecording()
        }
        guard let i = sel else { form.isHidden = true; return }
        form.isHidden = false
        let it = items[i]
        put(nameF, it.name)
        put(opensF, it.target)
        iconPreview.image = Actions.icon(it)
        noCircle.state = it.color == nil ? .on : .off
        colorWell.color = NSColor(hex: it.color) ?? NSColor(srgbRed: 0.15, green: 0.39, blue: 0.92, alpha: 1)
        put(sizeF, it.size.map { String(Int($0)) } ?? "")
        sizeF.placeholderString = String(Int(store.config.buttonSize))
        keyBtn.title = it.keyText ?? "Record…"
    }

    func windowDidBecomeKey(_ n: Notification) { fill() }
    func windowDidResignKey(_ n: Notification) { stopRecording(); window.makeFirstResponder(nil) }   // keeps what was typed
    func windowWillClose(_ n: Notification) { stopRecording() }

    // MARK: list
    func numberOfRows(in t: NSTableView) -> Int { items.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let it = items[row]
        let img = NSImageView(image: Actions.icon(it) ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)!)
        img.widthAnchor.constraint(equalToConstant: 22).isActive = true
        img.heightAnchor.constraint(equalToConstant: 22).isActive = true
        let name = NSTextField(labelWithString: it.name + (it.keyText.map { "   \($0)" } ?? ""))
        name.lineBreakMode = .byTruncatingTail
        let s = NSStackView(views: [img, name]); s.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        return s
    }
    func tableViewSelectionDidChange(_ n: Notification) {
        guard !reloading else { return }
        selID = sel.map { items[$0].id }
        stopRecording(); fill()
    }
    func tableView(_ t: NSTableView, validateDrop info: NSDraggingInfo, proposedRow r: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation { .copy }
    func tableView(_ t: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        DispatchQueue.main.async { if self.store.add(urls) > 0 { self.selectLast() } }
        return true
    }

    func change(_ f: (inout Item) -> Void) {
        guard let i = sel else { return }
        var it = store.config.items[i]; f(&it)
        if it == store.config.items[i] { fill(); return }                   // show what is really saved
        if it.target != store.config.items[i].target { Actions.learned[it.id] = nil }   // its window showed the old address
        store.config.items[i] = it; store.save()
    }

    func showAddMenu() { addMenu(addBtn) }

    @objc func addMenu(_ sender: NSButton) {
        let m = NSMenu()
        m.addItem(withTitle: "App…", action: #selector(addApp), keyEquivalent: "").target = self
        m.addItem(withTitle: "File or Folder…", action: #selector(addFile), keyEquivalent: "").target = self
        m.addItem(withTitle: "Web Address…", action: #selector(addWeb), keyEquivalent: "").target = self
        m.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    private func pick(apps: Bool, dir: String? = nil) -> [URL] {
        let p = NSOpenPanel()
        p.canChooseDirectories = !apps; p.canChooseFiles = true; p.allowsMultipleSelection = true
        p.treatsFilePackagesAsDirectories = false
        if apps { p.allowedContentTypes = [.application] }
        p.directoryURL = URL(fileURLWithPath: dir ?? "/Applications")
        return p.runModal() == .OK ? p.urls : []
    }

    @objc func addApp() {
        let m = NSMenu()
        // Web apps installed from Chrome are listed first, then any other app.
        for w in WebApps.all() where !store.contains(w.path) {
            let name = ((w.path as NSString).lastPathComponent as NSString).deletingPathExtension
            let mi = m.addItem(withTitle: name, action: #selector(addPath(_:)), keyEquivalent: "")
            mi.target = self; mi.representedObject = w.path
            mi.image = NSWorkspace.shared.icon(forFile: w.path); mi.image?.size = NSSize(width: 16, height: 16)
        }
        if m.items.isEmpty { addOtherApp(); return }
        m.addItem(.separator())
        m.addItem(withTitle: "Other App…", action: #selector(addOtherApp), keyEquivalent: "").target = self
        m.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
    @objc func addPath(_ s: NSMenuItem) { if let p = s.representedObject as? String, store.add([URL(fileURLWithPath: p)]) > 0 { selectLast() } }
    @objc func addOtherApp() { if store.add(pick(apps: true)) > 0 { selectLast() } }
    @objc func addFile() { if store.add(pick(apps: false, dir: NSHomeDirectory())) > 0 { selectLast() } }

    @objc func addWeb() {
        let a = NSAlert()
        a.messageText = "Add a web address"
        a.informativeText = "If it is installed as a Chrome web app, the button opens that app."
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24)); f.placeholderString = "https://"
        a.accessoryView = f
        a.addButton(withTitle: "Add"); a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let s = Item.target(typed: f.stringValue)
        if let u = URL(string: s), u.host?.isEmpty == false || s.hasPrefix("mailto:") || s.hasPrefix("tel:") {
            if store.add([u]) > 0 { selectLast() } else { tell("That address is already in Floats", u.absoluteString) }
        } else { tell("That isn’t a web address", s) }
    }

    private func tell(_ t: String, _ info: String) {
        let a = NSAlert(); a.messageText = t; a.informativeText = info; a.runModal()
    }

    // Finishes what is being typed or recorded, for the button it belongs to, before another one is chosen.
    // (Clicking a button such as Add or Remove doesn't end typing by itself.)
    func commit() { stopRecording(); window?.makeFirstResponder(nil) }

    func selectLast() { commit(); if !items.isEmpty { table.selectRowIndexes([items.count - 1], byExtendingSelection: false); table.scrollRowToVisible(items.count - 1) } }

    @objc func removeItem() {
        commit()
        guard let i = sel else { return }
        AppDelegate.shared.floater.remove(items[i].id)       // with Undo, like the bin; the next one gets selected
    }
    @objc func up() { moveBy(-1) }
    @objc func down() { moveBy(1) }
    func moveBy(_ d: Int) {
        guard let i = sel, i + d >= 0, i + d < items.count else { return }
        store.config.items.swapAt(i, i + d); store.save()   // the selection follows the button
    }

    // MARK: the chosen button
    @objc func nameChanged() { let s = nameF.stringValue; change { if !s.isEmpty { $0.name = s } } }
    @objc func opensChanged() { let s = Item.target(typed: opensF.stringValue); change { if !s.isEmpty { $0.target = s } } }
    @objc func chooseTarget() {
        let p = NSOpenPanel(); p.canChooseDirectories = true
        if p.runModal() == .OK, let u = p.url { change { $0.target = u.path } }
    }
    @objc func chooseIcon() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]
        guard p.runModal() == .OK, let u = p.url, let id = sel.map({ items[$0].id }) else { return }
        let dir = Store.dir.appendingPathComponent("icons")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // A new name each time, so the button redraws and the old picture can go.
        let dest = dir.appendingPathComponent("\(id.uuidString)-\(Int(Date().timeIntervalSince1970)).\(u.pathExtension)")
        guard (try? FileManager.default.copyItem(at: u, to: dest)) != nil else { return }
        let old = items.first { $0.id == id }?.icon
        change { $0.icon = dest.path }
        store.deleteIcon(old)
    }
    @objc func defaultIcon() {
        let old = sel.map { items[$0].icon } ?? nil
        change { $0.icon = nil }
        store.deleteIcon(old)
    }
    @objc func colorChanged(_ sender: Any) {
        if (sender as? NSColorWell) != nil { noCircle.state = .off }
        let hex = noCircle.state == .on ? nil : colorWell.color.hex
        change { $0.color = hex }
    }
    @objc func sizeChanged() {
        let v = Double(sizeF.stringValue).map { min(160, max(24, $0)) }
        change { $0.size = v }
    }

    @objc func defaultsChanged() {
        if let v = Double(defSizeF.stringValue) { store.config.buttonSize = min(160, max(24, v)) }
        if let v = Double(hubSizeF.stringValue) { store.config.hubSize = min(160, max(24, v)) }
        store.save()
    }

    @objc func loginChanged() {
        do {
            if loginBox.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let a = NSAlert(error: error); a.runModal()
        }
        fill()
    }

    @objc func allowAX() { Actions.openAccessibilitySettings() }

    // MARK: shortcut keys
    @objc func recordKey() {
        if keyMonitor != nil { stopRecording(); return }
        keyBtn.title = "Type the keys…"
        HotKeys.register([])                            // so the keys being typed don't fire
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            if e.keyCode == UInt16(kVK_Escape) { self.stopRecording(); return nil }
            let f = e.modifierFlags.intersection([.command, .option, .control, .shift])
            let fKey = Manager.fKeys[e.keyCode]
            guard fKey != nil || !f.intersection([.option, .control]).isEmpty else { NSSound.beep(); return nil }   // needs ⌃ or ⌥
            var mods: UInt32 = 0, text = ""
            if f.contains(.control) { mods |= UInt32(controlKey); text += "⌃" }
            if f.contains(.option) { mods |= UInt32(optionKey); text += "⌥" }
            if f.contains(.shift) { mods |= UInt32(shiftKey); text += "⇧" }
            if f.contains(.command) { mods |= UInt32(cmdKey); text += "⌘" }
            text += fKey ?? Manager.keyName(e.keyCode)
            let code = UInt32(e.keyCode)
            let me = self.sel.map { self.items[$0].id }
            if let other = self.items.first(where: { $0.id != me && $0.keyCode == code && $0.keyMods == mods }) {
                NSSound.beep(); self.keyBtn.title = "Used by \(other.name)"; return nil      // still recording: try another
            }
            self.stopRecording()
            self.change { $0.keyCode = code; $0.keyMods = mods; $0.keyText = text }
            return nil
        }
    }

    func stopRecording() {
        guard let m = keyMonitor else { return }
        NSEvent.removeMonitor(m); keyMonitor = nil
        HotKeys.register(items)
        fill()
    }

    @objc func clearKey() { stopRecording(); change { $0.keyCode = nil; $0.keyMods = nil; $0.keyText = nil } }

    static let fKeys: [UInt16: String] = [122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
                                          100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13",
                                          107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19"]
    // Keys that type nothing you could read.
    static let named: [UInt16: String] = [36: "↩", 76: "⌤", 48: "⇥", 49: "Space", 51: "⌫", 117: "⌦", 53: "⎋", 123: "←", 124: "→",
                                          125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "PageUp", 121: "PageDown"]

    // The key's character on the current keyboard layout, without modifiers.
    static func keyName(_ code: UInt16) -> String {
        if let n = named[code] { return n }
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return "#\(code)" }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var dead: UInt32 = 0, len = 0
        var chars = [UniChar](repeating: 0, count: 4)
        data.withUnsafeBytes { raw in
            _ = UCKeyTranslate(raw.bindMemory(to: UCKeyboardLayout.self).baseAddress, code, UInt16(kUCKeyActionDisplay), 0,
                               UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
        }
        let s = String(utf16CodeUnits: chars, count: len).uppercased()
        let odd = CharacterSet.controlCharacters.union(.whitespacesAndNewlines).union(CharacterSet(charactersIn: "\u{E000}"..."\u{F8FF}"))
        return s.isEmpty || s.unicodeScalars.contains(where: odd.contains) ? "#\(code)" : s
    }
}
