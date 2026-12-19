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

// Radar origin, nudged slightly off the tile center so the composition stays organic.
let beacon = CGPoint(x: 500, y: 548)

struct ConstellationNode {
    enum Kind {
        case filled
        case hollow
    }
    let position: CGPoint
    let r: CGFloat
    let hex: UInt32
    let kind: Kind
    let glow: Bool
    let ring: Bool
}

// Deliberately uneven placement, sizes and spacing: a natural constellation rather than a polygon.
let n1 = CGPoint(x: 640, y: 292)   // upper-right hollow beacon, near the sweep edge
let n2 = CGPoint(x: 790, y: 440)   // right
let n3 = CGPoint(x: 742, y: 690)   // lower-right amber destination
let n4 = CGPoint(x: 560, y: 792)   // bottom
let n5 = CGPoint(x: 330, y: 742)   // lower-left
let n6 = CGPoint(x: 252, y: 500)   // left
let n7 = CGPoint(x: 352, y: 258)   // upper-left

let constellation: [ConstellationNode] = [
    ConstellationNode(position: n1, r: 31, hex: 0xEAFFFC, kind: .hollow, glow: true, ring: false),
    ConstellationNode(position: n2, r: 18, hex: 0x8EF2E7, kind: .filled, glow: false, ring: false),
    ConstellationNode(position: n3, r: 36, hex: 0xFFC266, kind: .filled, glow: true, ring: true),
    ConstellationNode(position: n4, r: 22, hex: 0xAAF8EE, kind: .filled, glow: false, ring: false),
    ConstellationNode(position: n5, r: 17, hex: 0x7FEFE3, kind: .filled, glow: false, ring: false),
    ConstellationNode(position: n6, r: 25, hex: 0xC4FBF3, kind: .filled, glow: true, ring: false),
    ConstellationNode(position: n7, r: 20, hex: 0x9BF5EB, kind: .filled, glow: false, ring: false),
]

// Perimeter path plus a few cross links that form loose triangles.
let primaryLinks: [(CGPoint, CGPoint)] = [
    (n1, n2), (n2, n3), (n3, n4), (n4, n5), (n5, n6), (n6, n7), (n7, n1),
    (n1, n3), (n2, n7), (n4, n6),
]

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

// Aurora glows: mint behind the constellation, indigo at lower left, a faint warm halo under amber.
ctx.drawRadialGradient(radialGradient(0x1FE6D2, 0.50), startCenter: CGPoint(x: 620, y: 380), startRadius: 0,
                       endCenter: CGPoint(x: 620, y: 380), endRadius: 560, options: [])
ctx.drawRadialGradient(radialGradient(0x4C7DFF, 0.36), startCenter: CGPoint(x: 200, y: 800), startRadius: 0,
                       endCenter: CGPoint(x: 200, y: 800), endRadius: 480, options: [])
ctx.drawRadialGradient(radialGradient(0xFFB45C, 0.13), startCenter: n3, startRadius: 0,
                       endCenter: n3, endRadius: 220, options: [])

// Radar range rings emitting from the beacon.
let rangeRadii: [CGFloat] = [150, 276, 404, 536]
for (index, r) in rangeRadii.enumerated() {
    let alpha: CGFloat = [0.22, 0.17, 0.125, 0.085][index]
    ctx.setStrokeColor(color(0xB8FFF5, alpha))
    ctx.setLineWidth(index == 0 ? 5 : 4.5 - CGFloat(index) * 0.35)
    ctx.strokeEllipse(in: CGRect(x: beacon.x - r, y: beacon.y - r, width: r * 2, height: r * 2))
}

