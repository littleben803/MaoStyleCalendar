import Foundation

public enum ShareCardTemplate: String, CaseIterable, Identifiable, Sendable, Hashable {
    case classicRing
    case verticalLetter
    case editorialDigest
    case minimalSquare

    public var id: String { rawValue }

    public var requiresFullAccess: Bool {
        self != .classicRing
    }

    public var canvasWidth: Double { 1080 }

    public var canvasHeight: Double {
        switch self {
        case .minimalSquare: 1080
        case .classicRing, .verticalLetter, .editorialDigest: 1440
        }
    }

    public var aspectRatio: Double {
        canvasWidth / canvasHeight
    }

    public func title(locale: Locale) -> String {
        switch self {
        case .classicRing:
            locale.calendarText("经典铜环", "Classic Ring")
        case .verticalLetter:
            locale.calendarText("宣纸信笺", "Paper Letter")
        case .editorialDigest:
            locale.calendarText("深读长卡", "Reading Card")
        case .minimalSquare:
            locale.calendarText("极简方图", "Square Poster")
        }
    }

    public func subtitle(locale: Locale) -> String {
        switch self {
        case .classicRing:
            locale.calendarText("3:4 经典撕页日历", "3:4 tear-off card")
        case .verticalLetter:
            locale.calendarText("3:4 书卷留白画框", "3:4 framed letter")
        case .editorialDigest:
            locale.calendarText("3:4 含出处与解读", "3:4 with reading")
        case .minimalSquare:
            locale.calendarText("1:1 朋友圈与方图", "1:1 square print")
        }
    }
}
