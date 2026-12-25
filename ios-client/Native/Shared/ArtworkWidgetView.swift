#if os(iOS)
import CalendarCore
import CoreText
import ImageIO
import SwiftUI
import UIKit
import WidgetKit

@MainActor
enum WidgetArtworkImages {
    private static let cache: NSCache<NSString, UIImage> = {
        let result = NSCache<NSString, UIImage>()
        result.totalCostLimit = 4 * 1024 * 1024
        result.countLimit = 2
        return result
    }()
    private static var dimensionCache: [String: CGSize] = [:]

    static func pixelSize(of page: ArtworkPage) -> CGSize {
        if let cached = dimensionCache[page.filename] { return cached }
        guard let url = DailyArtworkCatalog.directory?.appendingPathComponent(page.filename),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0 else {
            return CGSize(width: 1024, height: 1536)
        }
        let orientation = (properties[kCGImagePropertyOrientation] as? UInt32) ?? 1
        let swapped = orientation >= 5 && orientation <= 8
        let result = swapped ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        dimensionCache[page.filename] = result
        return result
    }

    static func image(_ page: ArtworkPage, maxPixels: Int) -> UIImage? {
        let key = "\(page.id)-\(maxPixels)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let url = DailyArtworkCatalog.directory?.appendingPathComponent(page.filename),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels
              ] as CFDictionary) else { return nil }
        let image = UIImage(cgImage: decoded)
        cache.setObject(image, forKey: key, cost: decoded.bytesPerRow * decoded.height)
        return image
    }

    /// Pre-crops and downsamples the artwork to the widget's exact visible bounds (@2x)
    /// so WidgetKit never rejects an oversized backing image or hits its 30 MB Jetsam limit during resizes.
    static func croppedImage(page: ArtworkPage, size: CGSize, crop: WidgetArtworkCrop,
                             fittingIllustration: Bool) -> UIImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let renderScale: CGFloat = 2
        let targetWidth = max(1, Int((size.width * renderScale).rounded()))
        let targetHeight = max(1, Int((size.height * renderScale).rounded()))
        let key = "\(page.id)-crop-\(targetWidth)x\(targetHeight)-\(fittingIllustration ? 1 : 0)" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let neededMaxPixels = min(1024, max(360, Int(ceil(max(crop.width, crop.height) * renderScale))))
        guard let url = DailyArtworkCatalog.directory?.appendingPathComponent(page.filename),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: neededMaxPixels
              ] as CFDictionary) else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let canvasSize = CGSize(width: targetWidth, height: targetHeight)
        let rendered = UIGraphicsImageRenderer(size: canvasSize, format: format).image { _ in
            let drawRect = CGRect(
                x: -crop.left * crop.width * renderScale,
                y: -crop.top * crop.height * renderScale,
                width: crop.width * renderScale,
                height: crop.height * renderScale
            )
            UIImage(cgImage: decoded).draw(in: drawRect)
        }
        cache.setObject(rendered, forKey: key, cost: targetWidth * targetHeight * 4)
        return rendered
    }
}

struct WidgetArtworkCrop {
    let width: CGFloat
    let height: CGFloat
    let left: CGFloat
    let top: CGFloat
    let sourceRect: CGRect

    init(page: ArtworkPage, size: CGSize, imageSize: CGSize, fittingIllustration: Bool = false) {
        if fittingIllustration {
            var subject = page.illustrationRegion.map {
                CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height)
            } ?? CGRect(x: 0, y: 0, width: 1, height: 1)
            let faces = page.widgetComposition?.protectedRegions ?? []
            for face in faces {
                subject = subject.union(CGRect(x: face.x, y: face.y, width: face.width, height: face.height))
            }
            subject = subject.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            var scale = size.width * (2.0 / 3.0) / max(1, imageSize.width * subject.width)
            let faceBounds = faces.reduce(CGRect.null) { result, face in
                result.union(CGRect(x: face.x, y: face.y, width: face.width, height: face.height))
            }.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            if !faceBounds.isNull {
                // Exceptionally tall face groups take priority over filling the whole artwork region.
                scale = min(scale, size.height / max(1, imageSize.height * faceBounds.height))
            }
            width = imageSize.width * scale
            height = imageSize.height * scale
            left = subject.maxX - size.width / width
            let visibleHeight = size.height / height
            var sourceTop = max(0, min(1 - visibleHeight, subject.minY))
            if !faceBounds.isNull {
                let lower = max(0, faceBounds.maxY - visibleHeight)
                let upper = min(max(0, 1 - visibleHeight), faceBounds.minY)
                sourceTop = min(max(sourceTop, lower), upper)
            }
            top = sourceTop
            sourceRect = CGRect(x: left, y: top, width: size.width / width, height: size.height / height)
            return
        }
        let scale = max(size.width / imageSize.width, size.height / imageSize.height)
        width = imageSize.width * scale
        height = imageSize.height * scale
        let visibleWidth = size.width / width
        let visibleHeight = size.height / height
        let region = page.illustrationRegion
            ?? ArtworkIllustrationRegion(x: 0, y: 0, width: 1, height: 1)
        left = min(max(0, region.x + (region.width - visibleWidth) / 2), 1 - visibleWidth)
        let excessHeight = region.height - visibleHeight
        let subjectOffset = excessHeight > 0 ? min(0.04, excessHeight * 0.20) : excessHeight
        top = min(max(0, region.y + subjectOffset), 1 - visibleHeight)
        sourceRect = CGRect(x: left, y: top, width: visibleWidth, height: visibleHeight)
    }

    func project(_ region: ArtworkIllustrationRegion, into size: CGSize) -> CGRect {
        CGRect(x: (region.x - sourceRect.minX) / sourceRect.width * size.width,
               y: (region.y - sourceRect.minY) / sourceRect.height * size.height,
               width: region.width / sourceRect.width * size.width,
               height: region.height / sourceRect.height * size.height)
    }
}

