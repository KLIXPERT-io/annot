import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let hotKey = HotKey(id: 1), snipKey = HotKey(id: 2)
    private let doubleTap = DoubleTap()
    private var native: NativeCapture?
    private var snipping: SnipCapture?
    private var asking: Browser? // startCapture sent, browser hasn't answered yet
    private var cancelAsk = false
    private var settingsWindow: SettingsWindowController?
    private var setupWindow: SetupWindowController?
    private var bag = Set<AnyCancellable>()
    private let commentItem = NSMenuItem(title: "Add Comment", action: #selector(commentMode), keyEquivalent: "")
    private let snipItem = NSMenuItem(title: "Take Screenshot", action: #selector(snip), keyEquivalent: "")
    private let projectItem = NSMenuItem(title: "Default Project", action: nil, keyEquivalent: "") // submenu, filled on open
    private lazy var connectItem = item("Connect to Rome…", #selector(connectRome))
    private var commentsWindow: NSWindow?
    private lazy var commentsItem = item("Comments…", #selector(showComments), key: "k")
    private var browserLines: [NSMenuItem] = []
    private let browserAnchor = NSMenuItem.separator()
    private let updateItem = NSMenuItem(title: "Check for Updates…", action: #selector(Updater.checkForUpdates(_:)), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "ANNOT")

        let menu = NSMenu()
        menu.delegate = self
        commentItem.target = self
        menu.addItem(commentItem)
        snipItem.target = self
        menu.addItem(snipItem)
        projectItem.submenu = NSMenu()
        menu.addItem(projectItem)
        menu.addItem(connectItem)
        menu.addItem(.separator())
        menu.addItem(commentsItem)
        menu.addItem(browserAnchor) // browser status lines go below this
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(item("Setup Guide…", #selector(showSetup)))
        updateItem.target = Updater.shared
        menu.addItem(updateItem)
        let info = Bundle.main.infoDictionary ?? [:]
        let version = NSMenuItem(title: "Version \(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))",
                                 action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
        menu.addItem(.separator())
        menu.addItem(item("Quit ANNOT", #selector(quit), key: "q"))
        statusItem.menu = menu
        NSApp.mainMenu = Self.editMenu()

        hotKey.onPress = { [weak self] in self?.commentMode() }
        snipKey.onPress = { [weak self] in self?.snip() }
        DoubleTap.onPress = { [weak self] in self?.commentMode() }
        Settings.shared.$hotKey
            .combineLatest(Settings.shared.$doubleTapOption)
            .sink { [weak self] combo, tap in
                guard let self else { return }
                self.hotKey.register(combo)
                if tap { self.doubleTap.start() } else { self.doubleTap.stop() }
                self.commentItem.title = "Add Comment    " + (tap ? "⌥⌥ or " : "") + combo.label
            }
            .store(in: &bag)
        Settings.shared.$snipHotKey
            .sink { [weak self] combo in
                self?.snipKey.register(combo)
                self?.snipItem.title = "Take Screenshot    " + combo.label
            }
            .store(in: &bag)

        CommentStore.shared.onChange = { key in BrowserBridge.shared.commentsChanged(pageKey: key) }

        Updater.shared.onPendingChange = { [weak self] pending in
            self?.updateItem.title = pending ? "Update Available…" : "Check for Updates…"
        }
        Updater.shared.start()

        BrowserBridge.shared.start()
        Task { await Tickets.shared.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
            BrowserBridge.shared.kick()
        }

        if !Settings.shared.onboarded { showSetup() }
    }

    // APP-1 / APP-2
    @objc func commentMode() {
        if let native { native.finish(); return }
        if asking != nil { // pressed again while a slow browser is still answering: that's a cancel
            cancelAsk = true
            HUD.show("Comment mode cancelled")
            return
        }
        Task { @MainActor in Tickets.shared.refreshIfStale() }
        if let browser = Browser.front {
            startWeb(in: browser)
        } else if let (browser, pid) = browserUnderMouse() {
            asking = browser
            cancelAsk = false
            bringForward(browser, pid: pid) { [weak self] in
                guard let self, !self.cancelAsk else { self?.asking = nil; return }
                if Browser.front == browser { self.startWeb(in: browser) } else { self.asking = nil; self.startNative() }
            }
        } else {
            startNative()
        }
    }

    /// Screenshot to the clipboard: pick an area, draw on it, copy. Pressed again while picking: cancel.
    @objc func snip() {
        if let snipping { snipping.finish(); return }
        native?.finish()
        guard Screenshot.enabled else {
            HUD.show("Screenshots are off: turn them on in Settings › Permissions", isError: true, seconds: 4)
            settings(.permissions)
            return
        }
        let capture = SnipCapture()
        capture.onFinish = { [weak self] in self?.snipping = nil }
        snipping = capture
        capture.start()
    }

    private func startWeb(in browser: Browser) {
        asking = browser
        cancelAsk = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in // never a press that seems to do nothing
            if self?.asking == browser, self?.cancelAsk == false { HUD.show("Waiting for \(browser.name)…") }
        }
        BrowserBridge.shared.startCapture(in: browser) { [weak self] ok in
            guard let self else { return }
            self.asking = nil
            if self.cancelAsk {
                if ok { BrowserBridge.shared.stopCapture(in: browser) }
                return
            }
            guard !ok else { return }
            // Never fall back silently: without the page there's no DOM, only the Accessibility path.
            switch BrowserBridge.shared.states[browser.bundleID] {
            case .jsDisabled: HUD.show("\(browser.name): turn on \(browser.jsSetting)", isError: true, seconds: 5)
            case .denied: HUD.show("Not allowed to control \(browser.name) (Privacy › Automation). Screen mode, no page details", isError: true, seconds: 5)
            default: HUD.show("Can't reach the page in \(browser.name). Screen mode, no page details", isError: true, seconds: 4)
            }
            self.startNative()
        }
    }

    /// ANNOT itself is frontmost (its setup, settings, Comments or annotator window was the last one used, and closing
    /// it leaves an accessory app active): the browser window under the mouse is what the user means to comment on.
    private func browserUnderMouse() -> (Browser, pid_t)? {
        guard NSWorkspace.shared.frontmostApplication == NSRunningApplication.current,
              let win = AXProbe.windowUnder(NativeCapture.mouse),
              let browser = Browser.with(NSRunningApplication(processIdentifier: win.pid)?.bundleIdentifier) else { return nil }
        return (browser, win.pid)
    }

    /// Brings the browser window under the mouse to the front (it becomes `window 1` for AppleScript), then waits
    /// up to a second for the browser to become frontmost.
    private func bringForward(_ browser: Browser, pid: pid_t, _ done: @escaping () -> Void) {
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.25)
        let p = NativeCapture.mouse
        var hit: AXUIElement?, win: CFTypeRef?
        if AXUIElementCopyElementAtPosition(appEl, Float(p.x), Float(p.y), &hit) == .success, let hit,
           AXUIElementCopyAttributeValue(hit, kAXWindowAttribute as CFString, &win) == .success, let win,
           CFGetTypeID(win) == AXUIElementGetTypeID() {
            AXUIElementPerformAction(win as! AXUIElement, kAXRaiseAction as CFString)
        }
        NSRunningApplication(processIdentifier: pid)?.activate()
        func wait(_ tries: Int) {
            if Browser.front == browser || tries == 0 { done(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { wait(tries - 1) }
        }
        wait(20)
    }

    private func startNative() {
        guard native == nil else { return } // two overlays = one we can no longer close
        let capture = NativeCapture()
        capture.onFinish = { [weak self] in self?.native = nil }
        native = capture
        capture.start()
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu == statusItem.menu else { return }
        let projects = Tickets.choices.all, current = Settings.shared.ticketsProject
        connectItem.isHidden = Tickets.shared.isConnected && !Tickets.shared.rejected
        connectItem.title = Tickets.shared.rejected ? "Reconnect to Rome…" : "Connect to Rome…"
        projectItem.title = "Default Project: " + (projects.first { $0.id == current }?.short ?? "This Mac only")
        let submenu = projectItem.submenu
        submenu?.removeAllItems()
        func choice(_ title: String, _ ref: String?) {
            let i = NSMenuItem(title: title, action: #selector(chooseProject(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = ref
            i.state = ref == current ? .on : .off
            submenu?.addItem(i)
        }
        choice("Keep on This Mac", nil)
        submenu?.addItem(item("New Local Project…", #selector(newProject)))
        for g in ProjectGroup.of(projects) { // each under its heading when there are several
            submenu?.addItem(.separator())
            if let host = g.host { submenu?.addItem(.sectionHeader(title: host)) }
            for p in g.projects { choice(p.title, p.id) }
        }

        let open = CommentStore.shared.all.filter(\.isOpen).count
        commentsItem.title = open > 0 ? "Comments…  (\(open) open)" : "Comments…"
        browserLines.forEach(menu.removeItem)
        browserLines = Browser.installed.map { b in
            let title: String
            switch BrowserBridge.shared.states[b.bundleID] ?? .unknown {
            case .ok: title = "● \(b.name) connected"
            case .jsDisabled: title = "○ \(b.name): allow JavaScript from Apple Events"
            case .denied: title = "○ \(b.name): automation not allowed"
            case .unknown, .noPage: title = "○ \(b.name): waiting for a tab"
            }
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            i.isEnabled = false
            return i
        }
        var at = menu.index(of: browserAnchor) + 1
        for line in browserLines { menu.insertItem(line, at: at); at += 1 }
    }

    @objc func showComments() {
        if commentsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 640),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Comments"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: InboxView())
            w.center()
            w.setFrameAutosaveName("Comments")
            commentsWindow = w
        }
        NSApp.activate()
        commentsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func showSettings() { settings(nil) }

    @objc func connectRome() { settings(.account) }

    @objc func showSetup() {
        if setupWindow == nil {
            let w = SetupWindowController()
            w.onConnectRome = { [weak self] in self?.connectRome() }
            setupWindow = w
        }
        setupWindow?.show()
    }

    private func settings(_ tab: SettingsWindowController.Tab?) {
        if settingsWindow == nil { settingsWindow = SettingsWindowController() }
        settingsWindow?.show(tab)
    }

    @objc private func chooseProject(_ sender: NSMenuItem) {
        Settings.shared.ticketsProject = sender.representedObject as? String
        HUD.show(sender.representedObject == nil ? "By default, comments stay on this Mac" : "Default project: \(sender.title)")
    }

    @objc private func newProject() { _ = ProjectPrompt.start() }

    @objc func quit() { NSApp.terminate(nil) }

    /// Never shown (the app has no menu bar), but text fields only get ⌘X/⌘C/⌘V/⌘A/⌘Z through a main menu.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                                     ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(NSMenuItem(title: title, action: Selector(action), keyEquivalent: key))
        }
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        let main = NSMenu()
        main.addItem(NSMenuItem(title: "ANNOT", action: nil, keyEquivalent: "")) // the first item is the app menu
        main.addItem(editItem)
        return main
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }
}
