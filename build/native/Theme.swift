import AppKit

enum Theme {
    // 浅色设备中心风格
    static let bg = NSColor.white
    static let panel = NSColor(red: 0.955, green: 0.955, blue: 0.965, alpha: 1)   // 侧边栏 #F4F4F6
    static let header = NSColor(red: 0.992, green: 0.965, blue: 0.972, alpha: 1)  // 顶栏 #FDF6F8
    static let card = NSColor(red: 0.973, green: 0.973, blue: 0.980, alpha: 1)    // #F8F8FA
    static let border = NSColor(red: 0.890, green: 0.890, blue: 0.910, alpha: 1)
    static let separator = NSColor(red: 0.918, green: 0.918, blue: 0.937, alpha: 1)
    static let surface = NSColor(red: 0.992, green: 0.992, blue: 0.996, alpha: 1)
    static let strongPlaceholder = NSColor(red: 0.737, green: 0.757, blue: 0.796, alpha: 1)
    static let disabledButton = NSColor(red: 0.925, green: 0.929, blue: 0.941, alpha: 1)
    static let selected = NSColor(red: 0.898, green: 0.898, blue: 0.925, alpha: 1)
    static let text = NSColor(red: 0.122, green: 0.145, blue: 0.192, alpha: 1)    // #1F2531
    static let subtext = NSColor(red: 0.420, green: 0.447, blue: 0.494, alpha: 1)
    static let accent = NSColor(red: 0.176, green: 0.498, blue: 0.976, alpha: 1)  // #2D7FF9
    static let green = NSColor(red: 0.133, green: 0.627, blue: 0.420, alpha: 1)
    static let orange = NSColor(red: 0.965, green: 0.620, blue: 0.043, alpha: 1)
    static let red = NSColor(red: 0.902, green: 0.282, blue: 0.247, alpha: 1)

    static func cardView() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = card.cgColor
        v.layer?.cornerRadius = 10
        v.layer?.borderWidth = 1
        v.layer?.borderColor = border.cgColor
        return v
    }

    static func surfaceCard() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = surface.cgColor
        v.layer?.cornerRadius = 9
        v.layer?.borderWidth = 1
        v.layer?.borderColor = border.cgColor
        return v
    }

    static func label(_ text: String, size: CGFloat = 13, bold: Bool = false, color: NSColor = text, mono: Bool = false) -> NSTextField {
        let tf = NSTextField(labelWithString: text)
        tf.font = mono
            ? NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
            : NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        tf.textColor = color
        tf.isBezeled = false
        tf.drawsBackground = false
        tf.isSelectable = true
        return tf
    }

    static func button(_ title: String, target: AnyObject?, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: target, action: action)
        b.bezelStyle = .rounded
        b.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        b.target = target
        b.action = action
        return b
    }
}
