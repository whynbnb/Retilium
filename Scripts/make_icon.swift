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

func pointOnCircle(_ center: CGPoint, _ radius: CGFloat, _ degrees: CGFloat) -> CGPoint {
    let radians = degrees * .pi / 180
    return CGPoint(x: center.x + cos(radians) * radius, y: center.y + sin(radians) * radius)
}

// MARK: - Geometry

let tile = CGRect(x: 92, y: 92, width: 840, height: 840)
let radius: CGFloat = 188
let tilePath = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)

let center = CGPoint(x: 512, y: 512)
let hexRadius: CGFloat = 248
let hubRadius: CGFloat = 74

// Flat-top hexagon: right (amber), lower-right, lower-left, left, upper-left, upper-right.
let nodeAngles: [CGFloat] = [0, 60, 120, 180, 240, 300]
let hexNodes = nodeAngles.map { pointOnCircle(center, hexRadius, $0) }
let amberNode = hexNodes[0]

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

// Aurora glows: mint behind the mesh, indigo at lower left.
ctx.drawRadialGradient(radialGradient(0x1FE6D2, 0.50), startCenter: CGPoint(x: 600, y: 420), startRadius: 0,
                       endCenter: CGPoint(x: 600, y: 420), endRadius: 560, options: [])
ctx.drawRadialGradient(radialGradient(0x4C7DFF, 0.36), startCenter: CGPoint(x: 200, y: 790), startRadius: 0,
                       endCenter: CGPoint(x: 200, y: 790), endRadius: 480, options: [])

// Radar rings emitting from the hub.
for (index, r) in [352.0, 472.0, 592.0].enumerated() {
    let alpha: CGFloat = [0.15, 0.11, 0.075][index]
    ctx.setStrokeColor(color(0xB8FFF5, alpha))
    ctx.setLineWidth(index == 0 ? 4 : 3)
    ctx.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
}

// Sweep wedge from the hub, brightest on its leading edge (passes between amber and upper-right nodes).
let sweepEnd: CGFloat = -17 * .pi / 180
let sweepStart: CGFloat = -76 * .pi / 180
let sweepRadius: CGFloat = 640
let steps = 56
for i in 0..<steps {
    let t0 = CGFloat(i) / CGFloat(steps)
    let t1 = CGFloat(i + 1) / CGFloat(steps)
    let a0 = sweepStart + (sweepEnd - sweepStart) * t0
    let a1 = sweepStart + (sweepEnd - sweepStart) * t1
    let alpha = 0.008 + 0.23 * pow(t0, 2.4)
    ctx.beginPath()
    ctx.move(to: center)
    ctx.addArc(center: center, radius: sweepRadius, startAngle: a0, endAngle: a1, clockwise: false)
    ctx.closePath()
    ctx.setFillColor(color(0x2AF2DB, alpha))
    ctx.fillPath()
}

// Hexagonal mesh body: dark glassy fill for depth.
let hexBody = CGMutablePath()
hexBody.move(to: hexNodes[0])
for index in 1..<hexNodes.count {
    hexBody.addLine(to: hexNodes[index])
}
hexBody.closeSubpath()
ctx.addPath(hexBody)
ctx.setFillColor(color(0x042532, 0.42))
ctx.fillPath()

// Inner web: faint spokes and a concentric inner hexagon for a woven-net feel.
ctx.saveGState()
ctx.addPath(hexBody)
ctx.clip()
ctx.setStrokeColor(color(0x7FF2E6, 0.14))
ctx.setLineWidth(5)
ctx.setLineJoin(.round)
let innerHex = nodeAngles.map { pointOnCircle(center, hexRadius * 0.52, $0 + 30) }
ctx.move(to: innerHex[0])
for index in 1..<innerHex.count {
    ctx.addLine(to: innerHex[index])
}
ctx.addLine(to: innerHex[0])
ctx.strokePath()
for angle in stride(from: 30.0, through: 330.0, by: 60.0) {
    let p = pointOnCircle(center, hexRadius, CGFloat(angle))
    ctx.move(to: center)
    ctx.addLine(to: p)
}
ctx.strokePath()
ctx.restoreGState()

// Leading edge ray with glow.
let edgeEnd = pointOnCircle(center, 640, -17)
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 22, color: color(0x5CFFE9, 0.85))
ctx.setStrokeColor(color(0x9DFFF3, 0.90))
ctx.setLineWidth(6.5)
ctx.setLineCap(.round)
ctx.move(to: center)
ctx.addLine(to: edgeEnd)
ctx.strokePath()
ctx.restoreGState()

