#if os(iOS)
import Foundation
import CalendarCore

struct ArtworkIllustrationRegion: Codable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    var aspectRatio: Double { width / (height * 1.5) }
}

enum ArtworkWidgetQuotePlacement: String, Decodable, Sendable {
    case upperRight, narrowLeft
}

struct ArtworkWidgetComposition: Decodable, Sendable {
    let columns: Int
    let rows: Int
    let weights: [UInt8]
    let protectedRegions: [ArtworkIllustrationRegion]
    let sourceChecksum: String

    private enum CodingKeys: String, CodingKey {
        case columns, rows, ink, protectedRegions, sourceChecksum
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        columns = try values.decode(Int.self, forKey: .columns)
        rows = try values.decode(Int.self, forKey: .rows)
        protectedRegions = try values.decode([ArtworkIllustrationRegion].self, forKey: .protectedRegions)
        sourceChecksum = try values.decode(String.self, forKey: .sourceChecksum)
        let hex = Array(try values.decode(String.self, forKey: .ink))
        guard columns > 0, rows > 0, hex.count == columns * rows * 2 else {
            throw DecodingError.dataCorruptedError(forKey: .ink, in: values, debugDescription: "Invalid composition grid")
        }
        weights = try stride(from: 0, to: hex.count, by: 2).map { index in
            guard let weight = UInt8(String(hex[index...index + 1]), radix: 16) else {
                throw DecodingError.dataCorruptedError(forKey: .ink, in: values, debugDescription: "Invalid ink weight")
            }
            return weight
        }
    }
}

private struct ArtworkWidgetCompositionAtlas: Decodable {
    let version: Int
    let artworks: [String: ArtworkWidgetComposition]
}

private struct ArtworkEditorialRecord: Decodable {
    let sourceFragments: [SourceFragment]
    let sections: [EditorialSection]
}

struct ArtworkEnglishRecord: Decodable {
    let title: String
    let quote: String
    let sections: [EditorialSection]
    let sourceChecksum: String
}

private struct ArtworkEnglishAtlas: Decodable {
    let version: Int
    let provenance: String
    let status: String
    let records: [String: ArtworkEnglishRecord]
}

private struct ArtworkTopicAtlas: Decodable {
    let version: Int
    let topics: [QuoteTopic]
    let records: [String: [QuoteTopic]]
}

struct ArtworkPage: Decodable, Identifiable, Sendable {
    let id: String
    let contentPackID: String
    let revision: Int?
    let illustrationRegion: ArtworkIllustrationRegion?
    let widgetQuotePlacement: ArtworkWidgetQuotePlacement?
    let widgetSourceWindowTop: Double?
    let title: String
    let filename: String
    let assetChecksum: String?
    let segments: [String]
    let direction: String
    let quoteColor: String
    let dateColor: String
    let auxiliaryColor: String
    let paperColor: String
    let x: Double
    let y: Double
    let fontSize: Double
    let step: Double
    let columnSpacing: Double
    let punctuationExtraGap: Double
    let datePosition: String
    let reviewStatus: String
    let notes: [String]

    var quote: String { segments.joined().replacingOccurrences(of: "　", with: "") }
    var english: ArtworkEnglishRecord? { DailyArtworkCatalog.englishEditorial[id] }
    func localizedQuote(locale: Locale) -> String {
        locale.calendarIsChinese ? locale.calendarChinese(quote) : english?.quote ?? "English translation unavailable"
    }
    func localizedAccessibleQuote(locale: Locale) -> String {
        localizedQuote(locale: locale)
    }
    func localizedTitle(locale: Locale) -> String {
        locale.calendarIsChinese ? locale.calendarChinese(title) : english?.title ?? id
    }
    var widgetComposition: ArtworkWidgetComposition? {
        guard let composition = DailyArtworkCatalog.widgetCompositions[filename],
              composition.sourceChecksum == assetChecksum else { return nil }
        return composition
    }
    var content: DailyContentPack {
        let contentID = contentPackID
        let details = DailyArtworkCatalog.editorialDetails[contentID]
        var texts = [QuoteText(id: "\(contentID)-zh", languageTag: "zh-Hans", kind: .editorialExcerpt,
                               text: quote, translationProvenance: .notApplicable)]
        var sections = details?.sections ?? []
        if let english {
            texts.append(QuoteText(id: "\(contentID)-en", languageTag: "en", kind: .editorialTranslation,
                                   text: english.quote, translationProvenance: .projectEditorial))
            sections += english.sections
            sections.append(EditorialSection(id: "\(contentID)-translation-note-en", languageTag: "en",
                kind: .translationNote, displayOrder: 0,
                body: "Project editorial translation from the Chinese text, not a verbatim published English translation. References cite the Chinese edition." + ((details?.sourceFragments.isEmpty ?? true) ? " Attribution to Mao Zedong remains unverified for this card." : "")))
        }
        return DailyContentPack(
            id: contentID, kind: .base, revision: revision ?? 1, reviewStatus: .candidate, pairingLocked: true,
            quoteTexts: texts,
            sourceFragments: details?.sourceFragments ?? [],
            editorialSections: sections,
            artworkAssets: [ArtworkAsset(id: "\(contentID)-art", role: .primary, assetName: filename, approvalStatus: .candidate)],
            verificationRecords: []
        )
    }
}

