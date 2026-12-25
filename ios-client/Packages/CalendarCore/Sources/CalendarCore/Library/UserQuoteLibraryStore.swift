import Combine
import Foundation

public struct SavedQuoteEntry: Codable, Equatable, Identifiable, Sendable {
    public let contentID: String
    public var isBookmarked: Bool
    public var bookmarkedAt: Date
    public var note: String
    public var noteUpdatedAt: Date?

    public var id: String { contentID }

    public var trimmedNote: String {
        note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var hasNote: Bool {
        !trimmedNote.isEmpty
    }

    public init(
        contentID: String,
        isBookmarked: Bool = true,
        bookmarkedAt: Date = .now,
        note: String = "",
        noteUpdatedAt: Date? = nil
    ) {
        self.contentID = contentID
        self.isBookmarked = isBookmarked
        self.bookmarkedAt = bookmarkedAt
        self.note = note
        self.noteUpdatedAt = noteUpdatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case contentID, isBookmarked, bookmarkedAt, note, noteUpdatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        contentID = try container.decode(String.self, forKey: .contentID)
        isBookmarked = try container.decodeIfPresent(Bool.self, forKey: .isBookmarked) ?? true
        bookmarkedAt = try container.decode(Date.self, forKey: .bookmarkedAt)
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
        noteUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .noteUpdatedAt)
    }
}

public enum BookmarkToggleResult: Equatable, Sendable {
    case added
    case removed
    case requiresFullAccess
}

public enum NoteSaveResult: Equatable, Sendable {
    case saved
    case cleared
    case requiresFullAccess
}

@MainActor
public final class UserQuoteLibraryStore: ObservableObject {
    public static let freeBookmarkLimit = 3
    public static let storageKey = "library.saved-quotes.v1"

    private let defaults: UserDefaults
    private let key: String

    @Published public private(set) var entriesByID: [String: SavedQuoteEntry]

    public init(defaults: UserDefaults = .standard, key: String = UserQuoteLibraryStore.storageKey) {
        self.defaults = defaults
        self.key = key
        self.entriesByID = Self.load(from: defaults, key: key)
    }

    /// Number of currently bookmarked quotes.
    public var bookmarkCount: Int {
        entriesByID.values.filter(\.isBookmarked).count
    }

    /// Total unique quotes occupying shared free quota (bookmarked and/or noted).
    public var savedSlotCount: Int {
        entriesByID.count
    }

    public var noteCount: Int {
        entriesByID.values.filter(\.hasNote).count
    }

    public var orderedEntries: [SavedQuoteEntry] {
        entriesByID.values
            .filter(\.isBookmarked)
            .sorted { lhs, rhs in
                if lhs.bookmarkedAt != rhs.bookmarkedAt {
                    return lhs.bookmarkedAt > rhs.bookmarkedAt
                }
                return lhs.contentID < rhs.contentID
            }
    }

    public var notedEntries: [SavedQuoteEntry] {
        entriesByID.values
            .filter(\.hasNote)
            .sorted { lhs, rhs in
                let leftDate = lhs.noteUpdatedAt ?? lhs.bookmarkedAt
                let rightDate = rhs.noteUpdatedAt ?? rhs.bookmarkedAt
                if leftDate != rightDate { return leftDate > rightDate }
                return lhs.contentID < rhs.contentID
            }
    }

    public func entry(for contentID: String) -> SavedQuoteEntry? {
        entriesByID[contentID]
    }

    public func isBookmarked(_ contentID: String) -> Bool {
        entriesByID[contentID]?.isBookmarked == true
    }

    public func note(for contentID: String) -> String {
        entriesByID[contentID]?.trimmedNote ?? ""
    }

    public func canBookmark(_ contentID: String, hasFullAccess: Bool) -> Bool {
        hasFullAccess || entriesByID[contentID] != nil || entriesByID.count < Self.freeBookmarkLimit
    }

    public func canEditNote(for contentID: String, hasFullAccess: Bool) -> Bool {
        canBookmark(contentID, hasFullAccess: hasFullAccess)
    }

    @discardableResult
    public func toggleBookmark(for contentID: String, hasFullAccess: Bool, now: Date = .now) -> BookmarkToggleResult {
        if var existing = entriesByID[contentID] {
            if existing.isBookmarked {
                if existing.hasNote {
                    existing.isBookmarked = false
                    entriesByID[contentID] = existing
                } else {
                    entriesByID.removeValue(forKey: contentID)
                }
                persist()
                return .removed
            } else {
                existing.isBookmarked = true
                existing.bookmarkedAt = now
                entriesByID[contentID] = existing
                persist()
                return .added
            }
        }
        guard hasFullAccess || entriesByID.count < Self.freeBookmarkLimit else {
            return .requiresFullAccess
        }
        entriesByID[contentID] = SavedQuoteEntry(contentID: contentID, isBookmarked: true, bookmarkedAt: now)
        persist()
        return .added
    }

    @discardableResult
    public func saveNote(_ rawNote: String, for contentID: String, hasFullAccess: Bool, now: Date = .now) -> NoteSaveResult {
        let cleaned = rawNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            if var existing = entriesByID[contentID] {
                if existing.isBookmarked {
                    existing.note = ""
                    existing.noteUpdatedAt = nil
                    entriesByID[contentID] = existing
                } else {
                    entriesByID.removeValue(forKey: contentID)
                }
                persist()
            }
            return .cleared
        }

        if var existing = entriesByID[contentID] {
            existing.note = cleaned
            existing.noteUpdatedAt = now
            entriesByID[contentID] = existing
            persist()
            return .saved
        }

        guard hasFullAccess || entriesByID.count < Self.freeBookmarkLimit else {
            return .requiresFullAccess
        }

        entriesByID[contentID] = SavedQuoteEntry(
            contentID: contentID,
            isBookmarked: true,
            bookmarkedAt: now,
            note: cleaned,
            noteUpdatedAt: now
        )
        persist()
        return .saved
    }

    @discardableResult
    public func deleteNote(for contentID: String) -> NoteSaveResult {
        saveNote("", for: contentID, hasFullAccess: true)
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(Array(entriesByID.values)) else { return }
        defaults.set(data, forKey: key)
    }

    private static func load(from defaults: UserDefaults, key: String) -> [String: SavedQuoteEntry] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let entries = try? decoder.decode([SavedQuoteEntry].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: entries.filter { $0.isBookmarked || $0.hasNote }.map { ($0.contentID, $0) })
    }
}
