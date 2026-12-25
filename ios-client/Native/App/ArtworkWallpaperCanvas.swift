#if os(iOS)
import SwiftUI
import UIKit
import CalendarCore

/// Wallpaper artwork placement is shared by preview and exported pixels.
enum WallpaperSafeComposition {
    static func artworkRect(in size: CGSize) -> CGRect {
        let height = size.width * 1.5
        // Keep the previous vertical center, 3% below the middle of the canvas.
        return CGRect(x: 0, y: size.height * 0.53 - height / 2,
                      width: size.width, height: height)
    }
}

/// Chinese original-layout wallpapers use the same 360 × 540 artwork coordinates at every scale.
@MainActor
struct WallpaperQuoteLayout {
    let fontSize: CGFloat
    let advance: CGFloat
    let lines: [CGRect]
    static let safeArea = CGRect(x: 20, y: 40, width: 320, height: 466)
    private static var cache: [String: Self] = [:]

    static func targetSize(for page: ArtworkPage) -> CGFloat {
        switch page.quote.filter({ !$0.isPunctuation && !$0.isWhitespace }).count {
        case ...8: 26
        case ...16: 22
        case ...30: 19
        case ...45: 17
        default: 16
        }
    }

    static func placement(for page: ArtworkPage, locale: Locale) -> Self? {
        guard locale.calendarIsChinese else { return nil }
        let key = page.id + (locale.calendarIsTraditionalChinese ? "-Hant" : "-Hans")
        if let cached = cache[key] { return cached }
        guard let atlas = page.widgetComposition else { return nil }
        let segments = page.segments.map { locale.calendarChinese($0) }
        let vertical = page.direction == "vertical"
        let target = targetSize(for: page)
        let faces = atlas.protectedRegions.map {
            CGRect(x: $0.x * 360, y: $0.y * 540, width: $0.width * 360, height: $0.height * 540)
                .insetBy(dx: -6, dy: -6)
        }
        let singleColumn = vertical && segments.count == 1
        let originalLeft = vertical ? (page.x - Double(segments.count - 1) * page.columnSpacing) * 360 : page.x * 360
        let preferredTop = max(page.y * 540, singleColumn ? 72 : 54)
        var best: Self?
        var bestCost = CGFloat.infinity

        // Test individual lines instead of a bounding box so a short last line can sit beside a portrait.
        let minimumSize: CGFloat = !vertical && segments.count >= 8 ? 11.5 : 12
        for size in stride(from: target, through: minimumSize, by: -0.5) {
            let sizeCost = (target - size) * 2
            if sizeCost >= bestCost { break }
            let font = CalendarTypography.uiFont(.chineseQuote, size: size)
            let widths = vertical ? [] : segments.map {
                ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
            }
            for compact in [false, true] {
                let advance = size * (compact ? 1.14 : 1.24)
                let spacing = size * (compact ? 1.46 : 1.70)
                let offsets = segments.enumerated().map { index, text -> CGRect in
                    if vertical {
                        let extra = CGFloat(text.filter { $0 == "。" }.count) * size * page.punctuationExtraGap
                        return CGRect(x: CGFloat(segments.count - 1 - index) * spacing, y: 0, width: size,
                                      height: CGFloat(text.count - 1) * advance + font.lineHeight + extra)
                    }
                    return CGRect(x: 0, y: CGFloat(index) * spacing, width: widths[index], height: font.lineHeight)
                }
                let bounds = offsets.reduce(CGRect.null) { $0.union($1) }
                guard bounds.width <= safeArea.width, bounds.height <= safeArea.height else { continue }
                let left = max(safeArea.minX, singleColumn ? 54 - size / 2 : originalLeft - (vertical ? size / 2 : 0))
                let right = safeArea.maxX - bounds.width
                let top = min(preferredTop, safeArea.maxY - bounds.height)
                for x in [min(left, right), safeArea.minX, 36, 54, 78, right] where x <= right {
                    for y in [top, top - 12, top - 24, top - 48, top - 72, 54, safeArea.minY, top + 18, top + 42, top + 72]
                        where y >= safeArea.minY && y + bounds.height <= safeArea.maxY {
                        // One cost unit is half a point of type. Prefer moving into whitespace to shrinking.
                        let cost = sizeCost + (compact ? 0.65 : 0) + abs(x - left) / 40 + abs(y - preferredTop) / 52
                        guard cost < bestCost else { continue }
                        let rects = offsets.map { $0.offsetBy(dx: x, dy: y) }
                        guard !rects.contains(where: { line in faces.contains { $0.intersects(line) } }) else { continue }
                        let total = cost + inkCost(rects, atlas: atlas)
                        if total < bestCost {
                            best = Self(fontSize: size, advance: advance, lines: rects)
                            bestCost = total
                        }
                    }
                }
            }
        }
        cache[key] = best
        return best
    }

