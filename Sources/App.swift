import AppKit
import ApplicationServices
import ServiceManagement

// One button: an app, file, folder or web address.
struct Item: Codable, Equatable {
    var id = UUID()
    var name: String
    var target: String              // a path, or a web address
    var icon: String? = nil         // a picture you chose (copied into Floats' own folder)
    var color: String? = nil        // circle behind the icon, "RRGGBB"; nil = none
    var size: Double? = nil         // nil = the default size
    var keyCode: UInt32? = nil      // shortcut key (Carbon key code and modifiers)
    var keyMods: UInt32? = nil
    var keyText: String? = nil

    var url: URL {
        if let u = URL(string: target), let s = u.scheme, s.count > 1, s != "file" { return u }
        return URL(fileURLWithPath: (target as NSString).expandingTildeInPath)
    }
    // What you typed under Opens: a path stays a path, "www.site.com" becomes a web address.
    static func target(typed t: String) -> String {
        let s = t.trimmingCharacters(in: .whitespaces)
        if let u = URL(string: s), u.isFileURL { return u.path }
        if s.isEmpty || s.hasPrefix("/") || s.hasPrefix("~") || s.contains("://") || s.hasPrefix("mailto:") || s.hasPrefix("tel:") { return s }
        return "https://" + s
    }
    var isWeb: Bool { ["http", "https"].contains(url.scheme?.lowercased()) }   // others (mailto:, an app's own links) are just opened
    var isApp: Bool { url.isFileURL && url.pathExtension == "app" }
}

// Settings read leniently: a missing field takes its default instead of making the whole file unreadable.
extension Item {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        target = try c.decode(String.self, forKey: .target)
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        color = try c.decodeIfPresent(String.self, forKey: .color)
        size = try c.decodeIfPresent(Double.self, forKey: .size)
        keyCode = try c.decodeIfPresent(UInt32.self, forKey: .keyCode)
        keyMods = try c.decodeIfPresent(UInt32.self, forKey: .keyMods)
        keyText = try c.decodeIfPresent(String.self, forKey: .keyText)
    }
}

struct Config: Codable {
    var items: [Item] = []
    var buttonSize: Double = 56
    var hubSize: Double = 56
    var hubX: Double? = nil
    var hubY: Double? = nil

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
        buttonSize = try c.decodeIfPresent(Double.self, forKey: .buttonSize) ?? 56
        hubSize = try c.decodeIfPresent(Double.self, forKey: .hubSize) ?? 56
        hubX = try c.decodeIfPresent(Double.self, forKey: .hubX)
        hubY = try c.decodeIfPresent(Double.self, forKey: .hubY)
    }
}

final class Store {
    // The tests point this at a temporary folder.
    static var dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Floats")
    let file = Store.dir.appendingPathComponent("config.json")
    var config = Config()
    var onChange: (() -> Void)?
    private(set) var isNew = false
    private(set) var unreadable: URL?       // a settings file that couldn't be read, kept under this name
    static var iconDir: URL { dir.appendingPathComponent("icons") }

    init() {
        try? FileManager.default.createDirectory(at: Store.dir, withIntermediateDirectories: true)
        let data = try? Data(contentsOf: file)
        if let data, let c = try? JSONDecoder().decode(Config.self, from: data) {
            config = c
        } else {
            if data != nil {                // never overwrite settings we couldn't read: keep them aside
                let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd-HHmmss"
                let bad = Store.dir.appendingPathComponent("config.unreadable-\(f.string(from: Date())).json")
                if (try? FileManager.default.moveItem(at: file, to: bad)) != nil { unreadable = bad }
            } else { isNew = true }
        }
        if useWebApps() || isNew || unreadable != nil { save(notify: false) }
    }

    // A web address that is also installed as a Chrome web app opens as that app.
    @discardableResult func useWebApps() -> Bool {
        var changed = false
        for i in config.items.indices where config.items[i].isWeb {
            if let path = WebApps.path(for: config.items[i].target) {
                config.items[i].target = path
                config.items[i].color = nil
                changed = true
            }
        }
        return changed
    }

    func save(notify: Bool = true) {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(config).write(to: file, options: .atomic)
        if notify { onChange?() }
    }

    func contains(_ target: String) -> Bool { config.items.contains { $0.target == target } }

    // Takes a button off Floats. Returns it and where it was, for Undo.
    func remove(_ id: UUID) -> (Item, Int)? {
        guard let i = config.items.firstIndex(where: { $0.id == id }) else { return nil }
        let it = config.items.remove(at: i)
        save()
        return (it, i)
    }

    func restore(_ it: Item, at i: Int) {
        guard !config.items.contains(where: { $0.id == it.id }) else { return }
        config.items.insert(it, at: min(i, config.items.count))
        save()
    }

