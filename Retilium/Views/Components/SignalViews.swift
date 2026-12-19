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
                .stroke((onDark ? Color.white : Color.primary).opacity(0.12), lineWidth: 9)
            Circle()
                .trim(from: 0, to: score)
                .stroke(
                    AngularGradient(colors: [tint.opacity(0.55), tint, Theme.accentBright], center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * score)),
                    style: StrokeStyle(lineWidth: 9, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: tint.opacity(0.5), radius: 8)
                .animation(.easeOut(duration: 0.45), value: score)
            VStack(spacing: 1) {
                Text("\(rssi)")
                    .font(.rounded(size * 0.27, .bold))
                    .monospacedDigit()
                    .foregroundStyle(onDark ? .white : .primary)
                    .contentTransition(.numericText())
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
                        context.fill(
                            area,
                            with: .linearGradient(
                                Gradient(colors: [tint.opacity(0.30), tint.opacity(0.0)]),
                                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)
                            )
                        )
                    }
                    context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                }

                let lastPoint = point(at: count - 1)
                let halo = Path(ellipseIn: CGRect(x: lastPoint.x - 5.5, y: lastPoint.y - 5.5, width: 11, height: 11))
                context.fill(halo, with: .color(tint.opacity(0.28)))
                let dot = Path(ellipseIn: CGRect(x: lastPoint.x - 3, y: lastPoint.y - 3, width: 6, height: 6))
                context.fill(dot, with: .color(onDark ? .white : tint))
            }
            if samples.isEmpty {
                Text("正在采集信号样本…")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle((onDark ? Color.white : Color.secondary).opacity(onDark ? 0.45 : 0.8))
            }
        }
    }
}

/// Animated radar sweep used while scanning and as a decorative brand element on dark hero cards.
struct RadarSweepView: View {
    var tint: Color = Theme.accentBright
    var showsNodes: Bool = true
    var opacity: Double = 1
    var period: Double = 3.2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 * 0.88
                guard radius > 8 else { return }
                context.opacity = opacity

                // Static rings and cross hairs.
                for (index, fraction) in [0.34, 0.62, 0.9].enumerated() {
                    let r = radius * fraction
                    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity([0.16, 0.10, 0.07][index])), lineWidth: 1.2)
                }
                var cross = Path()
                cross.move(to: CGPoint(x: center.x - radius, y: center.y))
                cross.addLine(to: CGPoint(x: center.x + radius, y: center.y))
                cross.move(to: CGPoint(x: center.x, y: center.y - radius))
                cross.addLine(to: CGPoint(x: center.x, y: center.y + radius))
                context.stroke(cross, with: .color(.white.opacity(0.07)), lineWidth: 1)

                // Sweep wedge.
                let sweep = (time.truncatingRemainder(dividingBy: period) / period) * .pi * 2
                let sweepWidth: Double = 0.95
                let segments = 26
                for i in 0..<segments {
                    let t0 = Double(i) / Double(segments)
                    let t1 = Double(i + 1) / Double(segments)
                    let a0 = sweep - sweepWidth * (1 - t0)
                    let a1 = sweep - sweepWidth * (1 - t1)
                    var wedge = Path()
                    wedge.move(to: center)
                    wedge.addArc(center: center, radius: radius * 0.9, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                    wedge.closeSubpath()
                    context.fill(wedge, with: .color(tint.opacity(0.02 + 0.26 * pow(t0, 2.4))))
                }
                var edge = Path()
                edge.move(to: center)
                edge.addLine(to: CGPoint(x: center.x + cos(sweep) * radius * 0.9, y: center.y + sin(sweep) * radius * 0.9))
                context.stroke(edge, with: .color(tint.opacity(0.55)), lineWidth: 1.6)

                if showsNodes {
                    let nodes: [(angle: Double, fraction: Double, size: CGFloat, glow: Bool)] = [
                        (0.62, 0.54, 4.0, true), (1.35, 0.82, 3.0, false), (2.25, 0.44, 3.6, false),
                        (2.95, 0.86, 4.4, true), (3.75, 0.66, 3.0, false), (4.72, 0.80, 3.4, false),
                        (5.45, 0.50, 2.8, false)
                    ]
                    for (index, node) in nodes.enumerated() {
                        let x = center.x + cos(node.angle) * radius * node.fraction
                        let y = center.y + sin(node.angle) * radius * node.fraction
                        let pulse = 0.65 + 0.35 * sin(time * 2.1 + Double(index) * 1.37)
                        if node.glow {
                            let halo = radius * 0.075 * (0.8 + 0.3 * pulse)
                            context.fill(Path(ellipseIn: CGRect(x: x - halo, y: y - halo, width: halo * 2, height: halo * 2)), with: .color(tint.opacity(0.14 * pulse)))
                        }
                        context.fill(Path(ellipseIn: CGRect(x: x - node.size, y: y - node.size, width: node.size * 2, height: node.size * 2)), with: .color(node.glow ? .white.opacity(0.95) : tint.opacity(0.55 + 0.35 * pulse)))
                    }
                }

                // Center beacon.
                let pulse = 0.5 + 0.5 * sin(time * 2.6)
                let ringRadius = radius * (0.10 + 0.05 * pulse)
                context.stroke(Path(ellipseIn: CGRect(x: center.x - ringRadius, y: center.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2)), with: .color(tint.opacity(0.35 + 0.25 * pulse)), lineWidth: 1.4)
                context.fill(Path(ellipseIn: CGRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7)), with: .color(.white))
            }
        }
    }
}

/// Compact animated equalizer used as a "live" indicator in headers and cards.
struct LiveWaveIndicator: View {
    var tint: Color = Theme.accent
    @State private var animating = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 18.0)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2.2) {
                ForEach(0..<4, id: \.self) { index in
                    let phase = time * 5.2 + Double(index) * 1.15
                    let height = animating ? 4 + 8 * abs(sin(phase)) : 5
                    Capsule().fill(tint).frame(width: 2.6, height: height)
                }
            }
            .frame(width: 18, height: 14)
        }
        .onAppear { animating = true }
    }
}
