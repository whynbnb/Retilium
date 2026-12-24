import AppKit

/// Draws the menu bar title as fixed-size images so the status item width never jumps as
/// throughput values change. Pure drawing code, unit-testable without a live status item.
@MainActor
enum MenuBarLabelRenderer {
    /// Below this rate a direction counts as idle for the icon-only color signal.
    static let activityThreshold: Double = 1024

    private static let units = ["KB/s", "MB/s", "GB/s"]
    private static let mask = NSColor.black

    // MARK: Fonts & spacing

    private static let compactArrowFont = NSFont.systemFont(ofSize: 11, weight: .bold)
    private static let compactNumberFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
    private static let compactUnitFont = NSFont.systemFont(ofSize: 10.5, weight: .medium)
    private static let compactCanvasHeight: CGFloat = 18
    private static let compactArrowGap: CGFloat = 3
    private static let compactNumberUnitGap: CGFloat = 2
    private static let compactGroupGap: CGFloat = 11

    private static let stackedArrowFont = NSFont.systemFont(ofSize: 8.5, weight: .bold)
    private static let stackedNumberFont = NSFont.monospacedSystemFont(ofSize: 9, weight: .semibold)
    private static let stackedUnitFont = NSFont.systemFont(ofSize: 8.5, weight: .medium)
    private static let stackedArrowGap: CGFloat = 3
    private static let stackedNumberUnitGap: CGFloat = 2

    private static let iconArrowFont = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    private static let iconGap: CGFloat = 2
    private static let iconHeight: CGFloat = 18

    // Colors are mid-tone so they stay legible on both light and dark menu bars.
    private static let downColor = NSColor(srgbRed: 0.10, green: 0.78, blue: 0.68, alpha: 1)
    private static let upColor = NSColor(srgbRed: 0.30, green: 0.58, blue: 0.98, alpha: 1)
    private static let inactiveIconColor = NSColor(srgbRed: 0.56, green: 0.57, blue: 0.60, alpha: 1)

    // MARK: Cached metrics (computed once from font advances)

    private static let compactArrowWidth = ceil(maxWidth(["↓", "↑"], font: compactArrowFont))
    private static let compactNumberWidth = ceil(maxWidth(["8888"], font: compactNumberFont))
    private static let compactUnitWidth = ceil(maxWidth(units, font: compactUnitFont))
    private static let compactSegmentWidth = compactArrowWidth + compactArrowGap + compactNumberWidth + compactNumberUnitGap + compactUnitWidth
    private static let compactWidth = compactSegmentWidth * 2 + compactGroupGap

    private static let stackedArrowWidth = ceil(maxWidth(["↓", "↑"], font: stackedArrowFont))
    private static let stackedNumberWidth = ceil(maxWidth(["8888"], font: stackedNumberFont))
    private static let stackedUnitWidth = ceil(maxWidth(units, font: stackedUnitFont))
    private static let stackedRowHeight = ceil(max(
        lineHeight(stackedArrowFont),
        lineHeight(stackedNumberFont),
        lineHeight(stackedUnitFont)
    ))
    private static let stackedWidth = stackedArrowWidth + stackedArrowGap + stackedNumberWidth + stackedNumberUnitGap + stackedUnitWidth

    private static let iconArrowWidth = ceil(maxWidth(["↓", "↑"], font: iconArrowFont))
    private static let iconWidth = iconArrowWidth * 2 + iconGap

    // MARK: Public API

    static var compactSize: CGSize { CGSize(width: compactWidth, height: compactCanvasHeight) }
    static var stackedSize: CGSize { CGSize(width: stackedWidth, height: stackedRowHeight * 2) }
    static var iconSize: CGSize { CGSize(width: iconWidth, height: iconHeight) }

    /// True when a direction carries meaningful traffic and should light up in icon-only mode.
    static func isActive(_ bytesPerSecond: Double) -> Bool {
        bytesPerSecond.isFinite && bytesPerSecond >= activityThreshold
    }