private struct WidgetArtworkBackground: View {
    let page: ArtworkPage
    let size: CGSize
    let crop: WidgetArtworkCrop
    var fittingIllustration = false

    var body: some View {
        if let image = WidgetArtworkImages.croppedImage(page: page, size: size, crop: crop,
                                                        fittingIllustration: fittingIllustration),
           size.width > 0, size.height > 0 {
            let content = Image(uiImage: image)
                .resizable()
                .frame(width: size.width, height: size.height)
                .accessibilityHidden(true)
            if fittingIllustration {
                content.mask {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: size.width / 3)
                        LinearGradient(stops: [.init(color: .clear, location: 0),
                                               .init(color: .black, location: 0.06),
                                               .init(color: .black, location: 1)],
                                       startPoint: .leading, endPoint: .trailing)
                    }
                }
                .clipped()
            } else {
                content.clipped()
            }
        }
    }
}

private struct WidgetQuietnessGrid {
    let columns = 24
    let rows: Int
    let size: CGSize
    let sums: [CGFloat]
    let protectedRects: [CGRect]

    init(composition: ArtworkWidgetComposition?, region: ArtworkIllustrationRegion?,
         crop: WidgetArtworkCrop, size: CGSize, artworkLeading: CGFloat = 0) {
        self.size = size
        rows = max(12, min(48, Int((24 * size.height / size.width).rounded())))
        var sums = Array(repeating: CGFloat.zero, count: 25 * (rows + 1))
        for y in 0..<rows {
            for x in 0..<24 {
                let sx = crop.sourceRect.minX + (CGFloat(x) + 0.5) / 24 * crop.sourceRect.width
                let sy = crop.sourceRect.minY + (CGFloat(y) + 0.5) / CGFloat(rows) * crop.sourceRect.height
                let weight: CGFloat
                if (CGFloat(x) + 0.5) / 24 * size.width < artworkLeading
                    || sx < 0 || sx > 1 || sy < 0 || sy > 1 {
                    weight = 0
                } else if let composition {
                    let ix = min(composition.columns - 1, max(0, Int(sx * CGFloat(composition.columns))))
                    let iy = min(composition.rows - 1, max(0, Int(sy * CGFloat(composition.rows))))
                    weight = CGFloat(composition.weights[iy * composition.columns + ix]) / 255
                } else if let region {
                    weight = CGRect(x: region.x, y: region.y, width: region.width, height: region.height)
                        .contains(CGPoint(x: sx, y: sy)) ? 0.65 : 0.02
                } else { weight = 0.1 }
                let index = (y + 1) * 25 + x + 1
                sums[index] = weight + sums[index - 1] + sums[index - 25] - sums[index - 26]
            }
        }
        self.sums = sums
        protectedRects = (composition?.protectedRegions ?? []).map { crop.project($0, into: size) }
            .filter { $0.intersects(CGRect(origin: .zero, size: size)) }
    }

    func ink(in rect: CGRect) -> CGFloat {
        let x0 = max(0, min(columns - 1, Int(floor(rect.minX / size.width * CGFloat(columns)))))
        let y0 = max(0, min(rows - 1, Int(floor(rect.minY / size.height * CGFloat(rows)))))
        let x1 = max(x0 + 1, min(columns, Int(ceil(rect.maxX / size.width * CGFloat(columns)))))
        let y1 = max(y0 + 1, min(rows, Int(ceil(rect.maxY / size.height * CGFloat(rows)))))
        let total = sums[y1 * 25 + x1] - sums[y0 * 25 + x1] - sums[y1 * 25 + x0] + sums[y0 * 25 + x0]
        return max(0, total / CGFloat((x1 - x0) * (y1 - y0)))
    }

