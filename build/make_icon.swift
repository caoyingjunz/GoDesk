import AppKit
import Foundation
import CoreGraphics

// 生成 GoDesk 应用图标 PNG：白色圆角底 + 两个横向折叠的 L 形块（蓝 + 青渐变）。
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
// 参考图配色
let blueDeep = rgb(34, 102, 255)   // #2266FF
let blueDeep2 = rgb(31, 70, 255)   // #1F46FF
let cyanLight = rgb(48, 194, 255)  // #30C2FF
let cyanLight2 = rgb(54, 226, 255) // #36E2FF

// CoreGraphics 原点在左下（y 向上）
ctx.saveGState()

// macOS 图标规范：内容区约占画布 80%，四周留透明边距，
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

// 两个圆角正方形，错位部分重叠。
let radius: CGFloat = 44
func fillSquare(_ rect: CGRect, from c1: CGColor, to c2: CGColor) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let colors = [c1, c2] as CFArray
    if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(g,
                               start: CGPoint(x: rect.minX, y: rect.maxY),
                               end: CGPoint(x: rect.maxX, y: rect.minY),
                               options: [])
    }
    ctx.restoreGState()
}

// 青色在右上（下层），蓝色在左下（上层），两者重叠约三成半面积。
// offset 为错位量（边长的 0.4），重叠边长 = side - offset = 边长的 0.6，整体居中。
let side: CGFloat = 460
let offset: CGFloat = side * 0.4
let origin: CGFloat = (size - (side + offset)) / 2
let cyanSquare = CGRect(x: origin + offset, y: origin + offset, width: side, height: side)
let blueSquare = CGRect(x: origin, y: origin, width: side, height: side)

fillSquare(cyanSquare, from: cyanLight, to: cyanLight2)
fillSquare(blueSquare, from: blueDeep, to: blueDeep2)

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