    /// Formats a rate for the fixed-width menu bar columns. Values are always at least four
    /// characters wide ("0.00 KB/s", "43.9 KB/s", "128 MB/s") so the gap after the arrow barely
    /// changes and the status item width stays constant.
    static func rateComponents(_ bytesPerSecond: Double) -> (value: String, unit: String) {
        let bytes = max(0, bytesPerSecond.isFinite ? bytesPerSecond : 0)
        var scaled = bytes / 1024
        var unitIndex = 0
        while scaled >= 1024, unitIndex < units.count - 1 {
            scaled /= 1024
            unitIndex += 1
        }
        let value: String
        if scaled < 10 {
            value = String(format: "%.2f", scaled)
        } else if scaled < 100 {
            value = String(format: "%.1f", scaled)
        } else {
            value = String(format: "%.0f", scaled)
        }
        return (value, units[unitIndex])
    }

    /// Icon-only images switch from a template glyph to colored arrows when traffic is active.
    static func usesColor(download: Double, upload: Double, style: MenuBarStyle) -> Bool {
        style == .iconOnly && (isActive(download) || isActive(upload))
    }

    /// Key for the small rendered-image cache. Compact/stacked only depend on the formatted
    /// strings, while icon-only only depends on which arrows are active, so idle sampling and
    /// repeated view updates reuse the same image instead of allocating a new one every second.
    private struct CacheKey: Hashable {
        let style: String
        let downValue: String
        let downUnit: String
        let upValue: String
        let upUnit: String
        let downActive: Bool
        let upActive: Bool
    }

    private static var cache: [CacheKey: NSImage] = [:]
    private static var cacheOrder: [CacheKey] = []
    private static let cacheLimit = 8