// Sweep wedge from the beacon, brightest on its leading edge.
let sweepEnd: CGFloat = -32 * .pi / 180
let sweepStart: CGFloat = -112 * .pi / 180
let sweepRadius: CGFloat = 680
let steps = 60
for i in 0..<steps {
    let t0 = CGFloat(i) / CGFloat(steps)
    let t1 = CGFloat(i + 1) / CGFloat(steps)
    let a0 = sweepStart + (sweepEnd - sweepStart) * t0
    let a1 = sweepStart + (sweepEnd - sweepStart) * t1
    let alpha = 0.010 + 0.42 * pow(t0, 2.0)
    ctx.beginPath()
    ctx.move(to: beacon)
    ctx.addArc(center: beacon, radius: sweepRadius, startAngle: a0, endAngle: a1, clockwise: false)
    ctx.closePath()
    ctx.setFillColor(color(0x2AF2DB, alpha))
    ctx.fillPath()
}

// Trailing afterglow ray, suggesting a rotating sweep.
let echoAngle: CGFloat = -46 * .pi / 180
let echoEnd = CGPoint(x: beacon.x + cos(echoAngle) * 610, y: beacon.y + sin(echoAngle) * 610)
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 14, color: color(0x5CFFE9, 0.55))
ctx.setStrokeColor(color(0x7CF6E8, 0.42))
ctx.setLineWidth(5)
ctx.setLineCap(.round)
ctx.move(to: beacon)
ctx.addLine(to: echoEnd)
ctx.strokePath()
ctx.restoreGState()

// Each range ring lights up where the sweep edge crosses it: the "ping" of a scan.
for r in rangeRadii {
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 14, color: color(0x8CFFF1, 0.85))
    ctx.setStrokeColor(color(0xC8FFF8, 0.88))
    ctx.setLineWidth(6)
    ctx.setLineCap(.round)
    ctx.addArc(center: beacon, radius: r, startAngle: sweepEnd - 0.10, endAngle: sweepEnd + 0.045, clockwise: false)
    ctx.strokePath()
    ctx.restoreGState()
}

// Leading edge ray with glow and a bright inner core.
let edgeEnd = CGPoint(x: beacon.x + cos(sweepEnd) * 690, y: beacon.y + sin(sweepEnd) * 690)
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 30, color: color(0x5CFFE9, 0.95))
ctx.setStrokeColor(color(0xA6FFF4, 0.96))
ctx.setLineWidth(10.5)
ctx.setLineCap(.round)
ctx.move(to: beacon)
ctx.addLine(to: edgeEnd)
ctx.strokePath()
ctx.restoreGState()
ctx.setStrokeColor(color(0xFFFFFF, 0.75))
ctx.setLineWidth(3.5)
ctx.setLineCap(.round)
ctx.move(to: beacon)
ctx.addLine(to: edgeEnd)
ctx.strokePath()

// Constellation links: kept faint so the glowing device nodes carry the composition.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 10, color: color(0x38F0DE, 0.26))
ctx.setStrokeColor(color(0x9AF4E9, 0.25))
ctx.setLineWidth(8)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
for (a, b) in primaryLinks {
    ctx.move(to: a)
    ctx.addLine(to: b)
}
ctx.strokePath()
ctx.restoreGState()
// Hair-thin core highlight, just enough to suggest a fiber link.
ctx.setStrokeColor(color(0xEFFFFC, 0.15))
ctx.setLineWidth(2.5)
ctx.setLineCap(.round)
for (a, b) in primaryLinks {
    ctx.move(to: a)
    ctx.addLine(to: b)
}
ctx.strokePath()

