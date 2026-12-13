import AppKit
import Foundation
import CoreText

// 生成 GoDesk 应用图标 PNG：白色圆角底 + "go / desk" 两行字母标（蓝→青渐变，居中）。
// 用法：swiftc -O build/make_icon.swift -o /tmp/godesk-make-icon && /tmp/godesk-make-icon output.png

let size: CGFloat = 1024
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: rep) else {
    exit(1)
}
let ctx = context.cgContext

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
}
let blue = rgb(34, 102, 255)    // #2266FF
let cyan = rgb(48, 194, 255)    // #30C2FF

// CoreGraphics 原点在左下（y 向上）
ctx.saveGState()

// macOS 图标规范：内容区约占画布 80%，四周留透明边距。
// 否则 Dock 中图标会比系统其他 App 明显大一圈。
let inset: CGFloat = 0.10
ctx.translateBy(x: size * inset, y: size * inset)
ctx.scaleBy(x: 1 - 2 * inset, y: 1 - 2 * inset)

// 纯白圆角底，无外框
let bg = CGPath(roundedRect: CGRect(x: 0, y: 0, width: size, height: size),
                cornerWidth: 224, cornerHeight: 224, transform: nil)
ctx.setFillColor(NSColor.white.cgColor)
ctx.addPath(bg)
ctx.fillPath()

// 圆润粗体字形：指定文字、字号、基线 y，返回字形路径与行宽
func fontDescriptor(size: CGFloat) -> CTFontDescriptor {
    let base = NSFont.systemFont(ofSize: size, weight: .heavy).fontDescriptor
    return (base.withDesign(.rounded) ?? base) as CTFontDescriptor
}

func glyphPath(for text: String, font: CTFont, baseline: CGFloat) -> (CGPath, CGFloat) {
    let chars = Array(text.utf16)
    var glyphs = [CGGlyph](repeating: 0, count: chars.count)
    CTFontGetGlyphsForCharacters(font, chars, &glyphs, chars.count)
    var advances = [CGSize](repeating: .zero, count: chars.count)
    CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, chars.count)
    let width = advances.reduce(0) { $0 + $1.width }
    let path = CGMutablePath()
    var x = size / 2 - width / 2
    for (i, g) in glyphs.enumerated() {
        if let gp = CTFontCreatePathForGlyph(font, g, nil) {
            path.addPath(gp, transform: CGAffineTransform(translationX: x, y: baseline))
        }
        x += advances[i].width
    }
    return (path, width)
}

// 两行字号与间距：go 较小在上，desk 较大在下
let goSize: CGFloat = 232
let deskSize: CGFloat = 340
let gap: CGFloat = -34

let goFont: CTFont = CTFontCreateWithFontDescriptor(fontDescriptor(size: goSize), goSize, nil)
let deskFont: CTFont = CTFontCreateWithFontDescriptor(fontDescriptor(size: deskSize), deskSize, nil)
let goAsc = CTFontGetAscent(goFont), goDsc = CTFontGetDescent(goFont)
let dAsc = CTFontGetAscent(deskFont), dDsc = CTFontGetDescent(deskFont)
let lineH1 = goAsc + goDsc
let lineH2 = dAsc + dDsc
let totalH = lineH1 + gap + lineH2
let top = size / 2 + totalH / 2
let bottom = size / 2 - totalH / 2
let goBaseline = top - goAsc
let deskBaseline = bottom + dDsc

let (goPath, _) = glyphPath(for: "go", font: goFont, baseline: goBaseline)
let (deskPath, deskWidth) = glyphPath(for: "desk", font: deskFont, baseline: deskBaseline)

let all = CGMutablePath()
all.addPath(goPath)
all.addPath(deskPath)

// 蓝 → 青线性渐变填充两行字母
ctx.saveGState()
ctx.addPath(all)
ctx.clip()
let colors = [blue, cyan] as CFArray
if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                             colors: colors, locations: [0, 1]) {
    ctx.drawLinearGradient(gradient,
                           start: CGPoint(x: size / 2 - deskWidth / 2, y: 0),
                           end: CGPoint(x: size / 2 + deskWidth / 2, y: 0),
                           options: [])
}
ctx.restoreGState()
ctx.restoreGState()

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
let output = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : URL(fileURLWithPath: "AppIcon.png")
if let data = rep.representation(using: .png, properties: [:]) {
    try? data.write(to: output)
}
NSGraphicsContext.restoreGraphicsState()
print(output.path)
