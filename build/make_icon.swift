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

// 横向折叠块：一个横条 + 一个向下延伸的竖条，用圆角矩形交叠拼成 L 形。
// 同色交叠自然融合，连接处饱满。
let radius: CGFloat = 34
func roundedRect(_ rect: CGRect) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}
func fillFold(horizontal: CGRect, vertical: CGRect, from c1: CGColor, to c2: CGColor) {
    let bbox = horizontal.union(vertical)
    let colors = [c1, c2] as CFArray
    guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                             colors: colors, locations: [0, 1]) else { return }
    ctx.saveGState()
    ctx.addPath(roundedRect(horizontal))
    ctx.addPath(roundedRect(vertical))
    ctx.clip()
    ctx.drawLinearGradient(g,
                           start: CGPoint(x: bbox.minX, y: bbox.maxY),
                           end: CGPoint(x: bbox.maxX, y: bbox.minY),
                           options: [])
    ctx.restoreGState()
}

// 参考图：两个横向折叠的 L 形块交叠。
// 青色在右上（下层）：横条在上，竖条在右端向下。
let cyanH = CGRect(x: 380, y: 540, width: 540, height: 260)
let cyanV = CGRect(x: 680, y: 300, width: 240, height: 500)
// 蓝色在左下（上层）：横条在上，竖条在中偏右向下。
let blueH = CGRect(x: 100, y: 400, width: 500, height: 260)
let blueV = CGRect(x: 300, y: 180, width: 240, height: 480)

fillFold(horizontal: cyanH, vertical: cyanV, from: cyanLight, to: cyanLight2)
fillFold(horizontal: blueH, vertical: blueV, from: blueDeep, to: blueDeep2)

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
