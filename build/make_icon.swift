import AppKit
import Foundation
import CoreGraphics

// 生成 GoDesk 应用图标 PNG：白色圆角底 + 两个交叠折叠的圆角菱形（蓝 + 青渐变）。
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

// 圆角菱形路径（以原点为中心）：四个顶点 top/right/bottom/left，每个顶点用二次贝塞尔做圆角
func roundedDiamond(halfW: CGFloat, halfH: CGFloat, radius r: CGFloat) -> CGPath {
    let top = CGPoint(x: 0, y: halfH)
    let right = CGPoint(x: halfW, y: 0)
    let bottom = CGPoint(x: 0, y: -halfH)
    let left = CGPoint(x: -halfW, y: 0)

    func insetPoint(_ v: CGPoint, _ n: CGPoint, _ dist: CGFloat) -> CGPoint {
        let dx = n.x - v.x, dy = n.y - v.y
        let len = hypot(dx, dy)
        return CGPoint(x: v.x + dx / len * dist, y: v.y + dy / len * dist)
    }

    let p = CGMutablePath()
    p.move(to: insetPoint(top, right, r))
    p.addLine(to: insetPoint(right, top, r))
    p.addQuadCurve(to: insetPoint(right, bottom, r), control: right)
    p.addLine(to: insetPoint(bottom, right, r))
    p.addQuadCurve(to: insetPoint(bottom, left, r), control: bottom)
    p.addLine(to: insetPoint(left, bottom, r))
    p.addQuadCurve(to: insetPoint(left, top, r), control: left)
    p.addLine(to: insetPoint(top, left, r))
    p.addQuadCurve(to: insetPoint(top, right, r), control: top)
    p.closeSubpath()
    return p
}

// 将菱形平移 + 旋转到目标位置
func placedDiamond(halfW: CGFloat, halfH: CGFloat, radius: CGFloat,
                   center: CGPoint, angle: CGFloat) -> CGPath {
    let base = roundedDiamond(halfW: halfW, halfH: halfH, radius: radius)
    var t = CGAffineTransform(translationX: center.x, y: center.y)
    t = t.rotated(by: angle)
    return base.copy(using: &t) ?? base
}

func fill(_ path: CGPath, from c1: CGColor, to c2: CGColor,
          start: CGPoint, end: CGPoint) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let colors = [c1, c2] as CFArray
    if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(g, start: start, end: end, options: [])
    }
    ctx.restoreGState()
}

// 参考图1：青色横菱形（偏左下）+ 蓝色竖菱形（偏右上）交叠折叠
// 放大图形占比，避免图标中央显得空。
let cyanHalfW: CGFloat = 366
let cyanHalfH: CGFloat = 183
let blueHalfW: CGFloat = 193
let blueHalfH: CGFloat = 366
let cyanCenter = CGPoint(x: 492, y: 432)
let blueCenter = CGPoint(x: 614, y: 536)
let cyanDiamond = placedDiamond(halfW: cyanHalfW, halfH: cyanHalfH, radius: 56,
                                center: cyanCenter, angle: -0.12)
let blueDiamond = placedDiamond(halfW: blueHalfW, halfH: blueHalfH, radius: 56,
                                center: blueCenter, angle: -0.16)

// 先画青色（下层），再画蓝色（上层）
fill(cyanDiamond, from: cyanLight, to: cyanLight2,
     start: CGPoint(x: cyanCenter.x - cyanHalfW, y: cyanCenter.y + cyanHalfH),
     end: CGPoint(x: cyanCenter.x + cyanHalfW, y: cyanCenter.y - cyanHalfH))
fill(blueDiamond, from: blueDeep, to: blueDeep2,
     start: CGPoint(x: blueCenter.x - blueHalfW, y: blueCenter.y + blueHalfH),
     end: CGPoint(x: blueCenter.x + blueHalfW, y: blueCenter.y - blueHalfH))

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
