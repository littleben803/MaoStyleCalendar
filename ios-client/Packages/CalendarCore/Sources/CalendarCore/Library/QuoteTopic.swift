import Foundation

public enum QuoteTopic: String, CaseIterable, Codable, Identifiable, Sendable, Hashable {
    case contradiction
    case protracted
    case investigation
    case teamwork
    case reflection
    case independence

    public static let freePreviewCount = 2

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .contradiction: "target"
        case .protracted: "hourglass"
        case .investigation: "magnifyingglass.circle"
        case .teamwork: "person.3"
        case .reflection: "arrow.triangle.2.circlepath"
        case .independence: "flame"
        }
    }

    public func title(locale: Locale) -> String {
        switch self {
        case .contradiction:
            locale.calendarText("抓主要矛盾", "Key Contradictions")
        case .protracted:
            locale.calendarText("论持久战", "Protracted Effort")
        case .investigation:
            locale.calendarText("调查研究", "Investigation & Reality")
        case .teamwork:
            locale.calendarText("团结与带队", "Teamwork & Leadership")
        case .reflection:
            locale.calendarText("批评与复盘", "Reflection & Growth")
        case .independence:
            locale.calendarText("独立与星火", "Independence & Spark")
        }
    }

    public func subtitle(locale: Locale) -> String {
        switch self {
        case .contradiction:
            locale.calendarText("破局决策 · 统筹抓重点", "Decide what truly matters")
        case .protracted:
            locale.calendarText("低谷定力 · 长期主义", "Stay steady through long cycles")
        case .investigation:
            locale.calendarText("实事求是 · 实践出真知", "Test ideas against reality")
        case .teamwork:
            locale.calendarText("沟通协作 · 凝聚人心", "Listen, align, and lead teams")
        case .reflection:
            locale.calendarText("谦虚谨慎 · 自我迭代", "Learn fast from every setback")
        case .independence:
            locale.calendarText("清醒自信 · 反内耗", "Keep agency and inner fire")
        }
    }
}
