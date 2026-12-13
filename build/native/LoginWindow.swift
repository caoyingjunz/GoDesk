import AppKit
import CoreImage

extension Notification.Name {
    static let godeskOpenLogin = Notification.Name("godeskOpenLogin")
    static let godeskLoginSuccess = Notification.Name("godeskLoginSuccess")
}

// MARK: - 登录窗口

final class LoginWindowController: NSWindowController, NSWindowDelegate {
    private let loginVC = LoginViewController()

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 500),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(red: 0.91, green: 0.95, blue: 1.0, alpha: 1)
        window.isMovableByWindowBackground = false
        super.init(window: window)
        window.delegate = self
        window.contentViewController = loginVC
        loginVC.onSuccess = { [weak self] in self?.close() }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(centerIn parent: NSWindow?) {
        guard let w = window else { return }
        // 始终放到主屏中心：父窗口可能在副屏，避免登录窗口跟着跑到用户看不到的屏幕
        if let main = NSScreen.main {
            let sf = main.visibleFrame
            w.setFrameOrigin(NSPoint(x: sf.midX - w.frame.width / 2,
                                     y: sf.midY - w.frame.height / 2))
        } else {
            w.center()
        }
        w.level = .normal
        w.collectionBehavior = [.moveToActiveSpace, .managed]
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
        // 多次延迟确保成为 key window 后立即聚焦输入框
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.window?.makeKeyAndOrderFront(nil)
            self?.window?.orderFrontRegardless()
            self?.focusCurrentField()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.focusCurrentField()
        }
    }

    // 窗口真正拿到键盘焦点时，把光标放到当前页的输入框
    func windowDidBecomeKey(_ notification: Notification) {
        focusCurrentField()
    }

    private func focusCurrentField() {
        loginVC.focusActiveField()
    }
}

// MARK: - 输入框：点击即强制聚焦，彻底避免点不出光标
private final class FocusTextField: NSTextField {
    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }
}
private final class FocusSecureTextField: NSSecureTextField {
    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }
}

// MARK: - 顶部渐变区

private final class LoginHeaderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(colors: [
            NSColor(red: 0.82, green: 0.89, blue: 1.0, alpha: 1),
            NSColor(red: 0.94, green: 0.96, blue: 1.0, alpha: 1),
        ])?.draw(in: bounds, angle: 90)
    }
}

// MARK: - 登录内容

final class LoginViewController: NSViewController {
    var onSuccess: (() -> Void)?

    private enum Tab { case sms, pwd }
    private enum PwdMode { case login, register }

    private var tab: Tab = .sms
    private var pwdMode: PwdMode = .login

    // 短信登录控件
    private var phoneField: NSTextField!
    private var codeField: NSTextField!
    private var codeButton: NSButton!
    private var loginButton: NSButton!
    private var areaButton: NSButton!
    private var smsRules: [NSView] = []

    // 密码登录控件
    private var accountField: NSTextField!
    private var passwordField: NSSecureTextField!
    private var confirmField: NSSecureTextField!
    private var confirmRule: NSView!
    private var pwdActionButton: NSButton!
    private var modeSwitchButton: NSButton!
    private var pwdRules: [NSView] = []

    // 共用
    private var smsTabButton: NSButton!
    private var pwdTabButton: NSButton!
    private var agreeButton: NSButton!
    private var agreeLabel: NSTextField!
    private var qrImageView: NSImageView!

    private var timer: Timer?
    private var seconds = 0
    private var demoCode = ""

