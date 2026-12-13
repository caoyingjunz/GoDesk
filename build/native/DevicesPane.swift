import AppKit

extension Notification.Name {
    static let godeskOpenPane = Notification.Name("godeskOpenPane")
    static let godeskConnectTarget = Notification.Name("godeskConnectTarget")
}

// “全部设备”空状态页：插画 + 说明 + 主按钮。
final class DevicesPane: NSViewController {
    let state: AppState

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

    private func build() {
        let illustration = DeviceIllustrationView()
        illustration.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            illustration.widthAnchor.constraint(equalToConstant: 520),
            illustration.heightAnchor.constraint(equalToConstant: 300),
        ])

        let caption = Theme.label("随时访问个人设备，可用于办公、游戏、文件传输。", size: 16, color: Theme.text)
        caption.alignment = .center

        let action = NSButton(title: "立即登录", target: self, action: #selector(openController))
        action.bezelStyle = .rounded
        action.isBordered = false
        action.wantsLayer = true
        action.layer?.backgroundColor = Theme.accent.cgColor
        action.layer?.cornerRadius = 6
        action.contentTintColor = .white
        action.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        action.widthAnchor.constraint(equalToConstant: 96).isActive = true
        action.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let stack = NSStackView(views: [illustration, caption, action])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 24
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 10),
        ])
    }

    @objc private func openController() {
        NotificationCenter.default.post(name: .godeskOpenLogin, object: nil)
    }
}

