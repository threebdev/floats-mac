import AppKit
import ApplicationServices
import Carbon

// What a click on a button does.
enum Actions {
    static func bundleID(_ item: Item) -> String? { item.isApp ? Bundle(url: item.url)?.bundleIdentifier : nil }

    static func running(_ item: Item) -> NSRunningApplication? {
        guard let b = bundleID(item) else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: b).first
    }

    private static var busy: Set<UUID> = []             // still opening from the last click
    static var learned: [UUID: AXUIElement] = [:]       // a web address's own app window, once it has opened

    // Is this button's app (or web window) in front and showing? Then a click minimises it.
    static func isInFront(_ item: Item) -> Bool {
        if item.isApp, let run = running(item) {
            return NSWorkspace.shared.frontmostApplication?.processIdentifier == run.processIdentifier
                && !run.isHidden && hasWindowOnScreen(run.processIdentifier)
        }
        if item.isWeb, let w = learned[item.id], let run = browserRunning(),
           NSWorkspace.shared.frontmostApplication?.processIdentifier == run.processIdentifier {
            return focusedWindow(run).map { CFEqual($0, w) } ?? false
        }
        return false
    }

    // An app: to the front (opened if it isn't running); if it is already in front, minimised.
    // A web address: in its own app window (as on Windows), toggled the same way.
    // A file or folder: opened.
    static func click(_ item: Item) {
        if busy.contains(item.id) { return }
        if item.isWeb { clickWeb(item); return }
        guard item.isApp else {
            if !NSWorkspace.shared.open(item.url) { failed(item) }
            return
        }
        let run = running(item)
        if let run, isInFront(item) {
            minimise(run)
        } else if let run {
            bringToFront(run, window: hasWindowOnScreen(run.processIdentifier) ? nil : restore(run))
        } else {
            busy.insert(item.id)
            let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
            NSWorkspace.shared.openApplication(at: item.url, configuration: cfg) { app, err in
                DispatchQueue.main.async {
                    guard let app, err == nil else { busy.remove(item.id); failed(item); return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { busy.remove(item.id); bringToFront(app, reopen: false) }   // its first window may still be coming
                }
            }
        }
    }

    static func failed(_ item: Item) {
        NSApp.activate()
        let a = NSAlert()
        a.messageText = "Couldn’t open “\(item.name)”"
        a.informativeText = "It opens: \(item.target)\n\nIt may have been moved, renamed or deleted. You can point the button at it again in the Floats manager."
        a.runModal()
    }

    // macOS doesn't let a background app simply activate another one. With Accessibility, Floats sets the
    // app frontmost directly; without it, Floats activates itself (you just clicked it) and hands over.
    static func bringToFront(_ run: NSRunningApplication, window: AXUIElement? = nil, reopen: Bool = true, tries: Int = 10) {
        if run.isHidden && tries > 0 {                      // it can only come to the front once it is showing
            run.unhide()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { bringToFront(run, window: window, reopen: reopen, tries: tries - 1) }
            return
        }
        var done = false
        if AXIsProcessTrusted() {
            let app = AXUIElementCreateApplication(run.processIdentifier)
            done = AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success
            var w: CFTypeRef?
            if let window { w = window }
            else if AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &w) != .success { w = nil }
            if let w {
                AXUIElementSetAttributeValue(w as! AXUIElement, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(w as! AXUIElement, kAXRaiseAction as CFString)
            }
        }
        // (frontmostApplication only catches up a moment later, so it can't tell whether that worked.)
        if !done {
            NSApp.activate()
            NSApp.yieldActivation(to: run)
            run.activate(from: NSRunningApplication.current, options: [])
        }
        // No window at all: let the app open one, as the Dock does. (The window list without Accessibility
        // also counts windows you have closed, so it can miss this.)
        if reopen && window == nil && (AXIsProcessTrusted() ? windows(run).isEmpty : !hasWindow(run.processIdentifier, onScreen: false)) {
            let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
            if let u = run.bundleURL { NSWorkspace.shared.openApplication(at: u, configuration: cfg) }
        }
    }

    // MARK: web addresses in their own app window

    static let chromiumIDs = ["com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser",
                              "com.vivaldi.Vivaldi", "org.chromium.Chromium"]

    // The browser that can show a page as an app window: the default one if it can, else any installed.
    static func browser() -> URL? {
        let ws = NSWorkspace.shared
        if let def = ws.urlForApplication(toOpen: URL(string: "https://example.com")!),
           let id = Bundle(url: def)?.bundleIdentifier, chromiumIDs.contains(id) { return def }
        for id in chromiumIDs { if let u = ws.urlForApplication(withBundleIdentifier: id) { return u } }
        return nil
    }

    static func browserRunning() -> NSRunningApplication? {
        guard let u = browser(), let id = Bundle(url: u)?.bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first
    }

    static func focusedWindow(_ run: NSRunningApplication) -> AXUIElement? {
        var w: CFTypeRef?
        let app = AXUIElementCreateApplication(run.processIdentifier)
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &w) == .success, let w else { return nil }
        return (w as! AXUIElement)
    }

    static func windows(_ run: NSRunningApplication) -> [AXUIElement] {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(run.processIdentifier), kAXWindowsAttribute as CFString, &v)
        return (v as? [AXUIElement] ?? []).filter { subrole($0) != "AXDesktop" }     // Finder's desktop isn't a window
    }

    static func subrole(_ w: AXUIElement) -> String? {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(w, kAXSubroleAttribute as CFString, &v)
        return v as? String
    }

    static func alive(_ w: AXUIElement) -> Bool {
        var r: CFTypeRef?
        return AXUIElementCopyAttributeValue(w, kAXRoleAttribute as CFString, &r) == .success
    }

    // Which web button's window is the one in front, if any.
    static func frontWebItem(_ front: NSRunningApplication) -> UUID? {
        guard !learned.isEmpty, AXIsProcessTrusted(), front.processIdentifier == browserRunning()?.processIdentifier,
              let f = focusedWindow(front) else { return nil }
        return learned.first { CFEqual($0.value, f) }?.key
    }

    static func clickWeb(_ item: Item) {
        guard AXIsProcessTrusted(), let bURL = browser() else {        // no app windows: just open it
            if !NSWorkspace.shared.open(item.url) { failed(item) }
            return
        }
        if let w = learned[item.id], alive(w), let run = browserRunning() {
            var m: CFTypeRef?
            AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &m)
            if isInFront(item) && (m as? Bool) != true {
                AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            } else {
                AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                bringToFront(run, window: w)
            }
            return
        }
        learned[item.id] = nil
        let before = browserRunning().map(windows) ?? []
        busy.insert(item.id)
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        cfg.createsNewApplicationInstance = true            // a running browser hands the new window to itself
        cfg.arguments = ["--app=\(item.url.absoluteString)"]
        NSWorkspace.shared.openApplication(at: bURL, configuration: cfg) { _, err in
            DispatchQueue.main.async {
                if err != nil { busy.remove(item.id); failed(item); return }
                waitForWindow(item, before: before, until: Date().addingTimeInterval(20))
            }
        }
    }

    // Up to 20 s for its window: the new window that comes to the front is the one this button opens.
    private static func waitForWindow(_ item: Item, before: [AXUIElement], until: Date) {
        if let run = browserRunning(), let w = focusedWindow(run), !before.contains(where: { CFEqual($0, w) }) {
            learned[item.id] = w
            busy.remove(item.id)
            bringToFront(run, window: w)
            return
        }
        guard Date() < until else { busy.remove(item.id); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { waitForWindow(item, before: before, until: until) }
    }

    // Owner and layer of on-screen windows need no permission.
    static func hasWindowOnScreen(_ pid: pid_t) -> Bool { hasWindow(pid, onScreen: true) }
    static func hasWindow(_ pid: pid_t, onScreen: Bool) -> Bool {
        let list = CGWindowListCopyWindowInfo(onScreen ? [.optionOnScreenOnly, .excludeDesktopElements] : [.optionAll, .excludeDesktopElements],
                                              kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
                && (($0[kCGWindowAlpha as String] as? Double) ?? 1) > 0
        }
    }

    static func minimise(_ run: NSRunningApplication) {
        guard AXIsProcessTrusted() else { askForAccessibility(); run.hide(); return }
        let wins = windows(run, minimised: false).filter { setMinimised($0, true) }
        if wins.isEmpty { run.hide() } else { tucked[run.processIdentifier] = wins }
    }

    private static var tucked: [pid_t: [AXUIElement]] = [:]     // the windows the last click minimised

    // Brings back the windows the last click minimised; if you minimised them yourself, just one.
    // Returns the front one.
    static func restore(_ run: NSRunningApplication) -> AXUIElement? {
        // An app that is only hidden comes back as it was; its minimised windows stay in the Dock.
        // (Otherwise a palette that is still open doesn't count: the main window is wanted back.)
        guard AXIsProcessTrusted(),
              !(run.isHidden ? windows(run).contains { !isMinimised($0) } : !windows(run, minimised: false).isEmpty) else { return nil }
        let mini = windows(run, minimised: true)
        let ours = (tucked.removeValue(forKey: run.processIdentifier) ?? []).filter { w in mini.contains { CFEqual($0, w) } }
        let back = ours.isEmpty ? Array(mini.prefix(1)) : ours
        for w in back.reversed() { _ = setMinimised(w, false) }                                     // the front one last
        return back.first
    }

    // The app's normal windows that are, or aren't, minimised. (While a window is minimised or hidden, macOS calls it a
    // dialog, so only the ones still open can be told apart that way.)
    private static func windows(_ run: NSRunningApplication, minimised on: Bool) -> [AXUIElement] {
        windows(run).filter { isMinimised($0) == on && (on || subrole($0) == kAXStandardWindowSubrole as String) }
    }

    private static func isMinimised(_ w: AXUIElement) -> Bool {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &v)
        return v as? Bool ?? false
    }

    private static func setMinimised(_ w: AXUIElement, _ on: Bool) -> Bool {
        AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, on as CFBoolean) == .success
    }

    private static var asked = false
    static func askForAccessibility() {
        if asked { return }
        asked = true
        NSApp.activate()
        let a = NSAlert()
        a.messageText = "Allow Floats to minimise apps"
        a.informativeText = "Floats needs Accessibility permission to bring an app to the front reliably and to minimise it when you click its button again. Until then it hides the app instead.\n\nIn System Settings › Privacy & Security › Accessibility, switch on Floats."
        a.addButton(withTitle: "Open System Settings")
        a.addButton(withTitle: "Not Now")
        if a.runModal() == .alertFirstButtonReturn { openAccessibilitySettings() }
    }

    static func openAccessibilitySettings() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    static func icon(_ item: Item) -> NSImage? {
        if let p = item.icon, let img = NSImage(contentsOfFile: p) { return img }
        if !item.url.isFileURL { return nil }
        return NSWorkspace.shared.icon(forFile: item.url.path)
    }
}

// Global shortcut keys. Carbon hot keys need no Accessibility permission.
enum HotKeys {
    private static var refs: [EventHotKeyRef] = []
    private static var handler: ((Int) -> Void)?

    static func install(_ h: @escaping (Int) -> Void) {
        handler = h
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
            var id = EventHotKeyID()
            GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let i = Int(id.id)
            DispatchQueue.main.async { HotKeys.handler?(i) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    static func register(_ items: [Item]) {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        for (i, it) in items.enumerated() {
            guard let code = it.keyCode, let mods = it.keyMods else { continue }
            var ref: EventHotKeyRef?
            RegisterEventHotKey(code, mods, EventHotKeyID(signature: 0x464C5453, id: UInt32(i)), GetApplicationEventTarget(), 0, &ref)
            if let ref { refs.append(ref) }
        }
    }
}