/// Candidate artwork shared by the iPhone App and its Widget, excluded from Release.
/// The complete pool uses the existing versioned annual allocator.
enum DailyArtworkCatalog {
    static let defaultWidgetArtworkID = "pack-0259"
    static let directory = CalendarResources.bundle?.resourceURL?.appendingPathComponent("DailyArtwork", isDirectory: true)
    static let widgetCompositions: [String: ArtworkWidgetComposition] = {
        guard let url = directory?.appendingPathComponent("widget-composition.json"),
              let data = try? Data(contentsOf: url),
              let atlas = try? JSONDecoder().decode(ArtworkWidgetCompositionAtlas.self, from: data),
              atlas.version == 1 else { return [:] }
        return atlas.artworks
    }()
    static let pages: [ArtworkPage] = {
        guard let url = directory?.appendingPathComponent("content-packs.json"),
              let data = try? Data(contentsOf: url),
              let pages = try? JSONDecoder().decode([ArtworkPage].self, from: data),
              pages.count == 365, Set(pages.map(\.id)).count == pages.count,
              pages.allSatisfy({ $0.contentPackID == $0.id && $0.reviewStatus == "candidate"
                  && !$0.segments.isEmpty && ["horizontal", "vertical"].contains($0.direction)
                  && FileManager.default.fileExists(atPath: directory!.appendingPathComponent($0.filename).path) }) else {
            assertionFailure("DailyArtwork bundle is missing or invalid")
            return []
        }
        return pages
    }()

