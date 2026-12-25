import Foundation

private final class TraditionalChineseConverter: @unchecked Sendable {
    static let shared = TraditionalChineseConverter()
    private let lock = NSLock()
    private var cache: [String: String] = [:]

    // Post-conversion refinements for historical prose, solar terms, and standard Traditional Chinese usage.
    private static let postCorrections: [(String, String)] = [
        ("谷雨", "穀雨"),
        ("反復", "反覆"),
        ("精准", "精準"),
        ("標准", "標準"),
        ("水准", "水準"),
        ("准則", "準則"),
        ("瞄准", "瞄準"),
        ("准確", "準確"),
        ("不准", "不準"),
        ("啓蒙", "啟蒙"),
        ("啓發", "啟發"),
        ("平台", "平臺"),
        ("舞台", "舞臺"),
        ("前台", "前臺"),
        ("後台", "後臺"),
        ("出台", "出臺"),
        ("站台", "站臺"),
        ("講台", "講臺"),
        ("高台", "高臺"),
        ("炮台", "砲臺"),
        ("聯系", "聯繫"),
        ("關系", "關係"),
        ("斗爭", "鬥爭"),
        ("奮斗", "奮鬥"),
        ("戰斗", "戰鬥"),
        ("復雜", "複雜"),
        ("復習", "複習"),
        ("復盤", "複盤"),
        ("重復", "重複"),
        ("里邊", "裡邊"),
        ("里面", "裡面"),
        ("心里", "心裡"),
        ("手里", "手裡"),
        ("眼里", "眼裡"),
        ("家里", "家裡"),
        ("屋里", "屋裡"),
        ("村里", "村裡"),
        ("城里", "城裡"),
        ("這里", "這裡"),
        ("那里", "那裡"),
        ("哪里", "哪裡"),
        ("歷史", "歷史"),
        ("日歷", "日曆"),
        ("農歷", "農曆"),
        ("台歷", "台曆"),
        ("萬年歷", "萬年曆"),
    ]

    func convert(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        lock.lock()
        if let cached = cache[text] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let mutable = NSMutableString(string: text)
        CFStringTransform(mutable, nil, "Simplified-Traditional" as CFString, false)
        var result = mutable as String
        for (wrong, right) in Self.postCorrections where result.contains(wrong) {
            result = result.replacingOccurrences(of: wrong, with: right)
        }

        lock.lock()
        if cache.count > 4096 { cache.removeAll(keepingCapacity: true) }
        cache[text] = result
        lock.unlock()
        return result
    }
}

public extension String {
    var calendarTraditionalChinese: String {
        TraditionalChineseConverter.shared.convert(self)
    }

    var calendarSimplifiedChinese: String {
        guard !isEmpty else { return self }
        let mutable = NSMutableString(string: self)
        CFStringTransform(mutable, nil, "Traditional-Simplified" as CFString, false)
        return mutable as String
    }
}

public extension Locale {
    var calendarIsChinese: Bool { identifier.lowercased().hasPrefix("zh") }

    var calendarIsTraditionalChinese: Bool {
        let lower = identifier.lowercased()
        guard lower.hasPrefix("zh") else { return false }
        return lower.contains("hant")
            || lower.contains("-tw") || lower.contains("_tw")
            || lower.contains("-hk") || lower.contains("_hk")
            || lower.contains("-mo") || lower.contains("_mo")
    }

    func calendarChinese(_ simplified: String) -> String {
        calendarIsTraditionalChinese ? simplified.calendarTraditionalChinese : simplified
    }

    func calendarText(_ chinese: String, _ english: String) -> String {
        guard calendarIsChinese else { return english }
        return calendarIsTraditionalChinese ? chinese.calendarTraditionalChinese : chinese
    }

    func calendarText(_ simplified: String, traditional: String, _ english: String) -> String {
        guard calendarIsChinese else { return english }
        return calendarIsTraditionalChinese ? traditional : simplified
    }

    func calendarMonth(_ month: Int) -> String {
        guard (1...12).contains(month) else { return "—" }
        return calendarIsChinese ? "\(month)月" : ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][month - 1]
    }
}

public extension CalendarDate {
    func displayDate(locale: Locale, template: String = "yMMMd") -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else { return "—" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        if locale.calendarIsTraditionalChinese {
            formatter.locale = Locale(identifier: "zh_Hant")
        } else if locale.calendarIsChinese {
            formatter.locale = Locale(identifier: "zh_Hans")
        } else {
            formatter.locale = Locale(identifier: "en_US")
        }
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}

public extension DailyContentPack {
    /// Never silently substitute Chinese when English is requested.
    func localizedQuote(locale: Locale) -> String {
        let tag = locale.calendarIsChinese ? "zh" : "en"
        guard let text = quoteTexts.first(where: { $0.languageTag.hasPrefix(tag) })?.text else {
            return locale.calendarText("语录待内容审核", "English translation unavailable")
        }
        return locale.calendarIsChinese ? locale.calendarChinese(text) : text
    }

    func localizedEditorialSections(locale: Locale) -> [EditorialSection] {
        let tag = locale.calendarIsChinese ? "zh" : "en"
        let matched = editorialSections.filter { $0.languageTag.hasPrefix(tag) }
            .sorted { $0.displayOrder < $1.displayOrder }
        guard locale.calendarIsTraditionalChinese else { return matched }
        return matched.map { section in
            EditorialSection(
                id: section.id,
                languageTag: "zh-Hant",
                kind: section.kind,
                displayOrder: section.displayOrder,
                body: section.body.calendarTraditionalChinese
            )
        }
    }
}
