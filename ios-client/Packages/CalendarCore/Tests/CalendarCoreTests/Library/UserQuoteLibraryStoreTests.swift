import Foundation
import XCTest
@testable import CalendarCore

final class UserQuoteLibraryStoreTests: XCTestCase {
    private func makeIsolatedDefaults() throws -> (suite: String, defaults: UserDefaults) {
        let suite = "UserQuoteLibraryStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return (suite, defaults)
    }

    @MainActor
    func testFreeBookmarkLimitGatesFourthBookmarkAndAllowsNotesOnFreeThree() throws {
        let (suite, defaults) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UserQuoteLibraryStore(defaults: defaults)
        XCTAssertEqual(store.toggleBookmark(for: "pack-0001", hasFullAccess: false), .added)
        XCTAssertEqual(store.toggleBookmark(for: "pack-0002", hasFullAccess: false), .added)
        XCTAssertEqual(store.toggleBookmark(for: "pack-0003", hasFullAccess: false), .added)
        XCTAssertEqual(store.bookmarkCount, 3)

        // Fourth bookmark requires Full Access.
        XCTAssertEqual(store.toggleBookmark(for: "pack-0004", hasFullAccess: false), .requiresFullAccess)
        XCTAssertFalse(store.isBookmarked("pack-0004"))
        XCTAssertFalse(store.canEditNote(for: "pack-0004", hasFullAccess: false))
        XCTAssertEqual(store.saveNote("第4条笔记", for: "pack-0004", hasFullAccess: false), .requiresFullAccess)

        // Notes on any of the 3 free bookmarks are allowed.
        XCTAssertTrue(store.canEditNote(for: "pack-0002", hasFullAccess: false))
        XCTAssertEqual(store.saveNote("实事求是，从一线出发。", for: "pack-0002", hasFullAccess: false), .saved)
        XCTAssertEqual(store.note(for: "pack-0002"), "实事求是，从一线出发。")
        XCTAssertEqual(store.noteCount, 1)

        // Removing a bookmark frees a slot.
        XCTAssertEqual(store.toggleBookmark(for: "pack-0001", hasFullAccess: false), .removed)
        XCTAssertEqual(store.bookmarkCount, 2)
        XCTAssertEqual(store.toggleBookmark(for: "pack-0004", hasFullAccess: false), .added)
    }

    @MainActor
    func testSavingNoteOnUnbookmarkedItemAutoBookmarksWhenWithinLimit() throws {
        let (suite, defaults) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UserQuoteLibraryStore(defaults: defaults)
        XCTAssertEqual(store.saveNote("保持战略定力。", for: "pack-0010", hasFullAccess: false), .saved)
        XCTAssertTrue(store.isBookmarked("pack-0010"))
        XCTAssertEqual(store.note(for: "pack-0010"), "保持战略定力。")

        // Clearing the note keeps the bookmark intact.
        XCTAssertEqual(store.saveNote("   \n ", for: "pack-0010", hasFullAccess: false), .cleared)
        XCTAssertTrue(store.isBookmarked("pack-0010"))
        XCTAssertEqual(store.note(for: "pack-0010"), "")
    }

    @MainActor
    func testUnbookmarkingPreservesNoteAndDeletingNoteFreesSlot() throws {
        let (suite, defaults) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UserQuoteLibraryStore(defaults: defaults)
        XCTAssertEqual(store.saveNote("没有调查就没有发言权。", for: "pack-0020", hasFullAccess: false), .saved)
        XCTAssertTrue(store.isBookmarked("pack-0020"))
        XCTAssertEqual(store.bookmarkCount, 1)
        XCTAssertEqual(store.savedSlotCount, 1)

        // Removing bookmark preserves the note and keeps the shared slot occupied.
        XCTAssertEqual(store.toggleBookmark(for: "pack-0020", hasFullAccess: false), .removed)
        XCTAssertFalse(store.isBookmarked("pack-0020"))
        XCTAssertEqual(store.bookmarkCount, 0)
        XCTAssertEqual(store.noteCount, 1)
        XCTAssertEqual(store.savedSlotCount, 1)
        XCTAssertEqual(store.note(for: "pack-0020"), "没有调查就没有发言权。")
        XCTAssertEqual(store.notedEntries.map(\.contentID), ["pack-0020"])
        XCTAssertTrue(store.orderedEntries.isEmpty)

        // Re-bookmarking the noted quote works without consuming an extra slot.
        XCTAssertEqual(store.toggleBookmark(for: "pack-0020", hasFullAccess: false), .added)
        XCTAssertTrue(store.isBookmarked("pack-0020"))
        XCTAssertEqual(store.savedSlotCount, 1)

        // Unbookmark again, then delete the note -> entry is fully cleaned up and frees the slot.
        XCTAssertEqual(store.toggleBookmark(for: "pack-0020", hasFullAccess: false), .removed)
        XCTAssertEqual(store.deleteNote(for: "pack-0020"), .cleared)
        XCTAssertEqual(store.noteCount, 0)
        XCTAssertEqual(store.savedSlotCount, 0)
        XCTAssertNil(store.entry(for: "pack-0020"))
    }

    @MainActor
    func testLegacyPersistedEntriesDecodeAsBookmarked() throws {
        let (suite, defaults) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let legacyJSON = """
        [{"contentID":"pack-0009","bookmarkedAt":"2026-12-20T00:00:00Z","note":"旧版笔记","noteUpdatedAt":"2026-12-20T00:00:00Z"}]
        """
        defaults.set(Data(legacyJSON.utf8), forKey: UserQuoteLibraryStore.storageKey)

        let store = UserQuoteLibraryStore(defaults: defaults)
        XCTAssertTrue(store.isBookmarked("pack-0009"))
        XCTAssertEqual(store.note(for: "pack-0009"), "旧版笔记")
    }

    @MainActor
    func testFullAccessAllowsUnlimitedBookmarksAndPersistsAcrossReload() throws {
        let (suite, defaults) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UserQuoteLibraryStore(defaults: defaults)
        for index in 1...6 {
            XCTAssertEqual(store.toggleBookmark(for: "pack-000\(index)", hasFullAccess: true), .added)
        }
        XCTAssertEqual(store.saveNote("复盘每一次关键决策。", for: "pack-0006", hasFullAccess: true), .saved)
        XCTAssertEqual(store.bookmarkCount, 6)

        let reloaded = UserQuoteLibraryStore(defaults: defaults)
        XCTAssertEqual(reloaded.bookmarkCount, 6)
        XCTAssertEqual(reloaded.note(for: "pack-0006"), "复盘每一次关键决策。")
        XCTAssertEqual(reloaded.notedEntries.map(\.contentID), ["pack-0006"])
    }

    func testQuoteTopicLocalizationCoversSimplifiedTraditionalAndEnglish() {
        let simplified = Locale(identifier: "zh-Hans")
        let traditional = Locale(identifier: "zh-Hant")
        let english = Locale(identifier: "en")

        XCTAssertEqual(QuoteTopic.investigation.title(locale: simplified), "调查研究")
        XCTAssertEqual(QuoteTopic.investigation.title(locale: traditional), "調查研究")
        XCTAssertEqual(QuoteTopic.investigation.title(locale: english), "Investigation & Reality")
        XCTAssertEqual(QuoteTopic.allCases.count, 6)
    }
}