    // A picture copied into Floats' own folder that no button uses any more.
    func deleteIcon(_ path: String?) {
        guard let path, path.hasPrefix(Store.iconDir.path), !config.items.contains(where: { $0.icon == path }) else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    // Files, folders, apps or links dropped on a button. Returns how many were new.
    @discardableResult func add(_ urls: [URL]) -> Int {
        guard !urls.isEmpty else { return 0 }
        let before = config.items.count
        for u in urls {
            var item: Item
            if u.isFileURL {
                var name = FileManager.default.displayName(atPath: u.path)
                if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
                item = Item(name: name, target: u.path)
            } else {
                let t = WebApps.path(for: u.absoluteString) ?? u.absoluteString
                item = Item(name: u.host ?? u.absoluteString, target: t, color: t.hasPrefix("/") ? nil : "2563EB")
                if t.hasPrefix("/") { item.name = ((t as NSString).lastPathComponent as NSString).deletingPathExtension }
            }
            if !contains(item.target) { config.items.append(item) }
        }
        let added = config.items.count - before
        if added > 0 { save() }
        return added
    }
}

// Chrome-installed web apps: ~/Applications/Chrome Apps.localized/<name>.app, with the address in Info.plist.
enum WebApps {
    static func all() -> [(url: String, path: String)] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var out: [(String, String)] = []
        for dir in ["\(home)/Applications/Chrome Apps.localized", "\(home)/Applications/Chrome Apps"] {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".app") {
                let path = "\(dir)/\(name)"
                if let u = Bundle(path: path)?.object(forInfoDictionaryKey: "CrAppModeShortcutURL") as? String { out.append((u, path)) }
            }
        }
        return out
    }
    static func norm(_ s: String) -> String {
        var t = s.lowercased(); while t.hasSuffix("/") { t.removeLast() }; return t
    }
    static func path(for url: String) -> String? { all().first { norm($0.url) == norm(url) }?.path }
}

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static var shared: AppDelegate!
    let store = Store()
    var floater: Floater!
    var manager: Manager!
    var status: NSStatusItem!

    static func main() {
        let app = NSApplication.shared
        shared = AppDelegate()
        app.delegate = shared
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)   // a hung app can't freeze Floats for long
        floater = Floater(store: store)
        manager = Manager(store: store)
        store.onChange = { [weak self] in self?.floater.rebuild(); self?.manager.reload() }
        HotKeys.install { [weak self] i in
            guard let self, i < self.store.config.items.count else { return }
            Actions.click(self.store.config.items[i])
        }
        HotKeys.register(store.config.items)

        // Never seen (Floats has no menu bar), but ⌘X, ⌘C, ⌘V, ⌘A, ⌘Z and ⌘W in the manager come from here.
        let main = NSMenu(), edit = NSMenu(title: "Edit")
        main.addItem(NSMenuItem())
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        for (t, sel, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                              ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"), ("Close", "performClose:", "w")] {
            edit.addItem(withTitle: t, action: Selector((sel)), keyEquivalent: key)
        }
        NSApp.mainMenu = main

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let img = NSImage(systemSymbolName: "circle.circle.fill", accessibilityDescription: "Floats")
        img?.isTemplate = true
        status.button?.image = img
        let m = NSMenu()
        m.delegate = self                                   // filled each time it opens (Start at Login's tick)
        status.menu = m

        // Ask for Accessibility straight away: it lets a click bring apps forward reliably and minimise them.
        if !AXIsProcessTrusted() { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Actions.askForAccessibility() } }

        if let bad = store.unreadable {
            NSApp.activate()
            let a = NSAlert()
            a.messageText = "Floats couldn’t read its settings"
            a.informativeText = "They were kept as \(bad.lastPathComponent) in \(Store.dir.path), and Floats started without any buttons."
            a.runModal()
        }

        if store.isNew {
            if Bundle.main.bundlePath.hasPrefix("/Applications/") { try? SMAppService.mainApp.register() }
            openManager()
        }
    }

    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openManager(); return false
    }

    @objc func openManager() { manager.show() }

    func menuNeedsUpdate(_ m: NSMenu) { m.removeAllItems(); addCommonItems(m) }

    // The commands on the menu-bar icon, also at the bottom of a button's right-click menu.
    func addCommonItems(_ m: NSMenu) {
        m.addItem(withTitle: "Add a Button…", action: #selector(addButton), keyEquivalent: "").target = self
        m.addItem(withTitle: "Manager…", action: #selector(openManager), keyEquivalent: "").target = self
        m.addItem(.separator())
        let login = m.addItem(withTitle: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self; login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        m.addItem(withTitle: "Reset Hub Position", action: #selector(resetHub), keyEquivalent: "").target = self
        m.addItem(.separator())
        m.addItem(withTitle: "Quit Floats", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @objc func addButton() { manager.show(); manager.showAddMenu() }
    @objc func resetHub() { floater.resetHub() }
    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSApp.activate(); NSAlert(error: error).runModal() }
        manager.reload()
    }

    func applicationWillTerminate(_ n: Notification) { floater.toast.end() }   // a pending removal is final
}

extension NSColor {
    convenience init?(hex: String?) {
        guard let h = hex, h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    var hex: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}
