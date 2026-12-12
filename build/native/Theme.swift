import AppKit

enum Theme {
    static let bg = NSColor(red: 0.067, green: 0.083, blue: 0.11, alpha: 1)      // #11151c
    static let panel = NSColor(red: 0.102, green: 0.125, blue: 0.161, alpha: 1)  // #1a2029
    static let card = NSColor(red: 0.137, green: 0.169, blue: 0.216, alpha: 1)   // #232b37
    static let border = NSColor(red: 0.165, green: 0.196, blue: 0.247, alpha: 1)
    static let text = NSColor(red: 0.902, green: 0.914, blue: 0.937, alpha: 1)
    static let subtext = NSColor(red: 0.545, green: 0.596, blue: 0.659, alpha: 1)
    static let accent = NSColor(red: 0.176, green: 0.498, blue: 0.976, alpha: 1) // #2d7ff9
    static let green = NSColor(red: 0.18, green: 0.80, blue: 0.45, alpha: 1)
    static let orange = NSColor(red: 0.945, green: 0.769, blue: 0.059, alpha: 1)
    static let red = NSColor(red: 0.878, green: 0.282, blue: 0.247, alpha: 1)

    static func cardView() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = card.cgColor
        v.layer?.cornerRadius = 10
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
