#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders the Retilium app icon at 1024×1024. Usage: swift Scripts/make_icon.swift <output.png>
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let size: CGFloat = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8,
                          bytesPerRow: 0, space: colorSpace,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("Unable to create bitmap context")
}
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xff) / 255
    let g = CGFloat((hex >> 8) & 0xff) / 255
    let b = CGFloat(hex & 0xff) / 255
    return CGColor(colorSpace: colorSpace, components: [r, g, b, alpha])!
}

func linearGradient(_ colors: [CGColor], _ locations: [CGFloat], from: CGPoint, to: CGPoint) -> CGGradient {
    CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: locations)!
}

// macOS-style icon tile with generous transparent margin.
let tile = CGRect(x: 92, y: 92, width: 840, height: 840)
let radius: CGFloat = 188
let tilePath = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)

// Soft drop shadow beneath the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 22), blur: 42, color: color(0x00131E, 0.42))
ctx.addPath(tilePath)
ctx.setFillColor(color(0x071B2C))
ctx.fillPath()
ctx.restoreGState()

// Clip to tile.
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()

// Base gradient.
let base = linearGradient([color(0x06182A), color(0x0A3244), color(0x075C63)],
                          [0, 0.52, 1], from: CGPoint(x: 150, y: 80), to: CGPoint(x: 900, y: 960))
ctx.drawLinearGradient(base, start: CGPoint(x: 150, y: 80), end: CGPoint(x: 900, y: 960), options: [])

// Teal/blue glows.
let glow1 = CGGradient(colorsSpace: colorSpace,
                       colors: [color(0x19E3CF, 0.62), color(0x19E3CF, 0.0)] as CFArray,
                       locations: [0, 1])!
ctx.drawRadialGradient(glow1, startCenter: CGPoint(x: 690, y: 720), startRadius: 0,
                       endCenter: CGPoint(x: 690, y: 720), endRadius: 520, options: [])
let glow2 = CGGradient(colorsSpace: colorSpace,
                       colors: [color(0x4C7DFF, 0.45), color(0x4C7DFF, 0.0)] as CFArray,
                       locations: [0, 1])!
ctx.drawRadialGradient(glow2, startCenter: CGPoint(x: 240, y: 220), startRadius: 0,
                       endCenter: CGPoint(x: 240, y: 220), endRadius: 430, options: [])

// Subtle dot grid in the corners.
ctx.setFillColor(color(0xFFFFFF, 0.055))
for gx in stride(from: 150.0, through: 880.0, by: 46.0) {
    for gy in stride(from: 150.0, through: 880.0, by: 46.0) {
        let dx = gx - 512, dy = gy - 548
        if sqrt(dx * dx + dy * dy) > 400 {
            ctx.fillEllipse(in: CGRect(x: gx - 2.3, y: gy - 2.3, width: 4.6, height: 4.6))
        }
    }
}

let center = CGPoint(x: 512, y: 548)

// Radar rings.
for (index, r) in [92.0, 190.0, 292.0, 398.0].enumerated() {
    let alpha: CGFloat = [0.30, 0.22, 0.17, 0.12][index]
    ctx.setStrokeColor(color(0xFFFFFF, alpha))
    ctx.setLineWidth(index == 0 ? 3.5 : 2.5)
    ctx.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
}

// Cross hairs.
ctx.saveGState()
ctx.setStrokeColor(color(0xFFFFFF, 0.10))
ctx.setLineWidth(2.5)
ctx.move(to: CGPoint(x: 512, y: 128))
ctx.addLine(to: CGPoint(x: 512, y: 948))
ctx.move(to: CGPoint(x: 128, y: 548))
ctx.addLine(to: CGPoint(x: 896, y: 548))
ctx.strokePath()
ctx.restoreGState()

