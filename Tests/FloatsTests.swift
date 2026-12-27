import AppKit
import XCTest
@testable import Floats

final class FloatsTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        _ = NSApplication.shared
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("floats-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Store.dir = dir
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: dir) }

    private func store(_ names: [String] = ["A", "B", "C"]) -> Store {
        let items = names.map { #"{"name":"\#($0)","target":"/tmp/\#($0).app"}"# }.joined(separator: ",")
        write(#"{"items":[\#(items)]}"#)
        return Store()
    }
    private func write(_ s: String) { try! s.write(to: dir.appendingPathComponent("config.json"), atomically: true, encoding: .utf8) }
    private func names(_ s: Store) -> [String] { s.config.items.map(\.name) }

    // MARK: settings
    func testMissingFieldsTakeDefaults() {
        let s = store()
        XCTAssertEqual(names(s), ["A", "B", "C"])
        XCTAssertEqual(s.config.buttonSize, 56)
        XCTAssertFalse(s.isNew)
        XCTAssertNil(s.unreadable)
    }

    func testUnreadableSettingsAreKeptAside() throws {
        write("not json")
        let s = Store()
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(s.unreadable), encoding: .utf8), "not json")
        XCTAssertTrue(s.config.items.isEmpty)
    }

    func testAFirstRunStartsEmpty() {
        let s = Store()
        XCTAssertTrue(s.isNew)
        XCTAssertTrue(s.config.items.isEmpty)
        XCTAssertFalse(Store().isNew, "only the first time")
    }

    func testChangesSurviveARestart() {
        let s = store()
        s.config.items[1].name = "New"; s.config.hubX = 12; s.save()
        let again = Store()
        XCTAssertEqual(again.config.items, s.config.items)
        XCTAssertEqual(again.config.hubX, 12)
    }

    // MARK: adding and removing
    func testAddSkipsWhatIsAlreadyThere() {
        let s = store([])
        let urls = [URL(fileURLWithPath: "/System/Applications/Notes.app"), URL(string: "https://floats-test.example/x")!]
        XCTAssertEqual(s.add(urls), 2)
        XCTAssertEqual(s.add(urls), 0)
        XCTAssertEqual(names(s), ["Notes", "floats-test.example"])
        XCTAssertTrue(s.config.items[0].isApp)
        XCTAssertTrue(s.config.items[1].isWeb)
    }

    func testOnlyUnusedCopiedIconsAreDeleted() throws {
        let s = store(["A"])
        try FileManager.default.createDirectory(at: Store.iconDir, withIntermediateDirectories: true)
        let mine = Store.iconDir.appendingPathComponent("a.png").path, other = dir.appendingPathComponent("b.png").path
        for p in [mine, other] { FileManager.default.createFile(atPath: p, contents: Data()) }
        s.config.items[0].icon = mine
        s.deleteIcon(mine)
        XCTAssertTrue(FileManager.default.fileExists(atPath: mine), "still used by a button")
        s.config.items = []
        s.deleteIcon(mine); s.deleteIcon(other)
        XCTAssertFalse(FileManager.default.fileExists(atPath: mine))
        XCTAssertTrue(FileManager.default.fileExists(atPath: other), "a picture outside Floats' folder is never touched")
    }

    // MARK: the Undo message
    private func click(_ t: Toast, x: CGFloat) {
        for k in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            t.panel.sendEvent(NSEvent.mouseEvent(with: k, location: NSPoint(x: x, y: 20), modifierFlags: [], timestamp: 0,
                                                 windowNumber: t.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
    }

    func testClickAnywhereOnTheMessageUndoes() {
        let s = store(), f = Floater(store: s)
        s.onChange = { f.rebuild() }
        for atLeft in [true, false] {
            let b = s.config.items[1]
            f.remove(b.id)
            XCTAssertEqual(names(s), ["A", "C"])
            XCTAssertTrue(f.toast.panel.isVisible)
            XCTAssertFalse(f.toast.undoLabel.isHidden)
            click(f.toast, x: atLeft ? 5 : f.toast.panel.frame.width - 5)
            XCTAssertEqual(s.config.items[1], b, "back in its old place")
            XCTAssertFalse(f.toast.panel.isVisible)
        }
        f.hub.orderOut(nil)
    }

    func testRemovalIsFinalOnceTheMessageEnds() {
        let s = store(), f = Floater(store: s)
        f.remove(s.config.items[0].id)
        f.toast.end()
        click(f.toast, x: 5)
        XCTAssertEqual(names(s), ["B", "C"])
        f.hub.orderOut(nil)
    }

    // MARK: the fan
    func testFanStaysOnScreenAndButtonsDoNotOverlap() {
        let a = CGRect(x: 0, y: 73, width: 1920, height: 1097)
        for count in [1, 2, 5, 7, 12, 20] {
            let f = Floater(store: store((0..<count).map { "B\($0)" }))
            f.hub.orderOut(nil)
            let w = f.buttons[0].panel.frame.width
            for c in [CGPoint(x: 1879, y: 616), CGPoint(x: 41, y: 114), CGPoint(x: 1879, y: 1129), CGPoint(x: 960, y: 600)] {
                let p = f.groupSlots(c, a)
                XCTAssertEqual(p.count, count)
                for (i, q) in p.enumerated() {
                    let r = CGRect(x: q.x - w / 2, y: q.y - w / 2, width: w, height: w)
                    XCTAssertTrue(a.insetBy(dx: -1, dy: -1).contains(r), "\(count) buttons, hub \(c): \(i) is off screen at \(q)")
                    for o in p[..<i] { XCTAssertGreaterThanOrEqual(hypot(q.x - o.x, q.y - o.y), w - 1, "\(count) buttons, hub \(c): overlap") }
                }
            }
        }
    }

    func testOnlyAWholeClickOpensTheFan() {
        let f = Floater(store: store()), v = f.hub.contentView!
        func ev(_ k: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: k, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        v.mouseUp(with: ev(.leftMouseUp))                    // what is left over after a Control-click's menu
        XCTAssertFalse(f.expanded)
        v.mouseDown(with: ev(.leftMouseDown)); v.mouseUp(with: ev(.leftMouseUp))
        XCTAssertTrue(f.expanded)
        f.expanded = false; f.buttons.forEach { $0.panel.orderOut(nil) }; f.hub.orderOut(nil)
    }

    func testHubReturnsToYourSpotWhenAScreenComesBack() {
        let s = store(), f = Floater(store: s)
        let v = NSScreen.screens[0].visibleFrame, mine = NSPoint(x: v.midX.rounded(), y: v.midY.rounded())
        f.hub.setFrameOrigin(mine); f.saveHub()
        f.hub.setFrameOrigin(NSPoint(x: v.minX, y: v.minY))   // moved aside while its screen was away
        f.screensChanged()
        XCTAssertEqual(f.hub.frame.origin, mine)
        s.config.hubX = 99_999                               // its screen is away: never off screen
        f.screensChanged()
        XCTAssertTrue(v.intersects(f.hub.frame))
        XCTAssertEqual(s.config.hubX, 99_999, "your spot is still remembered")
        f.hub.orderOut(nil)
    }

    // MARK: the manager
    func testTypedNameIsKeptWhenYouSwitchApps() throws {
        let s = store(), m = Manager(store: s)
        s.onChange = { m.reload() }
        m.build(); m.reload()
        XCTAssertTrue(m.window.makeFirstResponder(m.nameF))
        try XCTUnwrap(m.nameF.currentEditor()).string = "Typed"
        m.reload()                                          // a refresh while typing
        m.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        XCTAssertEqual(m.nameF.stringValue, "Typed")
        m.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        XCTAssertEqual(names(s), ["Typed", "B", "C"])
        XCTAssertEqual(names(Store()), ["Typed", "B", "C"], "saved to disk too")
    }

    // The whole app wired together, with "Typed" half typed into the first button's name.
    private func typing(_ body: (AppDelegate, Manager) throws -> Void) rethrows {
        _ = store()
        let app = AppDelegate(); AppDelegate.shared = app
        app.floater = Floater(store: app.store); app.manager = Manager(store: app.store)
        app.store.onChange = { app.floater.rebuild(); app.manager.reload() }
        let m = app.manager!
        m.build(); m.reload()
        m.window.makeFirstResponder(m.nameF)
        m.nameF.currentEditor()?.string = "Typed"
        defer { app.floater.toast.end(); app.floater.hub.orderOut(nil); AppDelegate.shared = nil }
        try body(app, m)
    }

    func testRemovingWhileTypingDoesNotRenameTheNextButton() {
        typing { app, m in
            m.removeItem()
            XCTAssertEqual(m.nameF.stringValue, "B")
            m.window.makeFirstResponder(nil)
            XCTAssertEqual(names(app.store), ["B", "C"])
        }
        typing { app, m in                                   // the same, by the bin
            app.floater.remove(app.store.config.items[0].id)
            m.window.makeFirstResponder(nil)
            XCTAssertEqual(names(app.store), ["B", "C"])
        }
    }

    func testClickingTheHubOpensAndClosesTheFan() {
        typing { app, _ in
            let f = app.floater!
            f.clickedHub()
            XCTAssertTrue(f.expanded, "a click opens it")
            f.clickedHub()
            XCTAssertTrue(f.expanded, "a click straight after it opened (by pointing) doesn't close it")
            f.openedAt = Date().addingTimeInterval(-1)
            f.clickedHub()
            XCTAssertFalse(f.expanded, "a later click closes it")
            XCTAssertTrue(f.heldShut, "and pointing doesn't reopen it at once")
            f.clickedHub()
            XCTAssertTrue(f.expanded, "the next click opens it again")
            XCTAssertFalse(f.heldShut)
        }
    }

    func testShortcutKeysHaveReadableNames() {
        for code in 0..<UInt16(127) {
            let n = Manager.keyName(code)
            XCTAssertFalse(n.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0)
                || (0xE000...0xF8FF).contains($0.value) }, "key \(code)")
        }
        XCTAssertEqual(Manager.keyName(123), "←")
    }

    func testOnlyWebPagesOpenInABrowserWindow() {
        XCTAssertTrue(Item(name: "A", target: "https://example.com").isWeb)
        XCTAssertTrue(Item(name: "A", target: "http://localhost:3000").isWeb)
        for t in ["mailto:a@example.com", "tel:123", "facetime://a@example.com", "/Applications", "~/Desktop"] {
            XCTAssertFalse(Item(name: "A", target: t).isWeb, t)
        }
        XCTAssertNil(Actions.icon(Item(name: "A", target: "mailto:a@example.com")), "initials, not a blank page")
        XCTAssertEqual(Item.target(typed: "file:///Users/Shared/a%20b.txt"), "/Users/Shared/a b.txt")
    }

    func testTheFormDoesNotMoveWhenItsTextsChange() {
        typing { app, m in
            func spots() -> [NSRect] {
                m.window.layoutIfNeeded()
                return [m.nameF, m.opensF, m.colorWell, m.sizeF].map { $0.convert($0.bounds, to: nil) }
            }
            let before = spots(), size = m.window.frame.size
            m.keyBtn.title = "Used by A Button With a Long Name"
            m.axLabel.stringValue = "Short"; m.axBtn.isHidden = true
            XCTAssertEqual(spots(), before)
            XCTAssertEqual(m.window.frame.size, size)
            for (a, b) in zip(before, before.dropFirst()) { XCTAssertLessThan(a.minY - b.maxY, 65, "a gap between rows") }   // 62 across the icon row
            if let out = ProcessInfo.processInfo.environment["SHOT"], let v = m.window.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: r)
                try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            }
        }
    }

    func testRemovingWhileRecordingAShortcutStopsRecording() {
        typing { app, m in
            m.recordKey()
            XCTAssertNotNil(m.keyMonitor)
            app.floater.remove(app.store.config.items[0].id)
            XCTAssertNil(m.keyMonitor, "else the keys would go to the next button")
        }
    }

    func testAddingWhileTypingRenamesOnlyTheRightButton() {
        typing { app, m in
            app.store.add([URL(fileURLWithPath: "/System/Applications/Notes.app")]); m.selectLast()
            XCTAssertEqual(m.nameF.stringValue, "Notes")
            m.window.makeFirstResponder(nil)
            XCTAssertEqual(names(app.store), ["Typed", "B", "C", "Notes"])
        }
    }

    func testEditAnotherButtonWhileTyping() {
        typing { app, m in
            m.commit(); m.selID = app.store.config.items[2].id; m.reload()      // what Edit This Button does
            XCTAssertEqual(m.nameF.stringValue, "C")
            XCTAssertEqual(names(app.store), ["Typed", "B", "C"])
        }
    }

    func testFieldsShowWhatWasReallySaved() {
        typing { app, m in
            func enter(_ f: NSTextField, _ v: String) { m.window.makeFirstResponder(f); f.currentEditor()?.string = v; m.window.makeFirstResponder(nil) }
            enter(m.sizeF, "5000")
            XCTAssertEqual(app.store.config.items[0].size, 160)
            XCTAssertEqual(m.sizeF.stringValue, "160")
            enter(m.hubSizeF, "abc")
            XCTAssertEqual(m.hubSizeF.stringValue, "56")
            enter(m.nameF, "")
            XCTAssertEqual(m.nameF.stringValue, "Typed")
            enter(m.opensF, "www.floats-test.example")
            XCTAssertEqual(app.store.config.items[0].target, "https://www.floats-test.example")
            XCTAssertEqual(m.opensF.stringValue, "https://www.floats-test.example")
            enter(m.opensF, "~/Documents")
            XCTAssertTrue(app.store.config.items[0].url.isFileURL)
        }
    }
}