// Hexagon perimeter edges.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 16, color: color(0x38F0DE, 0.45))
ctx.setStrokeColor(color(0x93F3E8, 0.50))
ctx.setLineWidth(17)
ctx.setLineJoin(.round)
ctx.addPath(hexBody)
ctx.strokePath()
ctx.restoreGState()

// Spokes from the hub to each node.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 14, color: color(0x38F0DE, 0.40))
ctx.setStrokeColor(color(0xB2F8EF, 0.62))
ctx.setLineWidth(21)
ctx.setLineCap(.round)
for node in hexNodes {
    ctx.move(to: center)
    ctx.addLine(to: node)
}
ctx.strokePath()
ctx.restoreGState()

// Central hub: ring + beacon.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 26, color: color(0x2DF5DE, 0.85))
ctx.setStrokeColor(color(0xE9FFFC))
ctx.setLineWidth(15)
ctx.strokeEllipse(in: CGRect(x: center.x - hubRadius, y: center.y - hubRadius,
                             width: hubRadius * 2, height: hubRadius * 2))
ctx.restoreGState()
ctx.setFillColor(color(0x072E3E))
ctx.fillEllipse(in: CGRect(x: center.x - hubRadius + 8, y: center.y - hubRadius + 8,
                           width: (hubRadius - 8) * 2, height: (hubRadius - 8) * 2))
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 22, color: color(0x2DF5DE, 0.95))
ctx.setFillColor(color(0xEFFFFC))
ctx.fillEllipse(in: CGRect(x: center.x - 27, y: center.y - 27, width: 54, height: 54))
ctx.restoreGState()
ctx.setFillColor(color(0x0B4A58))
ctx.fillEllipse(in: CGRect(x: center.x - 13, y: center.y - 13, width: 26, height: 26))
ctx.setFillColor(color(0x8CFFF1))
ctx.fillEllipse(in: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12))

// Outer nodes.
struct IconNode {
    let position: CGPoint
    let r: CGFloat
    let hex: UInt32
    let ring: Bool
}
var nodes: [IconNode] = [
    IconNode(position: amberNode, r: 37, hex: 0xFFC266, ring: false),
]
for (index, position) in hexNodes.enumerated() where index != 0 {
    let isUpper: Bool = index == 4 || index == 5
    nodes.append(IconNode(position: position, r: isUpper ? 31 : 27, hex: isUpper ? 0xD2FFFA : 0xA6F7EC, ring: index == 5))
}

for node in nodes {
    let rect = CGRect(x: node.position.x - node.r, y: node.position.y - node.r,
                      width: node.r * 2, height: node.r * 2)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 26, color: color(node.hex, 0.92))
    ctx.setFillColor(color(node.hex))
    ctx.fillEllipse(in: rect)
    ctx.restoreGState()
    if node.ring {
        let outer = node.r + 16
        ctx.setStrokeColor(color(0xFFFFFF, 0.32))
        ctx.setLineWidth(3.5)
        ctx.strokeEllipse(in: CGRect(x: node.position.x - outer, y: node.position.y - outer,
                                     width: outer * 2, height: outer * 2))
    }
}

// Small satellite links extending the mesh beyond the hexagon.
let satellites: [(CGPoint, CGPoint, CGFloat, UInt32, Bool)] = [
    (hexNodes[5], CGPoint(x: 812, y: 222), 17, 0xB9FFF7, true),   // upper-right satellite
    (hexNodes[3], CGPoint(x: 214, y: 330), 14, 0x8CF2E7, false),  // upper-left satellite
    (hexNodes[2], CGPoint(x: 250, y: 800), 12, 0x74EBDF, false),  // lower-left satellite
]
ctx.setStrokeColor(color(0x86F4E8, 0.30))
ctx.setLineWidth(5)
ctx.setLineCap(.round)
for (from, to, _, _, _) in satellites {
    ctx.move(to: from)
    ctx.addLine(to: to)
}
ctx.strokePath()
for (_, to, r, hex, glow) in satellites {
    ctx.saveGState()
    if glow { ctx.setShadow(offset: .zero, blur: 24, color: color(hex, 0.9)) }
    ctx.setFillColor(color(hex))
    ctx.fillEllipse(in: CGRect(x: to.x - r, y: to.y - r, width: r * 2, height: r * 2))
    ctx.restoreGState()
}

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
