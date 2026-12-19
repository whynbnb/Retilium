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

func radialGradient(_ hex: UInt32, _ alpha: CGFloat) -> CGGradient {
    CGGradient(colorsSpace: colorSpace,
               colors: [color(hex, alpha), color(hex, 0)] as CFArray,
               locations: [0, 1])!
}

// MARK: - Geometry

let tile = CGRect(x: 92, y: 92, width: 840, height: 840)
let radius: CGFloat = 188
let tilePath = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)

// The R monogram.
let stemX: CGFloat = 340
let bowlCX: CGFloat = 532
let bowlCY: CGFloat = 436
let bowlR: CGFloat = 136
let topY: CGFloat = 300          // top bar centerline
let bottomY: CGFloat = 572       // bowl bottom bar centerline
let stemBottomY: CGFloat = 724   // stem lower endpoint centerline
let legEnd = CGPoint(x: 668, y: 724)
let legStart = CGPoint(x: 556, y: 572)
let rStroke: CGFloat = 96

let rPath = CGMutablePath()
// Stem.
rPath.move(to: CGPoint(x: stemX, y: topY))
rPath.addLine(to: CGPoint(x: stemX, y: stemBottomY))
// Top bar + bowl arc + bottom bar.
rPath.move(to: CGPoint(x: stemX, y: topY))
rPath.addLine(to: CGPoint(x: bowlCX, y: topY))
rPath.addArc(center: CGPoint(x: bowlCX, y: bowlCY), radius: bowlR,
             startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
rPath.move(to: CGPoint(x: stemX, y: bottomY))
rPath.addLine(to: CGPoint(x: bowlCX, y: bottomY))
// Diagonal leg.
rPath.move(to: legStart)
rPath.addLine(to: legEnd)

let rStroked = rPath.copy(strokingWithWidth: rStroke, lineCap: .round, lineJoin: .round, miterLimit: 10)

// MARK: - Tile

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

// Base gradient: midnight indigo to deep teal.
let base = linearGradient([color(0x07142B), color(0x0A2C4A), color(0x076071)],
                          [0, 0.5, 1], from: CGPoint(x: 140, y: 70), to: CGPoint(x: 900, y: 960))
ctx.drawLinearGradient(base, start: CGPoint(x: 140, y: 70), end: CGPoint(x: 900, y: 960), options: [])

// Aurora glows: mint behind the bowl, indigo at lower left.
ctx.drawRadialGradient(radialGradient(0x1FE6D2, 0.50), startCenter: CGPoint(x: 640, y: 410), startRadius: 0,
                       endCenter: CGPoint(x: 640, y: 410), endRadius: 560, options: [])
ctx.drawRadialGradient(radialGradient(0x4C7DFF, 0.36), startCenter: CGPoint(x: 200, y: 780), startRadius: 0,
                       endCenter: CGPoint(x: 200, y: 780), endRadius: 480, options: [])

// Radar rings emitting from the R's eye.
let eye = CGPoint(x: 524, y: bowlCY)
for (index, r) in [250.0, 384.0, 520.0, 660.0].enumerated() {
    let alpha: CGFloat = [0.20, 0.14, 0.10, 0.065][index]
    ctx.setStrokeColor(color(0xB8FFF5, alpha))
    ctx.setLineWidth(index == 0 ? 4 : 3)
    ctx.strokeEllipse(in: CGRect(x: eye.x - r, y: eye.y - r, width: r * 2, height: r * 2))
}

// Sweep wedge from the same origin, brightest on its leading edge.
let sweepEnd: CGFloat = -22 * .pi / 180
let sweepStart: CGFloat = -84 * .pi / 180
let sweepRadius: CGFloat = 640
let steps = 52
for i in 0..<steps {
    let t0 = CGFloat(i) / CGFloat(steps)
    let t1 = CGFloat(i + 1) / CGFloat(steps)
    let a0 = sweepStart + (sweepEnd - sweepStart) * t0
    let a1 = sweepStart + (sweepEnd - sweepStart) * t1
    let alpha = 0.008 + 0.22 * pow(t0, 2.4)
    ctx.beginPath()
    ctx.move(to: eye)
    ctx.addArc(center: eye, radius: sweepRadius, startAngle: a0, endAngle: a1, clockwise: false)
    ctx.closePath()
    ctx.setFillColor(color(0x2AF2DB, alpha))
    ctx.fillPath()
}
// Leading edge ray with glow, fading at its far end.
let edgeEnd = CGPoint(x: eye.x + cos(sweepEnd) * 620, y: eye.y + sin(sweepEnd) * 620)
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 22, color: color(0x5CFFE9, 0.85))
ctx.setStrokeColor(color(0x9DFFF3, 0.90))
ctx.setLineWidth(6)
ctx.setLineCap(.round)
ctx.move(to: eye)
ctx.addLine(to: edgeEnd)
ctx.strokePath()
ctx.restoreGState()