    static func image(download: Double, upload: Double, style: MenuBarStyle) -> NSImage {
        let key: CacheKey
        switch style {
        case .compact, .stacked:
            let down = rateComponents(download)
            let up = rateComponents(upload)
            key = CacheKey(
                style: style.rawValue,
                downValue: down.value, downUnit: down.unit,
                upValue: up.value, upUnit: up.unit,
                downActive: false, upActive: false
            )
        case .iconOnly:
            key = CacheKey(
                style: style.rawValue,
                downValue: "", downUnit: "", upValue: "", upUnit: "",
                downActive: isActive(download), upActive: isActive(upload)
            )
        }
        if let cached = cache[key] { return cached }

        let created: NSImage
        switch style {
        case .compact:
            created = compactImage(download: download, upload: upload)
        case .stacked:
            created = stackedImage(download: download, upload: upload)
        case .iconOnly:
            created = iconImage(download: download, upload: upload)
        }
        cache[key] = created
        cacheOrder.append(key)
        if cacheOrder.count > cacheLimit {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
        return created
    }

    // MARK: Compact: "↓ 43.9 KB/s  ↑ 12.8 MB/s"

    private static func compactImage(download: Double, upload: Double) -> NSImage {
        let down = rateComponents(download)
        let up = rateComponents(upload)
        let secondX = compactSegmentWidth + compactGroupGap
        return templateImage(size: compactSize) {
            drawRow(
                arrow: "↓", value: down.value, unit: down.unit,
                arrowFont: compactArrowFont, numberFont: compactNumberFont, unitFont: compactUnitFont,
                arrowWidth: compactArrowWidth, numberWidth: compactNumberWidth, unitWidth: compactUnitWidth,
                arrowGap: compactArrowGap, numberUnitGap: compactNumberUnitGap,
                originX: 0, cellY: 0, cellHeight: compactCanvasHeight,
                color: mask, arrowColor: mask
            )
            drawRow(
                arrow: "↑", value: up.value, unit: up.unit,
                arrowFont: compactArrowFont, numberFont: compactNumberFont, unitFont: compactUnitFont,
                arrowWidth: compactArrowWidth, numberWidth: compactNumberWidth, unitWidth: compactUnitWidth,
                arrowGap: compactArrowGap, numberUnitGap: compactNumberUnitGap,
                originX: secondX, cellY: 0, cellHeight: compactCanvasHeight,
                color: mask, arrowColor: mask
            )
        }
    }

    // MARK: Stacked: download on top, upload below

    private static func stackedImage(download: Double, upload: Double) -> NSImage {
        let down = rateComponents(download)
        let up = rateComponents(upload)
        return templateImage(size: stackedSize) {
            drawRow(
                arrow: "↓", value: down.value, unit: down.unit,
                arrowFont: stackedArrowFont, numberFont: stackedNumberFont, unitFont: stackedUnitFont,
                arrowWidth: stackedArrowWidth, numberWidth: stackedNumberWidth, unitWidth: stackedUnitWidth,
                arrowGap: stackedArrowGap, numberUnitGap: stackedNumberUnitGap,
                originX: 0, cellY: 0, cellHeight: stackedRowHeight,
                color: mask, arrowColor: mask
            )
            drawRow(
                arrow: "↑", value: up.value, unit: up.unit,
                arrowFont: stackedArrowFont, numberFont: stackedNumberFont, unitFont: stackedUnitFont,
                arrowWidth: stackedArrowWidth, numberWidth: stackedNumberWidth, unitWidth: stackedUnitWidth,
                arrowGap: stackedArrowGap, numberUnitGap: stackedNumberUnitGap,
                originX: 0, cellY: stackedRowHeight, cellHeight: stackedRowHeight,
                color: mask, arrowColor: mask
            )
        }
    }

    // MARK: Icon only: arrows colored by traffic direction

    private static func iconImage(download: Double, upload: Double) -> NSImage {
        let downActive = isActive(download)
        let upActive = isActive(upload)
        let size = iconSize

        if !downActive && !upActive {
            return templateImage(size: size) {
                drawIconArrow("↓", color: mask, index: 0, size: size)
                drawIconArrow("↑", color: mask, index: 1, size: size)
            }
        }

        let image = NSImage(size: size, flipped: true) { _ in
            drawIconArrow("↓", color: downActive ? downColor : inactiveIconColor, index: 0, size: size)
            drawIconArrow("↑", color: upActive ? upColor : inactiveIconColor, index: 1, size: size)
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func drawIconArrow(_ glyph: String, color: NSColor, index: Int, size: CGSize) {
        let x = CGFloat(index) * (iconArrowWidth + iconGap)
        drawText(glyph, font: iconArrowFont, color: color, x: x, width: iconArrowWidth,
                 alignment: .center, cellY: 0, cellHeight: size.height)
    }

    // MARK: Drawing helpers

    private static func templateImage(size: CGSize, draw: @escaping () -> Void) -> NSImage {
        let image = NSImage(size: size, flipped: true) { _ in
            draw()
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawRow(
        arrow: String,
        value: String,
        unit: String,
        arrowFont: NSFont,
        numberFont: NSFont,
        unitFont: NSFont,
        arrowWidth: CGFloat,
        numberWidth: CGFloat,
        unitWidth: CGFloat,
        arrowGap: CGFloat,
        numberUnitGap: CGFloat,
        originX: CGFloat,
        cellY: CGFloat,
        cellHeight: CGFloat,
        color: NSColor,
        arrowColor: NSColor
    ) {
        var x = originX
        drawText(arrow, font: arrowFont, color: arrowColor, x: x, width: arrowWidth,
                 alignment: .center, cellY: cellY, cellHeight: cellHeight)
        x += arrowWidth + arrowGap
        drawText(value, font: numberFont, color: color, x: x, width: numberWidth,
                 alignment: .right, cellY: cellY, cellHeight: cellHeight)
        x += numberWidth + numberUnitGap
        drawText(unit, font: unitFont, color: color, x: x, width: unitWidth,
                 alignment: .left, cellY: cellY, cellHeight: cellHeight)
    }

    private static func drawText(
        _ text: String,
        font: NSFont,
        color: NSColor,
        x: CGFloat,
        width: CGFloat,
        alignment: NSTextAlignment,
        cellY: CGFloat,
        cellHeight: CGFloat
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byClipping
        let attributed = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ])
        let height = lineHeight(font)
        let y = cellY + ((cellHeight - height) / 2).rounded(.down)
        attributed.draw(in: CGRect(x: x, y: y, width: width, height: height))
    }

    private static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }

    private static func maxWidth(_ strings: [String], font: NSFont) -> CGFloat {
        strings.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
    }
}