// Node glows and fills.
for node in constellation {
    let p = node.position
    switch node.kind {
    case .filled:
        let rect = CGRect(x: p.x - node.r, y: p.y - node.r, width: node.r * 2, height: node.r * 2)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: node.glow ? 32 : 20, color: color(node.hex, node.glow ? 0.95 : 0.72))
        ctx.setFillColor(color(node.hex))
        ctx.fillEllipse(in: rect)
        ctx.restoreGState()
        // Small highlight for a glassy, dimensional feel on the larger nodes.
        if node.r >= 22 {
            ctx.setFillColor(color(0xFFFFFF, 0.30))
            ctx.fillEllipse(in: CGRect(x: p.x - node.r * 0.40, y: p.y - node.r * 0.46,
                                       width: node.r * 0.52, height: node.r * 0.52))
        }
        if node.ring {
            let outer = node.r + 18
            ctx.setStrokeColor(color(node.hex, 0.38))
            ctx.setLineWidth(4.5)
            ctx.strokeEllipse(in: CGRect(x: p.x - outer, y: p.y - outer, width: outer * 2, height: outer * 2))
        }
    case .hollow:
        let outer = node.r + 6
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 34, color: color(node.hex, 0.95))
        ctx.setStrokeColor(color(node.hex))
        ctx.setLineWidth(13)
        ctx.strokeEllipse(in: CGRect(x: p.x - node.r, y: p.y - node.r, width: node.r * 2, height: node.r * 2))
        ctx.restoreGState()
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 14, color: color(node.hex, 0.9))
        ctx.setFillColor(color(node.hex))
        ctx.fillEllipse(in: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22))
        ctx.restoreGState()
        ctx.setStrokeColor(color(0xFFFFFF, 0.30))
        ctx.setLineWidth(3.5)
        ctx.strokeEllipse(in: CGRect(x: p.x - outer, y: p.y - outer, width: outer * 2, height: outer * 2))
    }
}

// Central beacon: bearing dial, bold ring, dark aperture, layered core.
let dialInner: CGFloat = 100
for i in 0..<48 {
    let angle = (CGFloat(i) * 7.5 - 90) * .pi / 180
    let isMajor = i % 6 == 0
    let dialOuter: CGFloat = isMajor ? 124 : 111
    ctx.setStrokeColor(color(0xA6FFF4, isMajor ? 0.42 : 0.24))
    ctx.setLineWidth(isMajor ? 4.5 : 3)
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: beacon.x + cos(angle) * dialInner, y: beacon.y + sin(angle) * dialInner))
    ctx.addLine(to: CGPoint(x: beacon.x + cos(angle) * dialOuter, y: beacon.y + sin(angle) * dialOuter))
    ctx.strokePath()
}

ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 30, color: color(0x2DF5DE, 0.9))
ctx.setStrokeColor(color(0xF2FFFC))
ctx.setLineWidth(16)
ctx.strokeEllipse(in: CGRect(x: beacon.x - 60, y: beacon.y - 60, width: 120, height: 120))
ctx.restoreGState()
ctx.setFillColor(color(0x072C3C))
ctx.fillEllipse(in: CGRect(x: beacon.x - 52, y: beacon.y - 52, width: 104, height: 104))
ctx.setStrokeColor(color(0x2DF5DE, 0.45))
ctx.setLineWidth(4)
ctx.strokeEllipse(in: CGRect(x: beacon.x - 40, y: beacon.y - 40, width: 80, height: 80))
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 22, color: color(0x2DF5DE, 0.95))
ctx.setFillColor(color(0xEFFFFC))
ctx.fillEllipse(in: CGRect(x: beacon.x - 24, y: beacon.y - 24, width: 48, height: 48))
ctx.restoreGState()
ctx.setFillColor(color(0x0B4A58))
ctx.fillEllipse(in: CGRect(x: beacon.x - 12, y: beacon.y - 12, width: 24, height: 24))
ctx.setFillColor(color(0x8CFFF1))
ctx.fillEllipse(in: CGRect(x: beacon.x - 5, y: beacon.y - 5, width: 10, height: 10))

// Subtle inner vignette at the bottom for depth.
let vignette = linearGradient([color(0x020812, 0.0), color(0x020812, 0.28)], [0.55, 1],
                              from: CGPoint(x: 512, y: 420), to: CGPoint(x: 512, y: 940))
ctx.drawLinearGradient(vignette, start: CGPoint(x: 512, y: 420), end: CGPoint(x: 512, y: 940), options: [])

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