    private let width: CGFloat = 700
    private let height: CGFloat = 500
    private let accountStoreKey = "godesk.accounts"

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.white.cgColor
        build()
    }

    @discardableResult
    private func label(_ text: String, _ frame: NSRect, size: CGFloat = 13,
                       bold: Bool = false, color: NSColor = Theme.text,
                       alignment: NSTextAlignment = .left) -> NSTextField {
        let l = Theme.label(text, size: size, bold: bold, color: color)
        l.frame = frame
        l.alignment = alignment
        view.addSubview(l)
        return l
    }

    @discardableResult
    private func rule(_ frame: NSRect) -> NSView {
        let v = NSView(frame: frame)
        v.wantsLayer = true
        v.layer?.backgroundColor = Theme.separator.cgColor
        view.addSubview(v)
        return v
    }

    private func build() {
        let h = height

        // 顶部渐变 + logo + 标题
        let header = LoginHeaderView(frame: NSRect(x: 0, y: h - 104, width: width, height: 104))
        view.addSubview(header)
        let logoFrame = NSRect(x: 262, y: 34, width: 40, height: 40)
        let logo: NSView
        if let appIcon = NSImage(named: "AppIcon") {
            let iv = NSImageView(frame: logoFrame)
            iv.image = appIcon
            iv.imageScaling = .scaleProportionallyUpOrDown
            logo = iv
        } else {
            let fallback = NSView(frame: logoFrame)
            fallback.wantsLayer = true
            fallback.layer?.backgroundColor = Theme.accent.cgColor
            fallback.layer?.cornerRadius = 8
            logo = fallback
        }
        header.addSubview(logo)
        let title = Theme.label("GoDesk 远程", size: 22, bold: true)
        title.frame = NSRect(x: 312, y: 40, width: 220, height: 32)
        header.addSubview(title)

        // 右侧两个 tab：短信登录 / 密码登录
        smsTabButton = tabButton("短信登录", frame: NSRect(x: 346, y: 350, width: 100, height: 22),
                                 action: #selector(switchToSms))
        pwdTabButton = tabButton("密码登录", frame: NSRect(x: 452, y: 350, width: 100, height: 22),
                                 action: #selector(switchToPwd))
        view.addSubview(smsTabButton)
        view.addSubview(pwdTabButton)

        // 左栏标题 + 分隔线
        label("扫码登录", NSRect(x: 73, y: 350, width: 200, height: 22),
              size: 15, bold: true, alignment: .center)
        rule(NSRect(x: 318, y: 100, width: 1, height: 280))

        // 左栏：二维码
        qrImageView = NSImageView(frame: NSRect(x: 85, y: 170, width: 176, height: 176))
        qrImageView.imageScaling = .scaleProportionallyUpOrDown
        qrImageView.wantsLayer = true
        qrImageView.layer?.borderWidth = 1
        qrImageView.layer?.borderColor = Theme.border.cgColor
        qrImageView.layer?.cornerRadius = 6
        qrImageView.image = qrImage(for: "https://github.com/caoyingjunz/GoDesk", size: 176)
        qrImageView.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(qrTapped)))
        view.addSubview(qrImageView)
        label("请使用 GoDesk 或微信", NSRect(x: 53, y: 138, width: 240, height: 20),
              size: 12, color: Theme.subtext, alignment: .center)
        label("扫码登录", NSRect(x: 53, y: 116, width: 240, height: 20),
              size: 12, color: Theme.subtext, alignment: .center)
        label("（演示：点击二维码即可登录）", NSRect(x: 43, y: 94, width: 260, height: 20),
              size: 11, color: Theme.strongPlaceholder, alignment: .center)

        // 右栏：短信登录 - 手机号
        areaButton = NSButton(title: "+86  ▾", target: self, action: #selector(areaTapped))
        areaButton.bezelStyle = .rounded
        areaButton.isBordered = false
        areaButton.font = NSFont.systemFont(ofSize: 13)
        areaButton.contentTintColor = Theme.text
        areaButton.frame = NSRect(x: 342, y: 304, width: 64, height: 26)
        view.addSubview(areaButton)
        phoneField = underlineField("请输入手机号码")
        phoneField.frame = NSRect(x: 408, y: 304, width: 264, height: 26)
        view.addSubview(phoneField)
        smsRules.append(rule(NSRect(x: 346, y: 300, width: 326, height: 1)))

        // 右栏：短信登录 - 验证码
        codeField = underlineField("短信验证码")
        codeField.frame = NSRect(x: 346, y: 260, width: 210, height: 26)
        view.addSubview(codeField)
        codeButton = NSButton(title: "获取验证码", target: self, action: #selector(requestCode))
        codeButton.bezelStyle = .rounded
        codeButton.isBordered = false
        codeButton.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        codeButton.contentTintColor = Theme.accent
        codeButton.frame = NSRect(x: 560, y: 262, width: 112, height: 24)
        view.addSubview(codeButton)
        smsRules.append(rule(NSRect(x: 346, y: 256, width: 326, height: 1)))

        // 短信登录按钮
        loginButton = NSButton(title: "登录", target: self, action: #selector(login))
        stylePrimary(loginButton)
        loginButton.frame = NSRect(x: 346, y: 204, width: 326, height: 36)
        loginButton.isEnabled = false
        view.addSubview(loginButton)

        // 右栏：密码登录
        modeSwitchButton = NSButton(title: "还没有账号？立即注册", target: self,
                                    action: #selector(togglePwdMode))
        modeSwitchButton.bezelStyle = .rounded
        modeSwitchButton.isBordered = false
        modeSwitchButton.font = NSFont.systemFont(ofSize: 11)
        modeSwitchButton.contentTintColor = Theme.accent
        modeSwitchButton.frame = NSRect(x: 458, y: 328, width: 214, height: 20)
        view.addSubview(modeSwitchButton)

        accountField = underlineField("手机号 / 邮箱")
        accountField.frame = NSRect(x: 346, y: 304, width: 326, height: 26)
        view.addSubview(accountField)
        pwdRules.append(rule(NSRect(x: 346, y: 300, width: 326, height: 1)))

        passwordField = secureField("密码")
        passwordField.frame = NSRect(x: 346, y: 260, width: 326, height: 26)
        view.addSubview(passwordField)
        pwdRules.append(rule(NSRect(x: 346, y: 256, width: 326, height: 1)))

        confirmField = secureField("请再次输入密码")
        confirmField.frame = NSRect(x: 346, y: 216, width: 326, height: 26)
        view.addSubview(confirmField)
        confirmRule = rule(NSRect(x: 346, y: 212, width: 326, height: 1))

        pwdActionButton = NSButton(title: "登录", target: self, action: #selector(pwdAction))
        stylePrimary(pwdActionButton)
        pwdActionButton.frame = NSRect(x: 346, y: 204, width: 326, height: 36)
        pwdActionButton.isEnabled = false
        view.addSubview(pwdActionButton)

        // 协议勾选（两种登录方式共用）
        agreeButton = NSButton(checkboxWithTitle: "", target: self, action: #selector(agreeChanged))
        agreeButton.frame = NSRect(x: 344, y: 166, width: 18, height: 18)
        view.addSubview(agreeButton)
        let agreeText = NSMutableAttributedString(string: "我已阅读并同意 ", attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: Theme.subtext,
        ])
        for (i, name) in ["《用户协议》", "《隐私政策》", "《儿童隐私政策》", "《第三方服务共享清单》"].enumerated() {
            agreeText.append(NSAttributedString(string: name, attributes: [
                .font: NSFont.systemFont(ofSize: 11), .foregroundColor: Theme.accent,
                .link: "agreement://\(i)" as Any,
            ]))
            if i < 3 { agreeText.append(NSAttributedString(string: " ", attributes: [.font: NSFont.systemFont(ofSize: 11)])) }
        }
        agreeLabel = NSTextField(labelWithAttributedString: agreeText)
        agreeLabel.frame = NSRect(x: 366, y: 158, width: 312, height: 40)
        agreeLabel.isSelectable = true
        view.addSubview(agreeLabel)

        label("GoDesk 版权所有 ©1997-2026", NSRect(x: 250, y: 18, width: 200, height: 20),
              size: 11, color: Theme.subtext, alignment: .center)

        NotificationCenter.default.addObserver(self, selector: #selector(textChanged),
                                               name: NSControl.textDidChangeNotification, object: nil)

        applyTab()
    }

    // MARK: - 控件工厂

    private func tabButton(_ title: String, frame: NSRect, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.isBordered = false
        b.frame = frame
        return b
    }

    private func styleTab(_ b: NSButton, title: String, selected: Bool) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: selected ? .bold : .regular),
            .foregroundColor: selected ? Theme.accent : Theme.text,
            .underlineStyle: selected ? NSUnderlineStyle.single.rawValue : 0,
        ]
        b.attributedTitle = NSAttributedString(string: title, attributes: attrs)
    }

    private func stylePrimary(_ b: NSButton) {
        b.bezelStyle = .rounded
        b.isBordered = false
        b.wantsLayer = true
        b.layer?.cornerRadius = 6
        b.contentTintColor = .white
        b.font = NSFont.systemFont(ofSize: 14, weight: .medium)
    }

    private func underlineField(_ placeholder: String) -> NSTextField {
        let f = FocusTextField()
        f.placeholderString = placeholder
        f.font = NSFont.systemFont(ofSize: 13)
        f.textColor = Theme.text
        f.isBezeled = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.isSelectable = true
        f.isEditable = true
        return f
    }

    private func secureField(_ placeholder: String) -> NSSecureTextField {
        let f = FocusSecureTextField()
        f.placeholderString = placeholder
        f.font = NSFont.systemFont(ofSize: 13)
        f.textColor = Theme.text
        f.isBezeled = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.isSelectable = true
        f.isEditable = true
        return f
    }

    private func qrImage(for text: String, size: CGFloat) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(text.data(using: .utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let ci = filter.outputImage else { return nil }
        let scale = size / ci.extent.width
        let scaled = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(rep)
        return image
    }

    // MARK: - Tab / 模式切换

    private func applyTab() {
        let smsOn = tab == .sms
        styleTab(smsTabButton, title: "短信登录", selected: smsOn)
        styleTab(pwdTabButton, title: "密码登录", selected: !smsOn)

        areaButton.isHidden = !smsOn
        phoneField.isHidden = !smsOn
        codeField.isHidden = !smsOn
        codeButton.isHidden = !smsOn
        loginButton.isHidden = !smsOn
        smsRules.forEach { $0.isHidden = !smsOn }

        modeSwitchButton.isHidden = smsOn
        accountField.isHidden = smsOn
        passwordField.isHidden = smsOn
        pwdActionButton.isHidden = smsOn
        pwdRules.forEach { $0.isHidden = smsOn }
        let isRegister = pwdMode == .register
        confirmField.isHidden = smsOn || !isRegister
        confirmRule.isHidden = smsOn || !isRegister

        layoutAgreement()
        updateLoginButton()
        updatePwdAction()
    }

    private func layoutAgreement() {
        let moved = (tab == .pwd && pwdMode == .register)
        agreeButton.frame = NSRect(x: 344, y: moved ? 122 : 166, width: 18, height: 18)
        agreeLabel.frame = NSRect(x: 366, y: moved ? 114 : 158, width: 312, height: 40)
    }

    @objc private func switchToSms() { tab = .sms; applyTab() }
    @objc private func switchToPwd() {
        tab = .pwd
        applyTab()
        focusAccountSoon()
    }
    @objc private func togglePwdMode() { selectPwdMode(pwdMode == .login ? .register : .login) }

    // 供窗口控制器在获得焦点时调用：按当前页聚焦对应输入框
    func focusActiveField() {
        guard let w = view.window else { return }
        let target: NSTextField
        switch tab {
        case .sms:  target = phoneField
        case .pwd:  target = accountField
        }
        guard !target.isHidden else { return }
        if w.firstResponder !== target {
            w.makeFirstResponder(target)
        }
    }

    // 切到密码/注册页后自动聚焦账号框，用户可直接打字，无需先点击
    private func focusAccountSoon() {
        DispatchQueue.main.async { [weak self] in self?.focusActiveField() }
    }

    private func selectPwdMode(_ m: PwdMode) {
        pwdMode = m
        let reg = m == .register
        confirmField.isHidden = !reg
        confirmRule.isHidden = !reg
        pwdActionButton.title = reg ? "注册" : "登录"
        modeSwitchButton.title = reg ? "已有账号？返回登录" : "还没有账号？立即注册"
        pwdActionButton.frame = NSRect(x: 346, y: reg ? 160 : 204, width: 326, height: 36)
        layoutAgreement()
        updatePwdAction()
        focusAccountSoon()
    }

    // MARK: - 输入状态

    @objc private func textChanged() {
        updateLoginButton()
        updatePwdAction()
    }
    @objc private func agreeChanged() { updateLoginButton(); updatePwdAction() }

    private func updateLoginButton() {
        let phone = phoneField.stringValue.trimmingCharacters(in: .whitespaces)
        let code = codeField.stringValue.trimmingCharacters(in: .whitespaces)
        let ready = phone.count == 11 && !code.isEmpty && agreeButton.state == .on
        loginButton.isEnabled = ready
        loginButton.layer?.backgroundColor = (ready ? Theme.accent : Theme.disabledButton).cgColor
    }

    private func updatePwdAction() {
        let account = accountField.stringValue.trimmingCharacters(in: .whitespaces)
        let pwd = passwordField.stringValue
        var ready = !account.isEmpty && !pwd.isEmpty && agreeButton.state == .on
        if pwdMode == .register {
            let confirm = confirmField.stringValue
            ready = ready && !confirm.isEmpty && confirm == pwd
        }
        pwdActionButton.isEnabled = ready
        pwdActionButton.layer?.backgroundColor = (ready ? Theme.accent : Theme.disabledButton).cgColor
    }

    // MARK: - 短信登录交互

    @objc private func areaTapped() { alert("当前仅支持中国大陆 +86 手机号") }

    @objc private func requestCode() {
        let phone = phoneField.stringValue.trimmingCharacters(in: .whitespaces)
        guard phone.count == 11, phone.allSatisfy({ $0.isNumber }) else {
            alert("请输入正确的 11 位手机号")
            return
        }
        demoCode = "123456"
        alert("验证码已发送（演示验证码：123456）")
        seconds = 60
        codeButton.isEnabled = false
        timer?.invalidate()
        timer = Timer.scheduledTimer(timeInterval: 1, target: self,
                                     selector: #selector(tick), userInfo: nil, repeats: true)
    }

    @objc private func tick() {
        seconds -= 1
        if seconds <= 0 {
            timer?.invalidate()
            timer = nil
            codeButton.isEnabled = true
            codeButton.title = "重新获取"
        } else {
            codeButton.title = "\(seconds)s 后重发"
        }
    }

    @objc private func login() {
        guard agreeButton.state == .on else { alert("请先阅读并同意相关协议"); return }
        let phone = phoneField.stringValue.trimmingCharacters(in: .whitespaces)
        guard phone.count == 11, phone.allSatisfy({ $0.isNumber }) else { alert("请输入正确的 11 位手机号"); return }
        guard !codeField.stringValue.isEmpty else { alert("请输入短信验证码"); return }
        guard demoCode.isEmpty || codeField.stringValue.trimmingCharacters(in: .whitespaces) == demoCode else {
            alert("验证码不正确（演示验证码：123456）")
            return
        }
        finishLogin()
    }

    // MARK: - 密码登录 / 注册

    private func loadAccounts() -> [String: String] {
        var accounts = (UserDefaults.standard.dictionary(forKey: accountStoreKey) as? [String: String]) ?? [:]
        if accounts.isEmpty { accounts["godesk"] = "123456" } // 内置演示账号
        return accounts
    }

    @objc private func pwdAction() {
        guard agreeButton.state == .on else { alert("请先阅读并同意相关协议"); return }
        let account = accountField.stringValue.trimmingCharacters(in: .whitespaces)
        let pwd = passwordField.stringValue
        guard !account.isEmpty else { alert("请输入手机号 / 邮箱"); return }
        guard !pwd.isEmpty else { alert("请输入密码"); return }
        var accounts = loadAccounts()

        if pwdMode == .register {
            let confirm = confirmField.stringValue
            guard pwd == confirm else { alert("两次输入的密码不一致"); return }
            guard accounts[account] == nil else { alert("该账号已注册，请直接登录"); return }
            accounts[account] = pwd
            UserDefaults.standard.set(accounts, forKey: accountStoreKey)
            alert("注册成功，请登录")
            passwordField.stringValue = ""
            confirmField.stringValue = ""
            selectPwdMode(.login)
        } else {
            guard let stored = accounts[account] else {
                alert("账号不存在，请先注册（演示账号 godesk / 123456）"); return
            }
            guard stored == pwd else { alert("密码错误（演示账号 godesk / 123456）"); return }
            finishLogin()
        }
    }

    @objc private func qrTapped() { finishLogin() }

    private func finishLogin() {
        timer?.invalidate()
        timer = nil
        onSuccess?()
        NotificationCenter.default.post(name: .godeskLoginSuccess, object: nil)
    }

    private func alert(_ message: String) {
        let a = NSAlert()
        a.messageText = "GoDesk"
        a.informativeText = message
        a.alertStyle = .informational
        a.addButton(withTitle: "好的")
        if let w = view.window { a.beginSheetModal(for: w) }
    }

    deinit { timer?.invalidate() }
}