    private static func inkCost(_ rects: [CGRect], atlas: ArtworkWidgetComposition) -> CGFloat {
        let dx = 360 / CGFloat(atlas.columns), dy = 540 / CGFloat(atlas.rows)
        var peak = 0, sum = 0, count = 0
        for line in rects {
            // Leave air around fine details, including hands and the edges of clothing.
            let rect = line.insetBy(dx: -4, dy: -4)
            for row in Int(rect.minY / dy)..<Int(ceil(rect.maxY / dy)) {
                for column in Int(rect.minX / dx)..<Int(ceil(rect.maxX / dx)) {
                    let ink = Int(atlas.weights[row * atlas.columns + column])
                    peak = max(peak, ink)
                    sum += ink
                    count += 1
                }
            }
        }
        // When the entire background is detailed, keep the type readable instead of chasing small ink differences.
        let cost = CGFloat(max(0, peak - 32)) / 6 + CGFloat(sum) / CGFloat(max(count, 1)) / 5
        return min(cost, 18)
    }
}

struct ArtworkWallpaperCanvas: View {
    @Environment(\.locale) private var locale
    let page: ArtworkPage
    let image: UIImage?
    var showsQuote = true
    private static let artworkEdgeFade = LinearGradient(stops: [
        .init(color: .clear, location: 0),
        .init(color: .black.opacity(0.20), location: 0.01),
        .init(color: .black.opacity(0.90), location: 0.027),
        .init(color: .black, location: 0.04),
        .init(color: .black, location: 0.94),
        .init(color: .black.opacity(0.90), location: 0.96),
        .init(color: .black.opacity(0.45), location: 0.98),
        .init(color: .clear, location: 1)
    ], startPoint: .top, endPoint: .bottom)

    var body: some View {
        GeometryReader { geometry in
            let rect = WallpaperSafeComposition.artworkRect(in: geometry.size)
            ZStack(alignment: .topLeading) {
                artworkColor(page.paperColor)
                if let paper = paperStrip {
                    Image(uiImage: paper).resizable(resizingMode: .tile)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .opacity(0.45)
                }
                ArtworkPageSurface(sample: page, showsQuote: showsQuote,
                                   imageOverride: { image }, artworkEdgeFade: Self.artworkEdgeFade,
                                   wallpaperQuote: showsQuote ? WallpaperQuoteLayout.placement(for: page, locale: locale) : nil)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
            }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(showsQuote ? page.localizedAccessibleQuote(locale: locale) : locale.calendarText("仅插画", "Artwork Only"))
    }

    private var paperStrip: UIImage? {
        guard let image = image?.cgImage,
              let strip = image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: 100)) else { return nil }
        return UIImage(cgImage: strip, scale: 3, orientation: .up)
    }
}

/// Multi-template share card canvas (3:4 and 1:1) for Xiaohongshu & WeChat Moments.
struct DailyShareCardCanvas: View {
    @Environment(\.locale) private var locale
    let page: ArtworkPage?
    let image: UIImage?
    let content: DailyContentPack
    let date: CalendarDate
    var template: ShareCardTemplate = .classicRing
    var hidesWatermark = false
    var personalNote: String? = nil