    func faceOverlap(in rect: CGRect) -> CGFloat {
        protectedRects.reduce(CGFloat.zero) { result, face in
            let overlap = face.insetBy(dx: -2, dy: -2).intersection(rect)
            guard !overlap.isNull else { return result }
            return result + overlap.width * overlap.height / max(1, face.width * face.height)
        }
    }
}

private struct WidgetQuoteCandidate {
    let width: CGFloat
    let fontSize: CGFloat
    var truncates = false
}

#if DEBUG
enum WidgetQuoteLayoutDiagnostics {
    private final class Storage: @unchecked Sendable {
        let lock = NSLock()
        var value: (fontSize: CGFloat, truncates: Bool)?
    }
    private static let storage = Storage()
    static var last: (fontSize: CGFloat, truncates: Bool)? {
        get { storage.lock.withLock { storage.value } }
        set { storage.lock.withLock { storage.value = newValue } }
    }
}

#endif

private struct ResolvedWidgetQuote {
    let rect: CGRect
    let fontSize: CGFloat
    let lines: [String]
    let truncates: Bool
}

@MainActor
private enum WidgetQuoteSolver {
    static func resolve(
        quote: String,
        locale: Locale,
        size: CGSize,
        crop: WidgetArtworkCrop,
        composition: ArtworkWidgetComposition?,
        region: ArtworkIllustrationRegion?,
        inset: CGFloat,
        leadingInset: CGFloat,
        bottomInset: CGFloat,
        gap: CGFloat,
        medium: Bool,
        small: Bool,
        hasHeader: Bool,
        headerSize: CGSize,
        artworkLeading: CGFloat,
        candidates: [WidgetQuoteCandidate]
    ) -> ResolvedWidgetQuote? {
        guard !candidates.isEmpty else { return nil }
        let width = max(1, size.width - leadingInset - inset)
        let top = inset + (hasHeader ? headerSize.height + gap : 0)
        let free = CGRect(x: leadingInset, y: top, width: width,
                          height: max(1, size.height - bottomInset - top))
        let grid = WidgetQuietnessGrid(composition: composition, region: region, crop: crop,
                                       size: size, artworkLeading: artworkLeading)
        var areas = [free]
        let sideX = leadingInset + headerSize.width + (medium ? 12 : gap)
        if hasHeader, size.width - inset - sideX >= 88 {
            areas.append(CGRect(x: sideX, y: inset, width: size.width - inset - sideX,
                                height: max(1, size.height - inset - bottomInset)))
        }

        let chinese = locale.calendarIsChinese
        var measured: [(height: CGFloat, lines: [String])] = []
        measured.reserveCapacity(candidates.count)
        for candidate in candidates {
            if candidate.truncates {
                measured.append((free.height, []))
            } else {
                let layout = measureQuote(quote, chinese: chinese, fontSize: candidate.fontSize,
                                          width: candidate.width, medium: medium, small: small)
                measured.append(layout)
            }
        }

        let fitting = candidates.indices.filter { index in
            areas.contains { candidates[index].width <= $0.width + 0.5 && measured[index].height <= $0.height }
        }
        let complete = fitting.filter { !candidates[$0].truncates }
        let largestFittingFont = fitting.map { candidates[$0].fontSize }.max() ?? 1
        let allowed = Set(medium
            ? complete.filter { candidates[$0].fontSize >= min(13, largestFittingFont) }
            : (complete.isEmpty ? fitting : complete))

        var bestScore = CGFloat.infinity
        var chosenRect = free
        var chosenIndex = 0
        for area in areas {
            for (index, candidate) in candidates.enumerated() {
                let textHeight = measured[index].height
                guard allowed.contains(index), candidate.width <= area.width + 0.5,
                      textHeight <= area.height else { continue }
                let xRange = max(0, area.width - candidate.width)
                let yRange = max(0, area.height - textHeight)
                for column in 0...(xRange > 1 ? 4 : 0) {
                    for row in 0...(yRange > 1 ? 12 : 0) {
                        let rect = CGRect(x: area.minX + xRange * CGFloat(column) / 4,
                                          y: area.minY + yRange * CGFloat(row) / 12,
                                          width: candidate.width, height: textHeight)
                        let surrounding = rect.insetBy(dx: -3, dy: -3).intersection(area)
                        let overlap = grid.faceOverlap(in: rect)
                        let facePenalty: CGFloat = overlap > 0 ? 1000 + overlap * 100 : 0
                        let unusedWidthPenalty = medium ? xRange / width : 0
                        let score = grid.ink(in: surrounding) * 3 + facePenalty + unusedWidthPenalty
                            + (1 - candidate.fontSize / largestFittingFont) * (medium ? 3 : 0.9)
                            + abs(rect.midY - area.midY) / max(1, area.height) * 0.025
                            + CGFloat(column) * 0.002
                        if score < bestScore {
                            bestScore = score
                            chosenRect = rect
                            chosenIndex = index
                        }
                    }
                }
            }
        }

        let selected = candidates[chosenIndex]
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--widget-quiet-layout-qa") {
            WidgetQuoteLayoutDiagnostics.last = (selected.fontSize, selected.truncates)
        }
        #endif
        return ResolvedWidgetQuote(
            rect: chosenRect,
            fontSize: selected.fontSize,
            lines: measured[chosenIndex].lines,
            truncates: selected.truncates
        )
    }

    static func measureHeader(
        showsDate: Bool,
        dayText: String,
        daySize: CGFloat,
        monthText: String,
        metadataSize: CGFloat,
        lunarText: String?,
        lunarSize: CGFloat,
        spacing: CGFloat,
        minimumHeaderWidth: CGFloat,
        maxWidth: CGFloat
    ) -> CGSize {
        var width: CGFloat = 0
        var height: CGFloat = 0
        var itemCount = 0
        if showsDate {
            let dayFont = CalendarTypography.uiFont(.date, size: daySize)
            let dayWidth = ceil((dayText as NSString).size(withAttributes: [.font: dayFont]).width)
            let monthFont = CalendarTypography.uiFont(.chineseTitle, size: metadataSize)
            let monthWidth = ceil((monthText as NSString).size(withAttributes: [.font: monthFont]).width)
            let monthHeight = ceil(monthFont.lineHeight)
            width = max(width, dayWidth, monthWidth)
            height += daySize * 0.82 + spacing + monthHeight
            itemCount += 2
        }
        if let lunarText {
            let lunarFont = CalendarTypography.uiFont(.chineseBody, size: lunarSize)
            let lunarSizeBox = (lunarText as NSString).size(withAttributes: [.font: lunarFont])
            width = max(width, ceil(lunarSizeBox.width))
            height += (itemCount > 0 ? spacing : 0) + ceil(lunarSizeBox.height)
        }
        return CGSize(width: min(maxWidth, max(minimumHeaderWidth, width)), height: height)
    }

    private static func measureQuote(
        _ quote: String,
        chinese: Bool,
        fontSize: CGFloat,
        width: CGFloat,
        medium: Bool,
        small: Bool
    ) -> (height: CGFloat, lines: [String]) {
        let font = CalendarTypography.uiFont(chinese ? .chineseQuote : .englishQuote, size: fontSize)
        if medium {
            let text = NSAttributedString(string: quote, attributes: [.font: font])
            let typesetter = CTTypesetterCreateWithAttributedString(text)
            var lines: [String] = []
            var start = 0
            let breakWidth = max(1, Double(width - fontSize * (chinese ? 0.6 : 1)))
            while start < text.length {
                let count = CTTypesetterSuggestLineBreak(typesetter, start, breakWidth)
                let range = count > 0 ? NSRange(location: start, length: count)
                    : (quote as NSString).rangeOfComposedCharacterSequence(at: start)
                lines.append((quote as NSString).substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines))
                start = NSMaxRange(range)
            }
            let compact = fontSize < 13
            let lineHeight = compact ? fontSize * 1.15 : ceil(font.lineHeight)
            return (CGFloat(max(1, lines.count)) * lineHeight, lines)
        }
        let bounds = (quote as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        )
        let height = small ? ceil(bounds.height * 1.04) : ceil(bounds.height + 2)
        return (height, [])
    }
}

