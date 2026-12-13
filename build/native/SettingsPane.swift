import AppKit

final class SettingsPane: NSViewController {
    let state: AppState
    private var deviceField: NSTextField!
    private var signalField: NSTextField!
    private var consoleField: NSTextField!
    private var tokenField: NSSecureTextField!
    private var fpsPopup: NSPopUpButton!
    private var codecPopup: NSPopUpButton!
    private var capturePopup: NSPopUpButton!
    private var statusLabel: NSTextField!

    init(state: AppState) {
        self.state = state
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = Theme.bg.cgColor
        build()
    }

    private func field(_ value: String, width: CGFloat) -> NSTextField {
        let tf = NSTextField(string: value)
        tf.font = NSFont.systemFont(ofSize: 13)
        tf.textColor = Theme.text
        tf.backgroundColor = NSColor.white.withAlphaComponent(0.9)
        tf.isBezeled = true
        tf.bezelStyle = .roundedBezel
        tf.widthAnchor.constraint(equalToConstant: width).isActive = true
        return tf
    }

    private func labeled(_ title: String, _ control: NSView) -> NSView {
        let label = Theme.label(title, size: 12, color: Theme.subtext)
        label.widthAnchor.constraint(equalToConstant: 110).isActive = true
        let row = hstack([label, control])
        return row
    }

    private func build() {
        deviceField = field(state.deviceID, width: 240)
        signalField = field(state.signalURL, width: 320)
        consoleField = field(state.consoleURL, width: 320)
        tokenField = NSSecureTextField(string: state.token)
        tokenField.font = NSFont.systemFont(ofSize: 13)
        tokenField.widthAnchor.constraint(equalToConstant: 320).isActive = true

        fpsPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for fps in [10, 15, 20, 30, 45, 60] { fpsPopup.addItem(withTitle: "\(fps) fps") }
        fpsPopup.selectItem(withTitle: "\(state.fps) fps")
        fpsPopup.widthAnchor.constraint(equalToConstant: 120).isActive = true

        codecPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        codecPopup.addItem(withTitle: "JPEG（网页兼容）")
        codecPopup.addItem(withTitle: "H.264（硬编）")
        codecPopup.selectItem(at: state.codec == "h264" ? 1 : 0)
        codecPopup.widthAnchor.constraint(equalToConstant: 180).isActive = true

        capturePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        capturePopup.addItem(withTitle: "真实屏幕")
        capturePopup.addItem(withTitle: "测试图")
        capturePopup.selectItem(at: state.capture == "mock" ? 1 : 0)
        capturePopup.widthAnchor.constraint(equalToConstant: 120).isActive = true

        let saveBtn = NSButton(title: "保存设置", target: self, action: #selector(save))
        saveBtn.bezelStyle = .rounded
        saveBtn.bezelColor = Theme.accent
        saveBtn.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        statusLabel = Theme.label("", size: 12, color: Theme.green)

        let identityCard = Theme.cardView()
        let identityStack = vstack([
            Theme.label("身份", size: 14, bold: true),
            labeled("本机设备 ID", deviceField),
            labeled("信令地址", signalField),
            labeled("控制台地址", consoleField),
        ], spacing: 12)
        identityCard.addSubview(identityStack)
        NSLayoutConstraint.activate([
            identityStack.topAnchor.constraint(equalTo: identityCard.topAnchor, constant: 16),
            identityStack.leadingAnchor.constraint(equalTo: identityCard.leadingAnchor, constant: 18),
            identityStack.trailingAnchor.constraint(lessThanOrEqualTo: identityCard.trailingAnchor, constant: -18),
            identityStack.bottomAnchor.constraint(equalTo: identityCard.bottomAnchor, constant: -16),
        ])

        let captureCard = Theme.cardView()
        let captureStack = vstack([
            Theme.label("采集与编码", size: 14, bold: true),
            labeled("采集源", capturePopup),
            labeled("编码", codecPopup),
            labeled("帧率", fpsPopup),
        ], spacing: 12)
        captureCard.addSubview(captureStack)
        NSLayoutConstraint.activate([
            captureStack.topAnchor.constraint(equalTo: captureCard.topAnchor, constant: 16),
            captureStack.leadingAnchor.constraint(equalTo: captureCard.leadingAnchor, constant: 18),
            captureStack.trailingAnchor.constraint(lessThanOrEqualTo: captureCard.trailingAnchor, constant: -18),
            captureStack.bottomAnchor.constraint(equalTo: captureCard.bottomAnchor, constant: -16),
        ])

        let authCard = Theme.cardView()
        let authStack = vstack([
            Theme.label("鉴权（可选）", size: 14, bold: true),
            labeled("设备令牌", tokenField),
            Theme.label("留空表示不启用鉴权", size: 11, color: Theme.subtext),
        ], spacing: 12)
        authCard.addSubview(authStack)
        NSLayoutConstraint.activate([
            authStack.topAnchor.constraint(equalTo: authCard.topAnchor, constant: 16),
            authStack.leadingAnchor.constraint(equalTo: authCard.leadingAnchor, constant: 18),
            authStack.trailingAnchor.constraint(lessThanOrEqualTo: authCard.trailingAnchor, constant: -18),
            authStack.bottomAnchor.constraint(equalTo: authCard.bottomAnchor, constant: -16),
        ])

        let actionRow = hstack([saveBtn, statusLabel, spacer()])

        let mainStack = vstack([identityCard, captureCard, authCard, actionRow], spacing: 16)
        mainStack.alignment = .leading
        view.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: view.topAnchor, constant: 24),
            mainStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            mainStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            identityCard.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            identityCard.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            captureCard.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            captureCard.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            authCard.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            authCard.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            actionRow.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
        ])
    }

    @objc private func save() {
        state.deviceID = deviceField.stringValue.trimmingCharacters(in: .whitespaces)
        state.signalURL = signalField.stringValue.trimmingCharacters(in: .whitespaces)
        state.consoleURL = consoleField.stringValue.trimmingCharacters(in: .whitespaces)
        state.token = tokenField.stringValue.trimmingCharacters(in: .whitespaces)
        state.fps = Int(fpsPopup.titleOfSelectedItem?.replacingOccurrences(of: " fps", with: "") ?? "30") ?? 30
        state.codec = codecPopup.indexOfSelectedItem == 1 ? "h264" : "jpeg"
        state.capture = capturePopup.indexOfSelectedItem == 1 ? "mock" : "screen"
        state.saveSettings()
        statusLabel.stringValue = "✓ 已保存，重启被控端后生效"
    }
}