    private var quoteText: String {
        if let page { return page.localizedQuote(locale: locale) }
        return content.localizedQuote(locale: locale)
    }

    private var sourceText: String? {
        DailyArtworkCatalog.briefSource(for: content.id, locale: locale)
    }

    private var interpretationFullText: String? {
        let body = content.localizedEditorialSections(locale: locale)
            .first(where: { $0.kind == .plainLanguageInterpretation })?.body
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let body, !body.isEmpty else { return nil }
        return body
    }

    private var englishInterpretationExcerpt: String? {
        guard let body = interpretationFullText else { return nil }
        let paragraphs = body
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let joined = paragraphs.prefix(3).joined(separator: "\n\n")
        let hasNote = personalNote?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let maxChars = hasNote ? 260 : 420
        if joined.count <= maxChars { return joined }
        return String(joined.prefix(maxChars)) + "…"
    }

    private var gregorianHeaderLine: String {
        if locale.calendarIsChinese {
            let weekday = date.displayDate(locale: locale, template: "EEEE")
            return locale.calendarChinese("\(date.year)年\(date.month)月 · \(weekday)")
        }
        return date.displayDate(locale: locale, template: "yMMMEEEEd")
    }

    private var fullDateHeaderLine: String {
        if locale.calendarIsChinese {
            let weekday = date.displayDate(locale: locale, template: "EEEE")
            let base = "\(date.year)年\(date.month)月\(date.day)日 · \(weekday)"
            if let lunarHeaderLine {
                return locale.calendarChinese("\(base)  \(lunarHeaderLine)")
            }
            return locale.calendarChinese(base)
        }
        return date.displayDate(locale: locale, template: "yMMMEEEEd")
    }

    private var lunarHeaderLine: String? {
        guard locale.calendarIsChinese,
              let lunar = ArtworkLunarDate.text(year: date.year, month: date.month, day: date.day) else {
            return nil
        }
        if let term = ArtworkSolarTerm.name(year: date.year, month: date.month, day: date.day) {
            return locale.calendarChinese("\(lunar) · \(term)")
        }
        return locale.calendarChinese(lunar)
    }

    var body: some View {
        Group {
            switch template {
            case .classicRing:
                classicRingCanvas
            case .verticalLetter:
                verticalLetterCanvas
            case .editorialDigest:
                editorialDigestCanvas
            case .minimalSquare:
                minimalSquareCanvas
            }
        }
        .frame(width: template.canvasWidth, height: template.canvasHeight)
        .background { paperBackdrop }
        .clipped()
    }

    private var paperBackdrop: some View {
        ZStack {
            CalendarPalette.appBackground
            Image(decorative: "CalendarPaperIvoryCandidate")
                .resizable()
                .scaledToFill()
                .frame(width: template.canvasWidth, height: template.canvasHeight)
                .clipped()
                .opacity(0.24)
        }
        .frame(width: template.canvasWidth, height: template.canvasHeight)
        .clipped()
    }

