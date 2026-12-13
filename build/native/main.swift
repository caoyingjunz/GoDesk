import AppKit
import Foundation
import Dispatch
import Darwin

final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    private var window: NSWindow!
    private var paneContainer: NSView!
    private var panes: [String: NSViewController] = [:]
    private var sidebarButtons: [String: NSButton] = [:]
    private var sectionItems: [Int: [NSButton]] = [:]
    private var sectionChevrons: [NSButton] = []
    private var titleLabel: NSTextField!
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!
    private var currentPane = "devices"
    private lazy var loginWindow: LoginWindowController = LoginWindowController()

    private let paneTitles: [String: String] = [
        "devices": "全部设备",
        "agent": "远程协助",
        "favorites": "收藏设备",
        "controller": "主控台",
        "settings": "设置",
    ]

    func applicationDidFinishLaunching(_ notification: Notification) {
        state.startLocalServices()
        buildMenuBar()
        buildWindow()
        NotificationCenter.default.addObserver(self, selector: #selector(openPaneNotification(_:)),
                                               name: .godeskOpenPane, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(connectTargetNotification(_:)),
                                               name: .godeskConnectTarget, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(openLoginNotification),
                                               name: .godeskOpenLogin, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(loginSuccessNotification),
                                               name: .godeskLoginSuccess, object: nil)
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        // 诊断开关：启动后自动弹出登录窗口（不影响正常使用）
        if ProcessInfo.processInfo.environment["GODESK_AUTOLOGIN"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                NotificationCenter.default.post(name: .godeskOpenLogin, object: nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        state.stopLocalServices()
        NotificationCenter.default.removeObserver(self)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false // 菜单栏常驻
    }

    // MARK: - 菜单栏

    private func buildMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "desktopcomputer", accessibilityDescription: "GoDesk")
            btn.image?.isTemplate = true
            btn.toolTip = "GoDesk 远程桌面"
        }
        statusMenu = NSMenu()
        let status = NSMenuItem(title: "GoDesk 远程桌面", action: nil, keyEquivalent: "")
        status.isEnabled = false
        statusMenu.addItem(status)
        statusMenu.addItem(NSMenuItem.separator())
        statusMenu.addItem(withTitle: "打开主窗口", action: #selector(showWindow), keyEquivalent: "")
        let toggle = NSMenuItem(title: "启动被控", action: #selector(toggleAgent), keyEquivalent: "")
        toggle.tag = 100
        statusMenu.addItem(toggle)
        statusMenu.addItem(withTitle: "复制设备 ID", action: #selector(copyID), keyEquivalent: "")
        statusMenu.addItem(NSMenuItem.separator())
        statusMenu.addItem(withTitle: "退出", action: #selector(quit), keyEquivalent: "q")
        statusMenu.items.forEach { $0.target = self }
        statusItem.menu = statusMenu
        state.onAgentStateExtra = { [weak self] running in
            self?.syncStatusMenu()
        }
    }

    @objc private func syncStatusMenu() {
        if let item = statusMenu.item(withTag: 100) {
            item.title = state.isAgentRunning ? "停止被控" : "启动被控"
        }
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "desktopcomputer", accessibilityDescription: "GoDesk")
            btn.image?.isTemplate = true
            btn.contentTintColor = state.isAgentRunning ? Theme.green : .controlTextColor
        }
    }

    // MARK: - 主窗口

    private func buildWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 940, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = ""
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .white
        window.minSize = NSSize(width: 820, height: 560)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.center()
        window.isMovableByWindowBackground = true

        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Theme.bg.cgColor

        let sidebar = NSView()
        sidebar.wantsLayer = true
        sidebar.layer?.backgroundColor = Theme.panel.cgColor
        sidebar.translatesAutoresizingMaskIntoConstraints = false

        let main = NSView()
        main.wantsLayer = true
        main.layer?.backgroundColor = Theme.bg.cgColor
        main.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(sidebar)
        root.addSubview(main)
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 230),
            main.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            main.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            main.topAnchor.constraint(equalTo: root.topAnchor),
            main.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        buildSidebar(sidebar)
        buildMain(main)
        window.contentView = root

        var paneArg = ProcessInfo.processInfo.environment["GODESK_PANE"] ?? ""
        if paneArg.isEmpty, let f = try? String(contentsOfFile: "/tmp/godesk_pane", encoding: .utf8) {
            paneArg = f.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let initial = ["agent", "controller", "settings", "favorites"].contains(paneArg) ? paneArg : "devices"
        showPane(initial)
        window.makeKeyAndOrderFront(nil)
    }

    private func buildSidebar(_ sidebar: NSView) {
        let topPad = NSView()
        topPad.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([topPad.heightAnchor.constraint(equalToConstant: 30)])

        let allDevices = sidebarButton("全部设备", symbol: "square.grid.2x2.fill", key: "devices")
        let agent = sidebarButton("开始协助", symbol: "desktopcomputer", key: "agent")
        let favorites = sidebarButton("收藏设备", symbol: "bookmark.fill", key: "favorites")

        let section1 = sectionHeader("我的设备", index: 0)
        let section2 = sectionHeader("远程协助", index: 1)
        sectionItems[0] = [allDevices]
        sectionItems[1] = [agent, favorites]

        let settings = sidebarButton("设置", symbol: "gearshape.fill", key: "settings")

        let stack = NSStackView(views: [
            topPad, section1, allDevices, section2, agent, favorites,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(stack)
        sidebar.addSubview(settings)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: sidebar.topAnchor),
            stack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -12),
            settings.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -16),
            topPad.widthAnchor.constraint(equalTo: stack.widthAnchor),
            section1.widthAnchor.constraint(equalTo: stack.widthAnchor),
            section2.widthAnchor.constraint(equalTo: stack.widthAnchor),
            allDevices.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            allDevices.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            agent.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            agent.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            favorites.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            favorites.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            settings.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            settings.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])
    }

    private func tintedSymbol(_ symbol: String, color: NSColor) -> NSImage {
        let base = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
        let image = base.copy() as! NSImage
        image.isTemplate = false
        image.lockFocus()
        color.set()
        NSRect(origin: .zero, size: base.size).fill(using: .sourceIn)
        image.unlockFocus()
        return image
    }

    private func sidebarButton(_ title: String, symbol: String, key: String) -> NSButton {
        let b = NSButton()
        b.title = title
        b.image = ["devices", "agent", "favorites"].contains(key)
            ? tintedSymbol(symbol, color: Theme.accent)
            : NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        b.imagePosition = .imageLeading
        b.alignment = .left
        b.bezelStyle = .rounded
        b.isBordered = false
        b.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        b.contentTintColor = Theme.text
        b.target = self
        b.action = #selector(selectPane(_:))
        b.identifier = NSUserInterfaceItemIdentifier(key)
        b.wantsLayer = true
        b.layer?.cornerRadius = 6
        b.layer?.backgroundColor = NSColor.clear.cgColor
        b.translatesAutoresizingMaskIntoConstraints = false
        b.heightAnchor.constraint(equalToConstant: 34).isActive = true
        sidebarButtons[key] = b
        return b
    }

    private func sectionHeader(_ title: String, index: Int) -> NSView {
        let label = Theme.label(title, size: 13, bold: true)
        let chevron = NSButton(image: NSImage(systemSymbolName: "chevron.up", accessibilityDescription: nil) ?? NSImage(),
                               target: self, action: #selector(toggleSection(_:)))
        chevron.bezelStyle = .rounded
        chevron.isBordered = false
        chevron.tag = index
        chevron.contentTintColor = Theme.subtext
        sectionChevrons.append(chevron)
        let row = hstack([label, spacer(), chevron])
        row.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return row
    }

    @objc private func toggleSection(_ sender: NSButton) {
        guard let items = sectionItems[sender.tag] else { return }
        let willHide = !items.first!.isHidden
        items.forEach { $0.isHidden = willHide }
        let name = willHide ? "chevron.down" : "chevron.up"
        sender.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    private func buildMain(_ main: NSView) {
        let header = NSView()
        header.wantsLayer = true
        header.layer?.backgroundColor = Theme.header.cgColor
        header.translatesAutoresizingMaskIntoConstraints = false

        titleLabel = Theme.label("全部设备", size: 18, bold: true)
        let menuButton = iconButton("line.3.horizontal", action: #selector(showMainMenu(_:)))
        let menuBadge = NSView()
        menuBadge.wantsLayer = true
        menuBadge.layer?.backgroundColor = Theme.red.cgColor
        menuBadge.layer?.cornerRadius = 3
        menuBadge.translatesAutoresizingMaskIntoConstraints = false
        menuButton.addSubview(menuBadge)
        NSLayoutConstraint.activate([
            menuBadge.trailingAnchor.constraint(equalTo: menuButton.trailingAnchor, constant: 1),
            menuBadge.topAnchor.constraint(equalTo: menuButton.topAnchor, constant: 1),
            menuBadge.widthAnchor.constraint(equalToConstant: 6),
            menuBadge.heightAnchor.constraint(equalToConstant: 6),
        ])
        let icons = hstack([
            iconButton("desktopcomputer", action: #selector(openControllerPane)),
            iconButton("bell", action: #selector(openAgentPane)),
            iconButton("person.circle", action: #selector(openSettingsPane)),
            menuButton,
        ], spacing: 16)
        let headerRow = hstack([titleLabel, spacer(), icons])
        header.addSubview(headerRow)
        NSLayoutConstraint.activate([
            headerRow.topAnchor.constraint(equalTo: header.topAnchor, constant: 10),
            headerRow.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 24),
            headerRow.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),
            headerRow.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -10),
        ])

        paneContainer = NSView()
        paneContainer.wantsLayer = true
        paneContainer.layer?.backgroundColor = Theme.bg.cgColor
        paneContainer.translatesAutoresizingMaskIntoConstraints = false

        main.addSubview(header)
        main.addSubview(paneContainer)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: main.topAnchor),
            header.leadingAnchor.constraint(equalTo: main.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 56),
            paneContainer.topAnchor.constraint(equalTo: header.bottomAnchor),
            paneContainer.leadingAnchor.constraint(equalTo: main.leadingAnchor),
            paneContainer.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            paneContainer.bottomAnchor.constraint(equalTo: main.bottomAnchor),
        ])

        panes = [
            "devices": DevicesPane(state: state),
            "agent": AgentPane(state: state),
            "favorites": FavoritesPane(state: state),
            "controller": ControllerPane(state: state),
            "settings": SettingsPane(state: state),
        ]
        for pane in panes.values {
            pane.view.translatesAutoresizingMaskIntoConstraints = false
            paneContainer.addSubview(pane.view)
            NSLayoutConstraint.activate([
                pane.view.topAnchor.constraint(equalTo: paneContainer.topAnchor),
                pane.view.leadingAnchor.constraint(equalTo: paneContainer.leadingAnchor),
                pane.view.trailingAnchor.constraint(equalTo: paneContainer.trailingAnchor),
                pane.view.bottomAnchor.constraint(equalTo: paneContainer.bottomAnchor),
            ])
            pane.view.isHidden = true
        }
    }

    private func iconButton(_ symbol: String, action: Selector) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage(),
                         target: self, action: action)
        b.bezelStyle = .rounded
        b.isBordered = false
        b.contentTintColor = Theme.text
        b.widthAnchor.constraint(equalToConstant: 26).isActive = true
        b.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return b
    }

    // MARK: - 页面切换

    private func showPane(_ key: String) {
        guard panes[key] != nil else { return }
        currentPane = key
        titleLabel.stringValue = paneTitles[key] ?? "全部设备"
        for (name, pane) in panes { pane.view.isHidden = (name != key) }
        for (name, button) in sidebarButtons {
            button.layer?.backgroundColor = (name == key ? Theme.selected.cgColor : NSColor.clear.cgColor)
            button.contentTintColor = (name == key ? Theme.text : Theme.subtext)
        }
    }

    @objc private func selectPane(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        showPane(key)
    }

    @objc private func openPaneNotification(_ note: Notification) {
        if let key = note.object as? String { showPane(key) }
    }

    @objc private func connectTargetNotification(_ note: Notification) {
        showPane("controller")
    }

    @objc private func openControllerPane() { showPane("controller") }
    @objc private func openAgentPane() { showPane("agent") }
    @objc private func openSettingsPane() { showPane("settings") }

    @objc private func openLoginNotification() { loginWindow.show(centerIn: window) }
    @objc private func loginSuccessNotification() {
        showPane("devices")
        let a = NSAlert()
        a.messageText = "登录成功"
        a.informativeText = "欢迎使用 GoDesk 远程桌面。"
        a.alertStyle = .informational
        a.addButton(withTitle: "好的")
        a.runModal()
    }

    @objc private func showMainMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.addItem(withTitle: "复制设备 ID", action: #selector(copyID), keyEquivalent: "")
        menu.addItem(withTitle: "打开主控台", action: #selector(openControllerPane), keyEquivalent: "")
        menu.addItem(withTitle: "设置", action: #selector(openSettingsPane), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "退出", action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        let p = NSPoint(x: 0, y: sender.bounds.height + 4)
        menu.popUp(positioning: nil, at: p, in: sender)
    }

    @objc private func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleAgent() { state.toggleAgent() }
    @objc private func copyID() { state.copyDeviceID() }
    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)

// 即使被 kill/强制退出，也尽量回收本地信令与控制台子进程。
let signalSources = [SIGTERM, SIGINT].map { sig -> DispatchSourceSignal in
    signal(sig, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    source.setEventHandler {
        delegate.state.stopLocalServices()
        app.terminate(nil)
    }
    source.resume()
    return source
}

app.run()