func widgetArtworkColor(_ hex: String) -> Color {
    let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
    return Color(red: Double((value >> 16) & 255) / 255,
                 green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
}

struct ArtworkWidgetView: View {
    @Environment(\.locale) private var locale
    private static let wideQuoteFraction: CGFloat = 2.0 / 3.0
    private static let mediumReferenceDayScale: CGFloat = 0.52
    private static let lightQuoteHalo = widgetArtworkColor("#FFF4DC")
    private static let darkQuoteHalo = widgetArtworkColor("#26150F")

    let page: ArtworkPage
    let quote: String?
    let date: CalendarDate
    let family: WidgetFamily
    var display = DesktopWidgetDisplayPreferences()

    var paper: Color { widgetArtworkColor(page.paperColor) }
    private var accent: Color { widgetArtworkColor(page.dateColor) }
    private var lunarDate: String? {
        guard locale.calendarIsChinese && display.showsLunarDate else { return nil }
        return WidgetArtworkDate.lunar(date).map { locale.calendarChinese($0) }
    }
    private var small: Bool { family == .systemSmall }
    private var medium: Bool { family == .systemMedium }
    // Use the target family, including when its iPad layout is previewed on iPhone.
    private var iPadWide: Bool { family == .systemExtraLarge }
    private var hasForegroundText: Bool { display.showsDate || lunarDate != nil || visibleQuote != nil }
    private var fitsHorizontalArtwork: Bool { (medium || iPadWide) && hasForegroundText }
    private var dateSizeIncrease: CGFloat { iPadWide ? 2 : 0 }
    private var metadataSizeIncrease: CGFloat { iPadWide ? 3 : 0 }
    private var quoteSizeIncrease: CGFloat { iPadWide ? 9 : 0 }
    private var leadingInsetIncrease: CGFloat { iPadWide ? 12 : 0 }

    var body: some View {
        GeometryReader { geometry in
            let imageSize = WidgetArtworkImages.pixelSize(of: page)
            let crop = WidgetArtworkCrop(page: page, size: geometry.size, imageSize: imageSize,
                                         fittingIllustration: fitsHorizontalArtwork)
            ZStack(alignment: .topLeading) {
                WidgetArtworkBackground(page: page, size: geometry.size, crop: crop,
                                        fittingIllustration: fitsHorizontalArtwork)
                foreground(size: geometry.size, crop: crop)
            }
        }
        .background(paper)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var keepsPortraitLayout: Bool {
        if #available(iOS 27.0, *) { return family == .systemExtraLargePortrait }
        return false
    }

    @ViewBuilder
    private func foreground(size: CGSize, crop: WidgetArtworkCrop) -> some View {
        if keepsPortraitLayout {
            topAlignedForeground(size: size)
        } else {
            adaptiveForeground(size: size, crop: crop)
        }
    }

    private func adaptiveForeground(size: CGSize, crop: WidgetArtworkCrop) -> some View {
        let inset: CGFloat = small ? min(10, size.width * 0.06) : (medium ? 12 : 16)
        let leadingInset = inset + leadingInsetIncrease
        let availableWidth = max(1, size.width - leadingInset - inset)
        let widthFractions: [CGFloat] = medium ? [1, 0.72, 0.64, 0.56, 0.48, 0.36]
            : iPadWide ? [1, 0.8, 0.64, 0.48, 0.36, 0.28]
            : (family == .systemLarge && size.width >= 330 ? [0.8, 0.7, 0.6] : [1, 0.8, 0.64, 0.48, 0.36])
        let quoteWidths: [CGFloat] = visibleQuote == nil ? []
            : widthFractions
                .map { medium ? floor(availableWidth * $0) : availableWidth * $0 }.filter { $0 >= 88 || $0 == availableWidth }
        let mediumDaySize = min(63, size.height * 0.37)
        let daySize = small ? mediumDaySize * Self.mediumReferenceDayScale
            : (medium ? mediumDaySize : min(96, size.height * 0.25)) + dateSizeIncrease
        let quoteSize: CGFloat = iPadWide ? 42 : (small ? 13 : (medium ? 20 : 21))
        let minimumQuoteSize: CGFloat = iPadWide ? 36 : (small ? 11 : (medium ? 13 : 16))
        var candidates = quoteWidths.flatMap { width in
            stride(from: Int(quoteSize), through: Int(minimumQuoteSize), by: -1).map {
                WidgetQuoteCandidate(width: width, fontSize: CGFloat($0))
            }
        }
        if medium {
            for width in quoteWidths.prefix(4) {
                for pointSize in stride(from: 12, through: 8, by: -1) {
                    candidates.append(WidgetQuoteCandidate(width: width, fontSize: CGFloat(pointSize)))
                }
            }
        } else if visibleQuote != nil {
            candidates.append(WidgetQuoteCandidate(width: availableWidth, fontSize: minimumQuoteSize, truncates: true))
        }
        let bottomInset: CGFloat = medium ? 18 : inset
        let metadataSize = (small || medium ? 12 : 18) + metadataSizeIncrease
        let lunarSize = (small || medium ? 9 : 13) + metadataSizeIncrease
        let headerSpacing: CGFloat = small || medium ? 3 : 6
        let hasHeader = display.showsDate || lunarDate != nil
        let minimumHeaderWidth: CGFloat = display.showsDate && !medium ? metadataSize * 9 : 0
        let monthText = locale.calendarIsChinese
            ? "\(date.month)月 · \(weekday)"
            : date.displayDate(locale: locale, template: "MMMEEE")
        let headerSize = hasHeader
            ? WidgetQuoteSolver.measureHeader(
                showsDate: display.showsDate,
                dayText: String(date.day),
                daySize: daySize,
                monthText: monthText,
                metadataSize: metadataSize,
                lunarText: lunarDate,
                lunarSize: lunarSize,
                spacing: headerSpacing,
                minimumHeaderWidth: minimumHeaderWidth,
                maxWidth: availableWidth
            )
            : .zero
        let resolvedQuote = visibleQuote.flatMap { quoteText in
            WidgetQuoteSolver.resolve(
                quote: quoteText,
                locale: locale,
                size: size,
                crop: crop,
                composition: page.widgetComposition,
                region: page.illustrationRegion,
                inset: inset,
                leadingInset: leadingInset,
                bottomInset: bottomInset,
                gap: medium ? 6 : (small ? 8 : 12),
                medium: medium,
                small: small,
                hasHeader: hasHeader,
                headerSize: headerSize,
                artworkLeading: fitsHorizontalArtwork ? size.width / 3 : 0,
                candidates: candidates
            )
        }

        return ZStack(alignment: .topLeading) {
            if hasHeader {
                VStack(alignment: .leading, spacing: headerSpacing) {
                    if display.showsDate {
                        dayLabel(size: daySize)
                        monthLabel(size: metadataSize)
                    }
                    lunarLabel(size: lunarSize)
                }
                .frame(width: headerSize.width, alignment: .leading)
                .fixedSize(horizontal: medium, vertical: true)
                .offset(x: leadingInset, y: inset)
            }
            if let resolvedQuote, let quoteText = visibleQuote {
                Group {
                    if resolvedQuote.truncates {
                        readableQuoteFallback(quoteText, size: resolvedQuote.fontSize)
                            .frame(width: resolvedQuote.rect.width, height: resolvedQuote.rect.height, alignment: .topLeading)
                    } else if medium, !resolvedQuote.lines.isEmpty {
                        renderedMediumLines(resolvedQuote.lines, size: resolvedQuote.fontSize)
                            .frame(width: resolvedQuote.rect.width, alignment: .topLeading)
                    } else {
                        quoteLabel(quoteText, size: resolvedQuote.fontSize, width: resolvedQuote.rect.width)
                            .frame(width: resolvedQuote.rect.width, alignment: .topLeading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .offset(x: resolvedQuote.rect.minX, y: resolvedQuote.rect.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    @ViewBuilder
    private func renderedMediumLines(_ lines: [String], size: CGFloat) -> some View {
        let ink = widgetArtworkColor(page.quoteColor)
        let halo = contrastingQuoteHalo(for: ink)
        let compact = size < 13
        let font = CalendarTypography.font(locale.calendarIsChinese ? .chineseQuote : .englishQuote, size: size)
        let stack = VStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { index in
                Text(verbatim: lines[index])
                    .font(font)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .foregroundStyle(ink)
        .shadow(color: halo, radius: compact ? 0.4 : 0.7)
        .shadow(color: halo.opacity(0.9), radius: compact ? 0.8 : max(1.3, size * 0.12))
        if #available(iOS 26, *), compact {
            stack.lineHeight(.exact(points: size * 1.15))
        } else {
            stack
        }
    }

    @ViewBuilder private func readableQuoteFallback(_ quote: String, size: CGFloat) -> some View {
        let ink = widgetArtworkColor(page.quoteColor)
        let halo = contrastingQuoteHalo(for: ink)
        let label = VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: quote)
                .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseQuote : .englishQuote, size: size))
                .truncationMode(.tail)
        }
            .foregroundStyle(ink)
            .shadow(color: halo, radius: 0.7)
            .shadow(color: halo.opacity(0.9), radius: max(1.3, size * 0.12))
        if #available(iOS 26, *), small || medium {
            label.lineHeight(.exact(points: size * 1.15))
        } else {
            label
        }
    }

    private func topAlignedForeground(size: CGSize) -> some View {
        let inset: CGFloat = small ? min(10, size.width * 0.06) : (medium ? 12 : 16)
        let leadingInset = inset + leadingInsetIncrease
        let availableWidth = max(1, size.width - leadingInset - inset)
        let textWidth: CGFloat
        switch family {
        case .systemMedium:
            textWidth = min(availableWidth, max(1, size.width * Self.wideQuoteFraction))
        case .systemExtraLarge:
            textWidth = availableWidth * Self.wideQuoteFraction
        default:
            textWidth = availableWidth
        }
        let mediumDaySize = min(63, size.height * 0.37)
        let adaptiveDaySize = (medium ? mediumDaySize : min(96, size.height * 0.25)) + dateSizeIncrease
        func daySize(_ scale: CGFloat = 1) -> CGFloat {
            small ? mediumDaySize * Self.mediumReferenceDayScale : adaptiveDaySize * scale
        }
        let quoteSize: CGFloat = (small ? 13 : (medium ? 14 : 21)) + quoteSizeIncrease
        let increase: CGFloat = medium ? 3 : (small ? 2 : 0)
        let bottomInset: CGFloat = display.showsQuote && (small || medium) ? (small ? 4 : 18) : inset
        return ViewThatFits(in: .vertical) {
            textStack(width: textWidth, daySize: daySize(), quoteSize: quoteSize + increase)
            if iPadWide {
                ForEach(1...8, id: \.self) { reduction in
                    textStack(width: textWidth, daySize: daySize(), quoteSize: quoteSize - CGFloat(reduction))
                }
            }
            textStack(width: textWidth, daySize: daySize(0.9), quoteSize: quoteSize * 0.9 + increase)
            textStack(width: textWidth, daySize: daySize(0.78), quoteSize: quoteSize * 0.8 + increase)
            textStack(width: textWidth, daySize: daySize(0.65), quoteSize: quoteSize * 0.72 + increase)
            textStack(width: textWidth, daySize: daySize(Self.mediumReferenceDayScale), quoteSize: quoteSize * 0.63 + increase)
            textStack(width: textWidth, daySize: daySize(0.45), quoteSize: quoteSize * 0.59 + increase, compact: true)
            textStack(width: textWidth, daySize: daySize(0.4), quoteSize: quoteSize * 0.55 + increase, compact: true)
            textStack(width: textWidth, daySize: daySize(0.4), quoteSize: quoteSize * 0.51 + increase, compact: true)
            if increase > 0 {
                // Keep the original compact fallback for exceptionally long quotations.
                textStack(width: textWidth, daySize: daySize(0.4), quoteSize: quoteSize * 0.51, compact: true)
            }
        }
        .frame(width: textWidth, height: max(1, size.height - inset - bottomInset), alignment: .topLeading)
        .padding(EdgeInsets(top: inset, leading: leadingInset, bottom: bottomInset, trailing: inset))
    }

    private func textStack(width: CGFloat, daySize: CGFloat, quoteSize: CGFloat, compact: Bool = false) -> some View {
        let compactDate = compact && !small
        return VStack(alignment: .leading, spacing: compactDate ? 2 : (small || medium ? 3 : 6)) {
            if display.showsDate {
                dayLabel(size: daySize)
                monthLabel(size: (compactDate ? 10 : (small || medium ? 12 : 18)) + metadataSizeIncrease)
            }
            lunarLabel(size: (compactDate ? 8 : (small || medium ? 9 : 13)) + metadataSizeIncrease)
            if let visibleQuote {
                quoteLabel(visibleQuote, size: small ? min(quoteSize, 13) : quoteSize)
                    .padding(.top, display.showsDate || lunarDate != nil ? (small || medium ? 5 : 12) : 0)
            }
        }
        // Give each candidate its final width before ViewThatFits measures its wrapped height.
        .frame(width: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func dayLabel(size: CGFloat) -> some View {
        Text(String(date.day))
            .font(CalendarTypography.font(.date, size: size))
            .foregroundStyle(accent)
            .widgetAccentable()
            .fixedSize()
            .frame(height: size * 0.82, alignment: .top)
            .offset(y: -size * 0.15)
    }

    private func monthLabel(size: CGFloat) -> some View {
        Text(locale.calendarIsChinese ? "\(date.month)月 · \(weekday)" : date.displayDate(locale: locale, template: "MMMEEE"))
            .font(CalendarTypography.font(.chineseTitle, size: size))
            .foregroundStyle(accent)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    @ViewBuilder
    private func lunarLabel(size: CGFloat) -> some View {
        if let lunarDate {
            Text(lunarDate)
                .font(CalendarTypography.font(.chineseBody, size: size))
                .foregroundStyle(accent)
                .shadow(color: .white.opacity(0.65), radius: 0.65, y: 0.5)
        }
    }

    private var visibleQuote: String? { display.showsQuote ? quote : nil }

    @ViewBuilder private func quoteLabel(_ quote: String, size: CGFloat, width: CGFloat? = nil) -> some View {
        let ink = widgetArtworkColor(page.quoteColor)
        let halo = contrastingQuoteHalo(for: ink)
        let compact = medium && size < 13
        let label = Group {
            if medium, let width {
                mediumQuote(quote, size: size, width: width)
            } else {
                artworkWidgetQuote(quote, size: size, locale: locale)
            }
        }
            .foregroundStyle(ink)
            .shadow(color: halo, radius: compact ? 0.4 : 0.7)
            .shadow(color: halo.opacity(0.9), radius: compact ? 0.8 : max(1.3, size * 0.12))
        if #available(iOS 26, *), small || compact {
            label.lineHeight(.exact(points: size * 1.15))
        } else {
            label
        }
    }

    // WidgetKit can reflow a multiline Text after SwiftUI measured it in the extension.
    // Keep the same native text rows in both passes, including the final punctuation.
    private func mediumQuote(_ quote: String, size: CGFloat, width: CGFloat) -> some View {
        let chinese = locale.calendarIsChinese
        let font = CalendarTypography.font(chinese ? .chineseQuote : .englishQuote, size: size)
        let face = chinese ? "SourceHanSerifSC-Bold" : "SourceSerif4Roman-ExtraLight"
        let measurementFont = UIFont(name: face, size: size) ?? UIFont.systemFont(ofSize: size)
        let text = NSAttributedString(string: quote, attributes: [.font: measurementFont])
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        var lines: [String] = []
        var start = 0
        while start < text.length {
            let count = CTTypesetterSuggestLineBreak(typesetter, start, width - size * (chinese ? 0.6 : 1))
            let range = count > 0 ? NSRange(location: start, length: count)
                : (quote as NSString).rangeOfComposedCharacterSequence(at: start)
            lines.append((quote as NSString).substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines))
            start = NSMaxRange(range)
        }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { index in
                Text(verbatim: lines[index])
                    .font(font)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private func contrastingQuoteHalo(for ink: Color) -> Color {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        UIColor(ink).getRed(&red, green: &green, blue: &blue, alpha: nil)
        let brightness = red * 0.2126 + green * 0.7152 + blue * 0.0722
        return brightness >= 0.5 ? Self.darkQuoteHalo : Self.lightQuoteHalo
    }

    private var weekday: String { date.displayDate(locale: locale, template: locale.calendarIsChinese ? "EEEE" : "EEE") }

    private var accessibilitySummary: String {
        var parts: [String] = []
        if display.showsDate { parts.append(date.displayDate(locale: locale, template: "yMMMEd")) }
        if let lunarDate { parts.append(lunarDate) }
        if let visibleQuote {
            parts.append(visibleQuote)
        }
        if parts.isEmpty { parts.append(locale.calendarText("日历插画", "Calendar artwork")) }
        return parts.joined(separator: "，")
    }
}

enum WidgetArtworkDate {
    static func lunar(_ date: CalendarDate) -> String? {
        guard let lunar = ArtworkLunarDate.text(year: date.year, month: date.month, day: date.day) else { return nil }
        guard let term = ArtworkSolarTerm.name(year: date.year, month: date.month, day: date.day) else { return lunar }
        return "\(lunar) · \(term)"
    }
}

private func artworkWidgetQuote(_ quote: String, size: CGFloat, locale: Locale) -> some View {
    VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: quote)
            .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseQuote : .englishQuote, size: size))
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
}

struct ArtworkLockWidgetView: View {
    @Environment(\.locale) private var locale
    let page: ArtworkPage
    let date: CalendarDate
    let family: WidgetFamily

    private var inkMaskBrightness: Double {
        let value = UInt32(page.paperColor.dropFirst(), radix: 16) ?? 0
        let red = Double((value >> 16) & 255) / 255
        let green = Double((value >> 8) & 255) / 255
        let blue = Double(value & 255) / 255
        return (red * 0.2126 + green * 0.7152 + blue * 0.0722) * 0.67 - 0.5
    }

    private var lockArtwork: some View {
        GeometryReader { geometry in
            let imageSize = WidgetArtworkImages.pixelSize(of: page)
            let crop = WidgetArtworkCrop(page: page, size: geometry.size, imageSize: imageSize)
            Rectangle().fill(Color.primary)
                .mask {
                    WidgetArtworkBackground(page: page, size: geometry.size, crop: crop)
                        .saturation(0).colorInvert()
                        .brightness(inkMaskBrightness).contrast(8).luminanceToAlpha()
                }
                .opacity(0.18)
        }
        .accessibilityHidden(true)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                VStack(spacing: 0) {
                    Text(String(date.day)).font(CalendarTypography.font(.date, size: 28))
                    Text(locale.calendarMonth(date.month)).font(CalendarTypography.font(.chineseBody, size: 9))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { lockArtwork.clipShape(Circle()) }
            case .accessoryRectangular:
                ViewThatFits(in: .vertical) {
                    HStack(spacing: 6) {
                        VStack(spacing: 0) {
                            Text(String(date.day)).font(CalendarTypography.font(.date, size: 28))
                            Text(locale.calendarMonth(date.month)).font(CalendarTypography.font(.chineseBody, size: 9))
                        }
                        artworkWidgetQuote(page.localizedQuote(locale: locale), size: 11, locale: locale)
                    }
                    artworkWidgetQuote(page.localizedQuote(locale: locale), size: 10, locale: locale)
                    artworkWidgetQuote(page.localizedQuote(locale: locale), size: 9, locale: locale)
                    artworkWidgetQuote(page.localizedQuote(locale: locale), size: 8, locale: locale)
                    artworkWidgetQuote(page.localizedQuote(locale: locale), size: 7, locale: locale)
                    artworkWidgetQuote(page.localizedQuote(locale: locale), size: 6.5, locale: locale)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { lockArtwork }
            default:
                Text("\(date.displayDate(locale: locale, template: "MMMd")) · \(locale.calendarText("语录日历", "Mao Quotes"))")
                    .font(CalendarTypography.font(.chineseBody, size: 12))
            }
        }
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(date.displayDate(locale: locale)), \(page.localizedAccessibleQuote(locale: locale))")
    }
}
#endif
