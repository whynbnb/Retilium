import SwiftUI

struct SignalBarsView: View {
    let rssi: Int
    var bluetooth: Bool = false
    var tint: Color? = nil
    var dimmed: Bool = false

    private var filled: Int {
        SignalQuality.bars(forRSSI: rssi, bluetooth: bluetooth)
    }

    private var color: Color {
        tint ?? Theme.signalColor(forRSSI: rssi)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.6) {
            ForEach(0..<4, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1.6, style: .continuous)
                    .fill(index < filled && !dimmed ? color : Color.primary.opacity(dimmed ? 0.16 : 0.13))
                    .frame(width: 4.2, height: 5 + CGFloat(index) * 4.2)
            }
        }
        .frame(height: 19, alignment: .bottom)
    }
}

struct SignalGaugeView: View {
    let rssi: Int
    var size: CGFloat = 138
    var bluetooth: Bool = false
    var onDark: Bool = true

    private var score: Double {
        min(max(SignalQuality.score(forRSSI: rssi), 0.03), 1)
    }

    private var tint: Color {
        Theme.signalColor(forRSSI: rssi)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke((onDark ? Color.white : Color.primary).opacity(0.12), lineWidth: 8)
            Circle()
                .trim(from: 0, to: score)
                .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 1) {
                Text("\(rssi)")
                    .font(.display(size * 0.27, .bold))
                    .monospacedDigit()
                    .foregroundStyle(onDark ? .white : .primary)
                Text("dBm")
                    .font(.system(size: size * 0.085, weight: .semibold))
                    .foregroundStyle((onDark ? Color.white : Color.primary).opacity(0.55))
            }
        }
        .frame(width: size, height: size)
    }
}

struct RSSISparkline: View {
    let samples: [RSSISample]
    var tint: Color = Theme.accentBright
    var showFill: Bool = true
    var onDark: Bool = true