// Radar sweep wedge: 62° sweep, brightest on the leading edge.
let sweepStart: CGFloat = -104 * .pi / 180
let sweepEnd: CGFloat = -40 * .pi / 180
let steps = 46
for i in 0..<steps {
    let t0 = CGFloat(i) / CGFloat(steps)
    let t1 = CGFloat(i + 1) / CGFloat(steps)
    let a0 = sweepStart + (sweepEnd - sweepStart) * t0
    let a1 = sweepStart + (sweepEnd - sweepStart) * t1
    let alpha = 0.015 + 0.24 * pow(t0, 2.2)
    ctx.beginPath()
    ctx.move(to: center)
    ctx.addArc(center: center, radius: 392, startAngle: a0, endAngle: a1, clockwise: false)
    ctx.closePath()
    ctx.setFillColor(color(0x25F3DA, alpha))
    ctx.fillPath()
}
// Leading edge line with glow.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 24, color: color(0x50FFE8, 0.9))
ctx.setStrokeColor(color(0x8CFFF1, 0.92))
ctx.setLineWidth(5)
ctx.move(to: center)
let edge = CGPoint(x: center.x + cos(sweepEnd) * 392, y: center.y + sin(sweepEnd) * 392)
ctx.addLine(to: edge)
ctx.strokePath()
ctx.restoreGState()

// Network constellation lines.
let nodes: [(CGFloat, CGFloat, CGFloat, UInt32, Bool)] = [
    (592, 300, 13, 0xB6FFF6, true),    // top, near sweep edge
    (712, 418, 10, 0x67EADF, false),
    (774, 646, 12, 0xFFC66D, true),    // amber accent node
    (638, 786, 10, 0x76EFE3, false),
    (386, 742, 9, 0x8DF4EA, false),
    (287, 470, 11, 0x6DE9DE, false),
    (360, 282, 8, 0x9BF7EF, false),
]
ctx.setStrokeColor(color(0x7CF4E8, 0.28))
ctx.setLineWidth(3)
for (a, b) in [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 6), (6, 0), (1, 6), (2, 5)] {
    ctx.move(to: CGPoint(x: nodes[a].0, y: nodes[a].1))
    ctx.addLine(to: CGPoint(x: nodes[b].0, y: nodes[b].1))
}
ctx.strokePath()

// Nodes with glow.
for node in nodes {
    let rect = CGRect(x: node.0 - node.2, y: node.1 - node.2, width: node.2 * 2, height: node.2 * 2)
    ctx.saveGState()
    if node.4 {
        ctx.setShadow(offset: .zero, blur: 26, color: color(node.3, 0.95))
    }
    ctx.setFillColor(color(node.3))
    ctx.fillEllipse(in: rect)
    ctx.restoreGState()
    if node.4 {
        ctx.setStrokeColor(color(0xFFFFFF, 0.35))
        ctx.setLineWidth(2)
        let outer = node.2 + 13
        ctx.strokeEllipse(in: CGRect(x: node.0 - outer, y: node.1 - outer, width: outer * 2, height: outer * 2))
    }
}

// Center beacon.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 30, color: color(0x2DF5DE, 0.95))
ctx.setFillColor(color(0xE9FFFC))
ctx.fillEllipse(in: CGRect(x: center.x - 24, y: center.y - 24, width: 48, height: 48))
ctx.restoreGState()
ctx.setStrokeColor(color(0x2DF5DE, 0.85))
ctx.setLineWidth(6)
ctx.strokeEllipse(in: CGRect(x: center.x - 44, y: center.y - 44, width: 88, height: 88))
ctx.setFillColor(color(0x0B3342))
ctx.fillEllipse(in: CGRect(x: center.x - 14, y: center.y - 14, width: 28, height: 28))
ctx.setFillColor(color(0x7CFFF0))
ctx.fillEllipse(in: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12))

// Inner rim highlight.
ctx.setStrokeColor(color(0xFFFFFF, 0.16))
ctx.setLineWidth(5)
ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 4, dy: 4), cornerWidth: radius - 4, cornerHeight: radius - 4, transform: nil))
ctx.strokePath()

ctx.restoreGState()

guard let image = ctx.makeImage() else { fatalError("Unable to render icon") }
let rep = NSBitmapImageRep(cgImage: image)
guard let data = rep.representation(using: .png, properties: [:]) else { fatalError("Unable to encode PNG") }
try data.write(to: URL(fileURLWithPath: outputPath))
print("Wrote \(outputPath)")