// Network constellation nodes and links around the R.
struct Node {
    let x: CGFloat
    let y: CGFloat
    let r: CGFloat
    let hex: UInt32
    let glow: Bool
}
let nodes: [Node] = [
    Node(x: 798, y: 258, r: 19, hex: 0xB9FFF7, glow: true),    // upper right
    Node(x: 852, y: 482, r: 13, hex: 0x74EFE2, glow: false),   // right
    Node(x: 750, y: 812, r: 27, hex: 0xFFC56E, glow: true),    // amber destination at leg's end
    Node(x: 232, y: 262, r: 14, hex: 0x86F2E7, glow: false),   // upper left
    Node(x: 208, y: 664, r: 11, hex: 0x6FE9DD, glow: false),   // lower left
]
let links: [(CGPoint, CGPoint)] = [
    (CGPoint(x: 798, y: 258), CGPoint(x: 852, y: 482)),
    (CGPoint(x: 798, y: 258), CGPoint(x: 656, y: 304)),   // to bowl outer arc (upper right)
    (CGPoint(x: 852, y: 482), CGPoint(x: 716, y: 462)),   // to bowl outer arc (right)
    (CGPoint(x: 232, y: 262), CGPoint(x: 340, y: 300)),   // to stem top
    (CGPoint(x: 208, y: 664), CGPoint(x: 340, y: 650)),   // to stem lower
    (CGPoint(x: 668, y: 724), CGPoint(x: 750, y: 812)),   // leg tip to amber destination
]
ctx.setStrokeColor(color(0x86F4E8, 0.30))
ctx.setLineWidth(5)
ctx.setLineCap(.round)
for (a, b) in links {
    ctx.move(to: a)
    ctx.addLine(to: b)
}
ctx.strokePath()

// Nodes with soft glow.
for node in nodes {
    let rect = CGRect(x: node.x - node.r, y: node.y - node.r, width: node.r * 2, height: node.r * 2)
    ctx.saveGState()
    if node.glow {
        ctx.setShadow(offset: .zero, blur: 26, color: color(node.hex, 0.92))
    }
    ctx.setFillColor(color(node.hex))
    ctx.fillEllipse(in: rect)
    ctx.restoreGState()
    if node.hex == 0xB9FFF7 {
        let outer = node.r + 15
        ctx.setStrokeColor(color(0xFFFFFF, 0.30))
        ctx.setLineWidth(3)
        ctx.strokeEllipse(in: CGRect(x: node.x - outer, y: node.y - outer, width: outer * 2, height: outer * 2))
    }
}

// Subtle inner vignette at the bottom for depth.
let vignette = linearGradient([color(0x020812, 0.0), color(0x020812, 0.28)], [0.55, 1],
                              from: CGPoint(x: 512, y: 420), to: CGPoint(x: 512, y: 940))
ctx.drawLinearGradient(vignette, start: CGPoint(x: 512, y: 420), end: CGPoint(x: 512, y: 940), options: [])

// MARK: - R monogram

// Luminous halo behind the letter.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 40, color: color(0x3DF5E0, 0.46))
ctx.addPath(rStroked)
ctx.setFillColor(color(0xF2FFFC))
ctx.fillPath()
ctx.restoreGState()

// Letter body with a gentle top-to-bottom sheen.
ctx.saveGState()
ctx.addPath(rStroked)
ctx.clip()
let letter = linearGradient([color(0xFFFFFF), color(0xE4FBF6), color(0xBFEFEA)],
                            [0, 0.55, 1], from: CGPoint(x: 400, y: 240), to: CGPoint(x: 620, y: 790))
ctx.drawLinearGradient(letter, start: CGPoint(x: 400, y: 240), end: CGPoint(x: 620, y: 790), options: [])
ctx.restoreGState()

// Radar aperture inside the R's counter: rings + beacon.
ctx.setStrokeColor(color(0x0A5360, 0.30))
ctx.setLineWidth(7)
ctx.strokeEllipse(in: CGRect(x: eye.x - 58, y: eye.y - 58, width: 116, height: 116))
ctx.setStrokeColor(color(0x0A5360, 0.18))
ctx.setLineWidth(5)
ctx.strokeEllipse(in: CGRect(x: eye.x - 80, y: eye.y - 80, width: 160, height: 160))

ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 16, color: color(0x19D8C4, 0.9))
ctx.setFillColor(color(0x0E8E93))
ctx.fillEllipse(in: CGRect(x: eye.x - 26, y: eye.y - 26, width: 52, height: 52))
ctx.restoreGState()
ctx.setFillColor(color(0xD8FFF9))
ctx.fillEllipse(in: CGRect(x: eye.x - 11, y: eye.y - 11, width: 22, height: 22))

// Inner rim highlight.
ctx.setStrokeColor(color(0xFFFFFF, 0.15))
ctx.setLineWidth(5)
ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 4, dy: 4), cornerWidth: radius - 4, cornerHeight: radius - 4, transform: nil))
ctx.strokePath()

ctx.restoreGState()

guard let image = ctx.makeImage() else { fatalError("Unable to render icon") }
let rep = NSBitmapImageRep(cgImage: image)
guard let data = rep.representation(using: .png, properties: [:]) else { fatalError("Unable to encode PNG") }
try data.write(to: URL(fileURLWithPath: outputPath))
print("Wrote \(outputPath)")