    var body: some View {
        ZStack {
            Canvas { context, size in
                guard !samples.isEmpty else { return }
                let inset: CGFloat = 6
                let usableWidth = max(1, size.width - inset * 2)
                let usableHeight = max(1, size.height - inset * 2)

                // Reference grid.
                for fraction in [0.25, 0.5, 0.75] {
                    var line = Path()
                    let y = inset + usableHeight * fraction
                    line.move(to: CGPoint(x: inset, y: y))
                    line.addLine(to: CGPoint(x: size.width - inset, y: y))
                    context.stroke(line, with: .color((onDark ? Color.white : Color.primary).opacity(onDark ? 0.07 : 0.06)), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
                }

                let values = samples.map(\.rssi)
                let low = Double((values.min() ?? -90) - 4)
                let high = Double((values.max() ?? -40) + 4)
                let span = max(6, high - low)
                let count = samples.count

                func point(at index: Int) -> CGPoint {
                    let x: CGFloat
                    if count == 1 {
                        x = size.width - inset
                    } else {
                        x = inset + usableWidth * CGFloat(index) / CGFloat(count - 1)
                    }
                    let normalized = (Double(samples[index].rssi) - low) / span
                    let y = inset + usableHeight * CGFloat(1 - normalized)
                    return CGPoint(x: x, y: y)
                }

                if count >= 2 {
                    var line = Path()
                    let first = point(at: 0)
                    line.move(to: first)
                    for index in 1..<count {
                        let previous = point(at: index - 1)
                        let current = point(at: index)
                        let mid = CGPoint(x: (previous.x + current.x) / 2, y: (previous.y + current.y) / 2)
                        line.addQuadCurve(to: mid, control: previous)
                    }
                    if let last = samples.indices.last.map({ point(at: $0) }) {
                        line.addLine(to: last)
                    }

                    if showFill {
                        var area = line
                        area.addLine(to: CGPoint(x: size.width - inset, y: size.height))
                        area.addLine(to: CGPoint(x: inset, y: size.height))
                        area.closeSubpath()
                        context.fill(area, with: .color(tint.opacity(0.12)))
                    }
                    context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }

                let lastPoint = point(at: count - 1)
                let dot = Path(ellipseIn: CGRect(x: lastPoint.x - 3, y: lastPoint.y - 3, width: 6, height: 6))
                context.fill(dot, with: .color(onDark ? .white : tint))
            }
            if samples.isEmpty {
                Text(L("正在采集信号样本…", "Collecting signal samples…"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle((onDark ? Color.white : Color.secondary).opacity(onDark ? 0.45 : 0.8))
            }
        }
    }
}

/// Lightweight radar sweep shown only while an active scan is running.
struct RadarSweepView: View {
    var tint: Color = Theme.accentBright
    var showsNodes: Bool = true
    var opacity: Double = 1
    var period: Double = 3.2
    @Environment(\.colorScheme) private var colorScheme

    private static let nodes: [(angle: Double, fraction: Double, size: CGFloat)] = [
        (0.62, 0.54, 3.6), (1.35, 0.82, 2.8), (2.25, 0.44, 3.2),
        (2.95, 0.86, 3.8), (3.75, 0.66, 2.8), (4.72, 0.80, 3.0),
        (5.45, 0.50, 2.6)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: false)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 * 0.88
                guard radius > 8 else { return }
                context.opacity = opacity
                let lineColor: Color = colorScheme == .dark ? .white : .primary

                for (index, fraction) in [0.34, 0.62, 0.9].enumerated() {
                    let r = radius * fraction
                    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    context.stroke(Path(ellipseIn: rect), with: .color(lineColor.opacity([0.16, 0.10, 0.07][index])), lineWidth: 1)
                }
                var cross = Path()
                cross.move(to: CGPoint(x: center.x - radius, y: center.y))
                cross.addLine(to: CGPoint(x: center.x + radius, y: center.y))
                cross.move(to: CGPoint(x: center.x, y: center.y - radius))
                cross.addLine(to: CGPoint(x: center.x, y: center.y + radius))
                context.stroke(cross, with: .color(lineColor.opacity(0.07)), lineWidth: 1)

                // Sweep wedge: a handful of flat segments instead of a per-frame glow.
                let sweep = (time.truncatingRemainder(dividingBy: period) / period) * .pi * 2
                let sweepWidth: Double = 0.95
                let segments = 8
                for i in 0..<segments {
                    let t0 = Double(i) / Double(segments)
                    let t1 = Double(i + 1) / Double(segments)
                    let a0 = sweep - sweepWidth * (1 - t0)
                    let a1 = sweep - sweepWidth * (1 - t1)
                    var wedge = Path()
                    wedge.move(to: center)
                    wedge.addArc(center: center, radius: radius * 0.9, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                    wedge.closeSubpath()
                    context.fill(wedge, with: .color(tint.opacity(0.03 + 0.20 * t0 * t0)))
                }
                var edge = Path()
                edge.move(to: center)
                edge.addLine(to: CGPoint(x: center.x + cos(sweep) * radius * 0.9, y: center.y + sin(sweep) * radius * 0.9))
                context.stroke(edge, with: .color(tint.opacity(0.55)), lineWidth: 1.5)

                if showsNodes {
                    for node in Self.nodes {
                        let x = center.x + cos(node.angle) * radius * node.fraction
                        let y = center.y + sin(node.angle) * radius * node.fraction
                        context.fill(
                            Path(ellipseIn: CGRect(x: x - node.size, y: y - node.size, width: node.size * 2, height: node.size * 2)),
                            with: .color(tint.opacity(0.7))
                        )
                    }
                }

                context.fill(Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)), with: .color(tint.opacity(0.95)))
            }
        }
    }
}

/// Static status dot used in headers/rows. No continuous animation.
struct LiveWaveIndicator: View {
    var tint: Color = Theme.accent

    var body: some View {
        Circle()
            .fill(tint)
            .frame(width: 6, height: 6)
    }
}