    private static let pagesByID = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })

    fileprivate static let editorialDetails: [String: ArtworkEditorialRecord] = {
        guard let url = directory?.appendingPathComponent("editorial-details.json"),
              let data = try? Data(contentsOf: url),
              let records = try? JSONDecoder().decode([String: ArtworkEditorialRecord].self, from: data) else {
            assertionFailure("Daily artwork editorial details are missing or invalid")
            return [:]
        }
        return records
    }()

    static let englishEditorial: [String: ArtworkEnglishRecord] = {
        guard let url = directory?.appendingPathComponent("english-editorial.json"),
              let data = try? Data(contentsOf: url),
              let atlas = try? JSONDecoder().decode(ArtworkEnglishAtlas.self, from: data),
              atlas.version == 1, atlas.provenance == "project_editorial", atlas.status == "candidate",
              Set(atlas.records.keys) == Set(pages.map(\.id)),
              atlas.records.values.allSatisfy({ !$0.quote.isEmpty && !$0.title.isEmpty &&
                  $0.sections.allSatisfy { $0.languageTag == "en" && !$0.body.isEmpty } }) else {
            assertionFailure("English editorial translations are missing or invalid")
            return [:]
        }
        return atlas.records
    }()

    static let topicRecords: [String: [QuoteTopic]] = {
        guard let url = directory?.appendingPathComponent("topic-index.json"),
              let data = try? Data(contentsOf: url),
              let atlas = try? JSONDecoder().decode(ArtworkTopicAtlas.self, from: data),
              atlas.version == 1 else {
            return [:]
        }
        return atlas.records
    }()

    private static let pagesByTopic: [QuoteTopic: [ArtworkPage]] = {
        var grouped: [QuoteTopic: [ArtworkPage]] = [:]
        for topic in QuoteTopic.allCases {
            grouped[topic] = []
        }
        for page in pages {
            let assigned = topicRecords[page.id] ?? [.contradiction]
            for topic in assigned {
                grouped[topic, default: []].append(page)
            }
        }
        return grouped
    }()

    private struct SearchCorpus {
        let quoteLower: String
        let titleLower: String
        let fullLower: String
    }

    private static let searchIndex: [String: SearchCorpus] = {
        var result: [String: SearchCorpus] = [:]
        result.reserveCapacity(pages.count)
        for page in pages {
            let zhDetails = editorialDetails[page.id]?.sections.map(\.body).joined(separator: "\n") ?? ""
            let en = englishEditorial[page.id]
            let enDetails = en?.sections.map(\.body).joined(separator: "\n") ?? ""
            let topicsText = (topicRecords[page.id] ?? []).map {
                "\($0.title(locale: Locale(identifier: "zh-Hans"))) \($0.title(locale: Locale(identifier: "en")))"
            }.joined(separator: " ")
            let quoteCombined = "\(page.quote) \(en?.quote ?? "")".lowercased()
            let titleCombined = "\(page.title) \(en?.title ?? "") \(topicsText)".lowercased()
            let fullCombined = "\(quoteCombined)\n\(titleCombined)\n\(zhDetails)\n\(enDetails)".lowercased()
            result[page.id] = SearchCorpus(quoteLower: quoteCombined, titleLower: titleCombined, fullLower: fullCombined)
        }
        return result
    }()

    static func topics(for contentID: String) -> [QuoteTopic] {
        topicRecords[contentID] ?? []
    }

    static func pages(in topic: QuoteTopic) -> [ArtworkPage] {
        pagesByTopic[topic] ?? []
    }

    static func briefSource(for contentID: String, locale: Locale) -> String? {
        if locale.calendarIsChinese {
            guard let body = editorialDetails[contentID]?.sections.first(where: { $0.kind == .originalContext })?.body else {
                return nil
            }
            for rawLine in body.split(separator: "\n") {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.hasPrefix("出自：") {
                    let trimmed = String(line.dropFirst("出自：".count))
                    return locale.calendarChinese(trimmed)
                }
            }
            return nil
        } else {
            guard let body = englishEditorial[contentID]?.sections.first(where: { $0.kind == .originalContext })?.body else {
                return nil
            }
            for rawLine in body.split(separator: "\n") {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.hasPrefix("Source:") {
                    return String(line.dropFirst("Source:".count)).trimmingCharacters(in: .whitespaces)
                }
            }
            return nil
        }
    }

    static func search(_ rawQuery: String) -> [ArtworkPage] {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let normalizedRaw = trimmed.lowercased()
        let normalizedSimplified = trimmed.calendarSimplifiedChinese.lowercased()
        let terms = normalizedSimplified.split(whereSeparator: \.isWhitespace).map(String.init)
        let rawTerms = normalizedRaw.split(whereSeparator: \.isWhitespace).map(String.init)

        var scored: [(page: ArtworkPage, score: Int)] = []
        for page in pages {
            guard let corpus = searchIndex[page.id] else { continue }
            let matchesAll = zip(terms, rawTerms).allSatisfy { simp, raw in
                corpus.fullLower.contains(simp) || corpus.fullLower.contains(raw)
            }
            guard matchesAll else { continue }
            var score = 1
            if corpus.quoteLower.contains(normalizedSimplified) || corpus.quoteLower.contains(normalizedRaw) {
                score += 10
            }
            if corpus.titleLower.contains(normalizedSimplified) || corpus.titleLower.contains(normalizedRaw) {
                score += 5
            }
            scored.append((page, score))
        }
        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.page.id < rhs.page.id
        }.map(\.page)
    }

    static func page(contentID: String) -> ArtworkPage? {
        pagesByID[contentID]
    }

    static func page(for date: CalendarDate) -> ArtworkPage? {
        // The 366th illustration has not been supplied. Keep the dedicated
        // Mock leap-day entry rather than repeating any of the 365 pairs.
        guard let schedule = try? AnnualContentAllocator().schedule(
            year: date.year, contentIDs: pages.map(\.id),
            leapDayContentID: MockDailyContentRepository.leapDayID
        ), let id = schedule[date] else { return nil }
        return page(contentID: id)
    }

}
#endif