// 纯代码绘制的设备插画，避免额外图片资源。
final class DeviceIllustrationView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = min(bounds.width / 520, bounds.height / 300)
        ctx.saveGState()
        ctx.translateBy(x: (bounds.width - 520 * scale) / 2, y: (bounds.height - 300 * scale) / 2)
        ctx.scaleBy(x: scale, y: scale)

        drawMonitor()
        drawPhone()
        drawBadges()

        ctx.restoreGState()
    }

    private func roundRect(_ r: NSRect, radius: CGFloat, fill: NSColor, stroke: NSColor? = nil, lineWidth: CGFloat = 1) {
        let path = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
        fill.setFill()
        path.fill()
        if let stroke = stroke {
            stroke.setStroke()
            path.lineWidth = lineWidth
            path.stroke()
        }
    }

    private func gradient(_ colors: [NSColor], in rect: NSRect, angle: CGFloat = 60) {
        NSGradient(colors: colors)?.draw(in: rect, angle: angle)
    }

    private func drawMonitor() {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.shadowBlurRadius = 14
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()

        let frame = NSRect(x: 46, y: 66, width: 318, height: 184)
        roundRect(frame, radius: 11, fill: NSColor(red: 0.16, green: 0.18, blue: 0.23, alpha: 1))
        NSGraphicsContext.restoreGraphicsState()

        let screen = NSRect(x: 52, y: 72, width: 306, height: 172)
        roundRect(screen, radius: 6, fill: .white)

        // 左侧文件列表
        let list = NSRect(x: 52, y: 72, width: 66, height: 172)
        roundRect(list, radius: 6, fill: NSColor(red: 0.96, green: 0.96, blue: 0.98, alpha: 1))
        let dotColors: [NSColor] = [
            NSColor(red: 0.20, green: 0.48, blue: 0.92, alpha: 1),
            NSColor(red: 0.98, green: 0.62, blue: 0.18, alpha: 1),
            NSColor(red: 0.30, green: 0.72, blue: 0.52, alpha: 1),
            NSColor(red: 0.72, green: 0.38, blue: 0.86, alpha: 1),
            NSColor(red: 0.90, green: 0.35, blue: 0.40, alpha: 1),
        ]
        for (i, color) in dotColors.enumerated() {
            let y = 224 - CGFloat(i) * 22
            roundRect(NSRect(x: 60, y: y, width: 10, height: 10), radius: 2, fill: color)
            roundRect(NSRect(x: 75, y: y + 2, width: 32, height: 5), radius: 2.5,
                      fill: NSColor.lightGray.withAlphaComponent(0.9))
            roundRect(NSRect(x: 75, y: y - 5, width: 22, height: 4), radius: 2,
                      fill: NSColor.lightGray.withAlphaComponent(0.6))
        }

        // 右侧 Windows 风格蓝色壁纸
        let wall = NSRect(x: 120, y: 72, width: 238, height: 172)
        NSGraphicsContext.saveGraphicsState()
        let clip = NSBezierPath(roundedRect: NSRect(x: 118, y: 72, width: 240, height: 172), xRadius: 2, yRadius: 2)
        clip.setClip()
        gradient([
            NSColor(red: 0.34, green: 0.66, blue: 0.98, alpha: 1),
            NSColor(red: 0.10, green: 0.35, blue: 0.82, alpha: 1),
            NSColor(red: 0.04, green: 0.15, blue: 0.48, alpha: 1),
        ], in: wall, angle: 55)

        // 抽象丝带
        let ribbon = NSBezierPath()
        ribbon.move(to: NSPoint(x: 130, y: 100))
        ribbon.curve(to: NSPoint(x: 340, y: 210), controlPoint1: NSPoint(x: 200, y: 230), controlPoint2: NSPoint(x: 270, y: 90))
        ribbon.lineWidth = 26
        ribbon.lineCapStyle = .round
        NSColor.white.withAlphaComponent(0.16).setStroke()
        ribbon.stroke()

        let ribbon2 = NSBezierPath()
        ribbon2.move(to: NSPoint(x: 140, y: 220))
        ribbon2.curve(to: NSPoint(x: 345, y: 105), controlPoint1: NSPoint(x: 200, y: 130), controlPoint2: NSPoint(x: 280, y: 235))
        ribbon2.lineWidth = 18
        ribbon2.lineCapStyle = .round
        NSColor.white.withAlphaComponent(0.12).setStroke()
        ribbon2.stroke()
        NSGraphicsContext.restoreGraphicsState()

        // 顶部窗口条
        roundRect(NSRect(x: 118, y: 232, width: 240, height: 12), radius: 3,
                  fill: NSColor.white.withAlphaComponent(0.85))
        for i in 0..<3 {
            roundRect(NSRect(x: 124 + CGFloat(i) * 9, y: 236, width: 5, height: 5), radius: 2.5,
                      fill: NSColor(red: 0.75, green: 0.78, blue: 0.84, alpha: 1))
        }
    }

    private func drawPhone() {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = NSSize(width: -4, height: -6)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        roundRect(NSRect(x: 300, y: 52, width: 98, height: 184), radius: 17,
                  fill: NSColor(red: 0.16, green: 0.18, blue: 0.23, alpha: 1))
        NSGraphicsContext.restoreGraphicsState()

        roundRect(NSRect(x: 306, y: 58, width: 86, height: 172), radius: 12, fill: .white)
        let wall = NSRect(x: 310, y: 126, width: 78, height: 100)
        NSGraphicsContext.saveGraphicsState()
        let clip = NSBezierPath(roundedRect: NSRect(x: 306, y: 58, width: 86, height: 168), xRadius: 12, yRadius: 12)
        clip.setClip()
        gradient([
            NSColor(red: 0.34, green: 0.66, blue: 0.98, alpha: 1),
            NSColor(red: 0.06, green: 0.22, blue: 0.62, alpha: 1),
        ], in: wall, angle: 55)
        let wave = NSBezierPath()
        wave.move(to: NSPoint(x: 310, y: 180))
        wave.curve(to: NSPoint(x: 388, y: 135), controlPoint1: NSPoint(x: 340, y: 215), controlPoint2: NSPoint(x: 365, y: 140))
        wave.lineWidth = 14
        wave.lineCapStyle = .round
        NSColor.white.withAlphaComponent(0.18).setStroke()
        wave.stroke()
        NSGraphicsContext.restoreGraphicsState()

        // 应用图标网格
        let colors: [NSColor] = [
            NSColor(red: 0.20, green: 0.55, blue: 0.95, alpha: 1),
            NSColor(red: 0.95, green: 0.35, blue: 0.28, alpha: 1),
            NSColor(red: 0.35, green: 0.72, blue: 0.42, alpha: 1),
            NSColor(red: 0.98, green: 0.70, blue: 0.20, alpha: 1),
            NSColor(red: 0.55, green: 0.40, blue: 0.90, alpha: 1),
            NSColor(red: 0.30, green: 0.75, blue: 0.85, alpha: 1),
            NSColor(red: 0.90, green: 0.45, blue: 0.65, alpha: 1),
            NSColor(red: 0.40, green: 0.45, blue: 0.55, alpha: 1),
        ]
        for i in 0..<8 {
            let col = i % 4, row = i / 4
            roundRect(NSRect(x: 312 + CGFloat(col) * 19, y: 68 + CGFloat(row) * 24, width: 14, height: 14),
                      radius: 4, fill: colors[i])
        }
        roundRect(NSRect(x: 338, y: 62, width: 22, height: 5), radius: 2.5,
                  fill: NSColor.black.withAlphaComponent(0.75))
        roundRect(NSRect(x: 340, y: 225, width: 18, height: 2.5), radius: 1.25,
                  fill: NSColor.black.withAlphaComponent(0.35))
    }

    private func badge(_ text: String, _ x: CGFloat, _ y: CGFloat, _ angle: CGFloat,
                       bg: NSColor, fg: NSColor = .white) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let font = NSFont.systemFont(ofSize: 12, weight: .bold)
        let size = NSString(string: text).size(withAttributes: [.font: font])
        let w = size.width + 18, h: CGFloat = 26
        ctx.saveGState()
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: angle * CGFloat.pi / 180)
        roundRect(NSRect(x: -w / 2, y: -h / 2, width: w, height: h), radius: 6, fill: bg)
        NSString(string: text).draw(at: NSPoint(x: -size.width / 2, y: -size.height / 2 + 1),
                                    withAttributes: [.font: font, .foregroundColor: fg])
        ctx.restoreGState()
    }

    private func star(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: NSColor) {
        let path = NSBezierPath()
        for i in 0..<8 {
            let a = CGFloat(i) * CGFloat.pi / 4
            let r = i % 2 == 0 ? radius : radius * 0.28
            let p = NSPoint(x: x + cos(a) * r, y: y + sin(a) * r)
            if i == 0 { path.move(to: p) } else { path.line(to: p) }
        }
        path.close()
        color.setFill()
        path.fill()
    }

    private func drawBadges() {
        badge("4K", 46, 218, -13, bg: NSColor(red: 0.98, green: 0.55, blue: 0.12, alpha: 1))
        badge("安全", 404, 216, 11, bg: NSColor(red: 0.32, green: 0.72, blue: 0.38, alpha: 1))
        badge("ENV", 398, 168, -8, bg: NSColor(red: 0.20, green: 0.55, blue: 0.92, alpha: 1))

        // 闪电
        let bolt = NSBezierPath()
        bolt.move(to: NSPoint(x: 336, y: 252))
        bolt.line(to: NSPoint(x: 346, y: 252))
        bolt.line(to: NSPoint(x: 340, y: 238))
        bolt.line(to: NSPoint(x: 350, y: 238))
        bolt.line(to: NSPoint(x: 334, y: 220))
        bolt.line(to: NSPoint(x: 338, y: 236))
        bolt.line(to: NSPoint(x: 329, y: 236))
        bolt.close()
        NSColor(red: 1.0, green: 0.83, blue: 0.18, alpha: 1).setFill()
        bolt.fill()

        // 箭头与闪光
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: 248, y: 248))
        arrow.line(to: NSPoint(x: 262, y: 232))
        arrow.line(to: NSPoint(x: 254, y: 232))
        arrow.line(to: NSPoint(x: 266, y: 218))
        arrow.line(to: NSPoint(x: 268, y: 234))
        arrow.line(to: NSPoint(x: 261, y: 234))
        arrow.line(to: NSPoint(x: 250, y: 248))
        arrow.close()
        NSColor(red: 0.22, green: 0.52, blue: 0.95, alpha: 0.9).setFill()
        arrow.fill()

        star(430, 126, 11, NSColor(red: 0.45, green: 0.35, blue: 0.95, alpha: 0.9))
        star(38, 142, 9, NSColor(red: 0.20, green: 0.55, blue: 0.95, alpha: 0.9))
        star(426, 246, 6, NSColor(red: 1.0, green: 0.78, blue: 0.18, alpha: 0.9))
    }
}