    private var classicRingCanvas: some View {
        let cardWidth: CGFloat = hidesWatermark ? 840 : 780
        return VStack(spacing: 0) {
            Spacer(minLength: hidesWatermark ? 0 : 74)

            ZStack(alignment: .top) {
                cardFace
                    .frame(width: cardWidth, height: cardWidth * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(CalendarPalette.paperEdge.opacity(0.55), lineWidth: 1.5)
                    }
                    .shadow(color: CalendarPalette.ink.opacity(0.14), radius: 22, x: 0, y: 14)

                CalendarPunchedHole()
                    .scaleEffect(2.1)
                    .offset(y: 44)

                Image("CalendarCopperRingCandidateV3")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 58, height: 150)
                    .offset(x: -1.5, y: -50)
            }
            .padding(.top, hidesWatermark ? 50 : 0)

            Spacer(minLength: 28)

            if !hidesWatermark {
                brandFooter
                    .padding(.bottom, 52)
            }
        }
        .frame(width: template.canvasWidth, height: template.canvasHeight)
    }

    /// Borderless letter with a shared margin for the date, illustration and footer.
    private var verticalLetterCanvas: some View {
        let margin: CGFloat = 60
        return VStack(spacing: 0) {
            // Optically aligned date header
            HStack(alignment: .center, spacing: 18) {
                opticalDateNumber(day: date.day, size: 70)
                Rectangle()
                    .fill(CalendarPalette.vermilion.opacity(0.55))
                    .frame(width: 2, height: 50)
                VStack(alignment: .leading, spacing: 6) {
                    Text(gregorianHeaderLine)
                        .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseTitle : .englishQuote, size: 22))
                        .foregroundStyle(CalendarPalette.ink.opacity(0.88))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if let lunarHeaderLine {
                        Text(lunarHeaderLine)
                            .font(CalendarTypography.font(.chineseBody, size: 19))
                            .foregroundStyle(CalendarPalette.secondaryInk)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 12)
                sealStamp
            }
            .padding(.top, 56)

            flexibleArtwork(width: template.canvasWidth - 2 * margin, cornerRadius: 10)
                .padding(.top, 26)

            VStack(spacing: 20) {
                Text(quoteText)
                    .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseQuote : .englishQuote,
                                                  size: locale.calendarIsChinese ? 46 : 34))
                    .foregroundStyle(CalendarPalette.ink)
                    .multilineTextAlignment(.center)
                    .lineSpacing(13)
                    .lineLimit(4)
                    .minimumScaleFactor(0.72)

                if let sourceText {
                    Text("—— \(sourceText)")
                        .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: 23))
                        .foregroundStyle(CalendarPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.top, 40)
            .padding(.bottom, hidesWatermark ? 60 : 40)

            if !hidesWatermark {
                compactBrandFooter
            }
        }
        .padding(.horizontal, margin)
        .frame(width: template.canvasWidth, height: template.canvasHeight)
    }

    // Fit the complete card so a long quote or note cannot push the footer off the canvas.
    @ViewBuilder private var editorialDigestCanvas: some View {
        if locale.calendarIsChinese, interpretationFullText != nil {
            let presets: [(size: CGFloat, spacing: CGFloat)] = [
                (24, 10), (22, 9), (20.5, 8), (19, 7), (17.5, 6), (16.5, 5)
            ]
            ViewThatFits(in: .vertical) {
                ForEach(presets.indices, id: \.self) { index in
                    digestLayout(reading: presets[index])
                }
                digestLayout(reading: nil)
            }
        } else {
            digestLayout(reading: nil)
        }
    }

    private func digestLayout(reading: (size: CGFloat, spacing: CGFloat)?) -> some View {
        let trimmedNote = personalNote?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasNote = trimmedNote?.isEmpty == false
        let minimumArtworkHeight: CGFloat = reading == nil ? 390 : (hasNote ? 450 : 540)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                HStack(spacing: 12) {
                    Rectangle()
                        .fill(CalendarPalette.vermilion)
                        .frame(width: 5, height: 24)
                    Text(fullDateHeaderLine)
                        .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseTitle : .englishQuote, size: 22))
                        .foregroundStyle(CalendarPalette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 12)
                sealStamp
            }
            .padding(.top, 48)
            .padding(.horizontal, 60)

            flexibleArtwork(width: 960, cornerRadius: 12)
                .frame(minHeight: minimumArtworkHeight)
                .padding(.top, 18)
                .padding(.horizontal, 60)

            // Highlighted quote callout block
            VStack(alignment: .leading, spacing: 10) {
                Text(quoteText)
                    .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseQuote : .englishQuote,
                                                  size: locale.calendarIsChinese ? 34 : 28))
                    .foregroundStyle(CalendarPalette.ink)
                    .lineSpacing(9)
                    .lineLimit(3)
                    .minimumScaleFactor(0.76)

                if let sourceText {
                    Text(sourceText)
                        .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: 20))
                        .foregroundStyle(CalendarPalette.vermilion)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CalendarPalette.vermilion.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(CalendarPalette.vermilion)
                    .frame(width: 5)
                    .padding(.vertical, 12)
                    .padding(.leading, 6)
            }
            .padding(.top, 20)
            .padding(.horizontal, 60)

            if let interpretation = locale.calendarIsChinese ? interpretationFullText : englishInterpretationExcerpt {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Rectangle().fill(CalendarPalette.vermilion).frame(width: 5, height: 22)
                        Text(locale.calendarText("当下解读", "Reading for Today"))
                            .font(CalendarTypography.font(.chineseTitle, size: 23))
                            .foregroundStyle(CalendarPalette.vermilion)
                    }
                    if locale.calendarIsChinese {
                        Text(interpretation)
                            .font(CalendarTypography.font(.chineseBody, size: reading?.size ?? 16.5))
                            .foregroundStyle(CalendarPalette.ink.opacity(0.88))
                            .lineSpacing(reading?.spacing ?? 5)
                            .fixedSize(horizontal: false, vertical: reading != nil)
                    } else {
                        Text(interpretation)
                            .font(CalendarTypography.font(.englishQuote, size: 23))
                            .foregroundStyle(CalendarPalette.ink.opacity(0.88))
                            .lineSpacing(10)
                            .lineLimit(hasNote ? 5 : 9)
                    }
                }
                .padding(.top, 20)
                .padding(.horizontal, 64)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let note = trimmedNote, !note.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(locale.calendarText("我的感悟", "My Reflection"))
                        .font(CalendarTypography.font(.chineseTitle, size: 20))
                        .foregroundStyle(CalendarPalette.vermilion)
                    Text(note)
                        .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: 21))
                        .foregroundStyle(CalendarPalette.ink)
                        .lineSpacing(7)
                        .lineLimit(3)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CalendarPalette.paper.opacity(0.8), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(CalendarPalette.vermilion.opacity(0.28), lineWidth: 1))
                .padding(.top, 14)
                .padding(.horizontal, 60)
            }

            if !hidesWatermark {
                compactBrandFooter
                    .padding(.top, 20)
                    .padding(.horizontal, 60)
            }
        }
        .padding(.bottom, hidesWatermark ? 48 : 0)
    }

    private func flexibleArtwork(width: CGFloat, cornerRadius: CGFloat) -> some View {
        GeometryReader { proxy in
            artworkFrame(width: width, height: proxy.size.height, cornerRadius: cornerRadius)
        }
        .frame(width: width)
        .layoutPriority(-1)
    }

    /// 1:1 gallery poster with an illustration fitted above the date and quote.
    private var minimalSquareCanvas: some View {
        VStack(spacing: 0) {
            flexibleArtwork(width: 1000, cornerRadius: 12)
                .padding(.top, 40)
                .padding(.horizontal, 40)

            HStack(alignment: .center, spacing: 26) {
                // Optically trimmed date stack
                VStack(alignment: .center, spacing: 8) {
                    opticalDateNumber(day: date.day, size: 78)
                    Text(locale.calendarIsChinese
                         ? locale.calendarChinese("\(date.month)月 · \(date.displayDate(locale: locale, template: "EEEE"))")
                         : date.displayDate(locale: locale, template: "MMMEEE"))
                        .font(CalendarTypography.font(.chineseTitle, size: 20))
                        .foregroundStyle(CalendarPalette.secondaryInk)
                        .lineLimit(1)
                }
                .fixedSize()

                Rectangle()
                    .fill(CalendarPalette.vermilion.opacity(0.45))
                    .frame(width: 1.5, height: 98)

                VStack(alignment: .leading, spacing: 12) {
                    Text(quoteText)
                        .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseQuote : .englishQuote,
                                                      size: locale.calendarIsChinese ? 34 : 28))
                        .foregroundStyle(CalendarPalette.ink)
                        .lineSpacing(8)
                        .lineLimit(3)
                        .minimumScaleFactor(0.72)

                    squareAttribution
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 44)
            .padding(.top, 30)
            .padding(.bottom, 40)
        }
        .frame(width: template.canvasWidth, height: template.canvasHeight)
    }

    private var squareAttribution: some View {
        let source = Text(sourceText ?? "")
            .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: 19))
            .foregroundStyle(CalendarPalette.secondaryInk)

        // Measure both variants together so toggling the badge keeps the first source line in place.
        return ZStack(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
            source.lineLimit(2)
                .opacity(hidesWatermark ? 1 : 0)
                .accessibilityHidden(!hidesWatermark)

            HStack(spacing: 12) {
                source.lineLimit(1)
                Spacer(minLength: 8)
                Text(locale.calendarText("毛选日历", traditional: "毛選日曆", "Mao Quotes"))
                    .font(CalendarTypography.font(.chineseTitle, size: 18))
                    .foregroundStyle(CalendarPalette.vermilion)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(CalendarPalette.vermilion.opacity(0.78), lineWidth: 1.3))
                    .fixedSize()
            }
            .opacity(hidesWatermark ? 0 : 1)
            .accessibilityHidden(hidesWatermark)
        }
    }

    /// Trims Libre Bodoni's deep descender line box so numerals align optically with Chinese/Latin metadata.
    private func opticalDateNumber(day: Int, size: CGFloat) -> some View {
        Text(String(format: "%02d", day))
            .font(CalendarTypography.font(.date, size: size))
            .foregroundStyle(CalendarPalette.vermilion)
            .fixedSize()
            .frame(height: size * 0.76, alignment: .top)
            .offset(y: -size * 0.14)
    }

    private func artworkDrawMetrics(imageSize: CGSize, targetSize: CGSize) -> (width: CGFloat, height: CGFloat, x: CGFloat, y: CGFloat) {
        let scale = max(targetSize.width / max(1, imageSize.width),
                        targetSize.height / max(1, imageSize.height))
        let drawWidth = imageSize.width * scale
        let drawHeight = imageSize.height * scale
        let region = page?.illustrationRegion ?? ArtworkIllustrationRegion(x: 0, y: 0.10, width: 1, height: 0.78)
        let faces = page?.widgetComposition?.protectedRegions ?? []
        let faceUnion = faces.reduce(CGRect.null) { acc, face in
            acc.union(CGRect(x: face.x, y: face.y, width: face.width, height: face.height))
        }

        let subjectCenterY = (region.y + region.height * 0.5) * drawHeight
        let rawTop = targetSize.height * 0.5 - subjectCenterY
        let minTop = targetSize.height - drawHeight
        var clampedTop = min(0, max(minTop, rawTop))

        // Guarantee faces & hats stay comfortably inside the frame with top breathing room.
        if !faceUnion.isNull {
            let topMargin = faces.count == 1 ? min(targetSize.height * 0.24, 146) : min(targetSize.height * 0.12, 64)
            let bottomMargin = min(targetSize.height * 0.08, 36)
            let faceTopPx = faceUnion.minY * drawHeight
            let faceBottomPx = faceUnion.maxY * drawHeight
            let maxAllowedTop = topMargin - faceTopPx
            let minAllowedTop = (targetSize.height - bottomMargin) - faceBottomPx
            if minAllowedTop <= maxAllowedTop {
                // Tall frames can otherwise expose too much of the calendar's blank header.
                let upperAnchor = targetSize.height * 0.25 - faceTopPx
                clampedTop = min(maxAllowedTop, max(minAllowedTop, min(upperAnchor, clampedTop)))
            } else {
                clampedTop = maxAllowedTop
            }
            clampedTop = min(0, max(minTop, clampedTop))
        }

        let subjectCenterX = (region.x + region.width * 0.5) * drawWidth
        let rawLeft = targetSize.width * 0.5 - subjectCenterX
        let minLeft = targetSize.width - drawWidth
        let clampedLeft = min(0, max(minLeft, rawLeft))
        return (drawWidth, drawHeight, clampedLeft, clampedTop)
    }

    /// Crops the illustration cleanly around its subject & face-protected regions (no fog or text overlay).
    @ViewBuilder
    private func artworkFrame(width: CGFloat, height: CGFloat, cornerRadius: CGFloat) -> some View {
        Group {
            if let image {
                let metrics = artworkDrawMetrics(imageSize: image.size, targetSize: CGSize(width: width, height: height))
                Color.clear
                    .frame(width: width, height: height)
                    .overlay(alignment: .topLeading) {
                        Image(uiImage: image)
                            .resizable()
                            .frame(width: metrics.width, height: metrics.height)
                            .offset(x: metrics.x, y: metrics.y)
                    }
                    .clipped()
            } else {
                CardArtworkBackground()
                    .frame(width: width, height: height)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var sealStamp: some View {
        Text(locale.calendarIsChinese ? locale.calendarChinese("毛选") : "MQ")
            .font(CalendarTypography.font(.chineseTitle, size: 24))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(CalendarPalette.vermilion, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var compactBrandFooter: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(CalendarPalette.paperEdge.opacity(0.55))
                .frame(height: 1)
            compactBrandLine
                .padding(.vertical, 31)
        }
    }

    private var compactBrandLine: some View {
        HStack {
            HStack(spacing: 10) {
                Text(locale.calendarIsChinese ? locale.calendarChinese("毛选") : "MQ")
                    .font(CalendarTypography.font(.chineseTitle, size: 17))
                    .foregroundStyle(CalendarPalette.vermilion)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(CalendarPalette.vermilion.opacity(0.85), lineWidth: 1.5))
                Text(locale.calendarText("毛选日历 · 每日一页经典", traditional: "毛選日曆 · 每日一頁經典", "Mao Quotes · Daily Wisdom"))
                    .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseTitle : .englishQuote, size: 22))
                    .foregroundStyle(CalendarPalette.ink.opacity(0.86))
            }
            Spacer()
            Text(locale.calendarText("App Store 搜索「毛选日历」", traditional: "App Store 搜尋「毛選日曆」", "On the App Store"))
                .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: 17))
                .foregroundStyle(CalendarPalette.secondaryInk.opacity(0.72))
        }
    }

    @ViewBuilder
    private var cardFace: some View {
        if let page {
            ArtworkPageSurface(
                sample: page,
                date: date,
                showsQuote: true,
                fillsHeight: false,
                isThumbnail: false,
                showsSolarTerm: true,
                imageOverride: { image }
            )
        } else {
            TodayFrontCard(
                date: date,
                content: content,
                openDetail: {},
                showsDetailEntry: false,
                fillsArtwork: false,
                showsDropShadow: false
            )
        }
    }

    private var brandFooter: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                if locale.calendarIsChinese {
                    Text(locale.calendarChinese("毛选"))
                        .font(CalendarTypography.font(.chineseTitle, size: 18))
                        .foregroundStyle(CalendarPalette.vermilion)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(CalendarPalette.vermilion.opacity(0.85), lineWidth: 1.5)
                        )
                    Text(locale.calendarChinese("毛选日历 · 每日一页经典"))
                        .font(CalendarTypography.font(.chineseTitle, size: 26))
                        .foregroundStyle(CalendarPalette.ink.opacity(0.88))
                } else {
                    Text("Mao Quotes · Daily Wisdom Calendar")
                        .font(CalendarTypography.font(.englishQuote, size: 24))
                        .foregroundStyle(CalendarPalette.ink.opacity(0.88))
                }
            }
            Text(locale.calendarText("App Store 搜索「毛选日历」", traditional: "App Store 搜尋「毛選日曆」", "Available on the App Store"))
                .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: 17))
                .foregroundStyle(CalendarPalette.secondaryInk.opacity(0.72))
        }
    }
}
#endif
