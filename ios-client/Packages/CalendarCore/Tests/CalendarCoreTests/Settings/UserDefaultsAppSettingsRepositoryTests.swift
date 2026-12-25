import Foundation
import XCTest
@testable import CalendarCore

final class AppLanguageResolutionTests: XCTestCase {
    func testSystemLanguageUsesPrimaryLanguageAndEnglishFallback() {
        XCTAssertEqual(ContentLanguagePreference.system.resolvedLanguage(preferredLanguages: ["zh-Hant-TW", "en"]), "zh-Hant")
        XCTAssertEqual(ContentLanguagePreference.system.resolvedLanguage(preferredLanguages: ["zh-HK", "en"]), "zh-Hant")
        XCTAssertEqual(ContentLanguagePreference.system.resolvedLanguage(preferredLanguages: ["zh-Hans-CN", "en"]), "zh-Hans")
        XCTAssertEqual(ContentLanguagePreference.system.resolvedLanguage(preferredLanguages: ["en-US", "zh-Hans"]), "en")
        XCTAssertEqual(ContentLanguagePreference.system.resolvedLanguage(preferredLanguages: ["fr-FR", "zh-Hans"]), "en")
        XCTAssertEqual(ContentLanguagePreference.system.resolvedLanguage(preferredLanguages: []), "en")
    }

    func testExplicitLanguageOverridesSystem() {
        XCTAssertEqual(ContentLanguagePreference.chinese.resolvedLanguage(preferredLanguages: ["fr"]), "zh-Hans")
        XCTAssertEqual(ContentLanguagePreference.traditionalChinese.resolvedLanguage(preferredLanguages: ["zh-Hans"]), "zh-Hant")
        XCTAssertEqual(ContentLanguagePreference.english.resolvedLanguage(preferredLanguages: ["zh-Hans"]), "en")
    }

    func testWidgetOnlyGatesQuotesAndDailyArtwork() {
        let preferences = DesktopWidgetDisplayPreferences(
            showsDate: true,
            showsLunarDate: true,
            showsQuote: true,
            followsDailyArtwork: true
        )
        let locked = preferences.resolved(hasFullAccess: false, languageCode: "zh-Hans")
        XCTAssertTrue(locked.showsDate)
        XCTAssertTrue(locked.showsLunarDate)
        XCTAssertFalse(locked.showsQuote)
        XCTAssertFalse(locked.followsDailyArtwork)

        let unlockedChinese = preferences.resolved(hasFullAccess: true, languageCode: "zh-Hant")
        XCTAssertTrue(unlockedChinese.showsDate)
        XCTAssertTrue(unlockedChinese.showsLunarDate)
        XCTAssertTrue(unlockedChinese.showsQuote)
        XCTAssertTrue(unlockedChinese.followsDailyArtwork)

        let unlockedEnglish = preferences.resolved(hasFullAccess: true, languageCode: "en")
        XCTAssertTrue(unlockedEnglish.showsDate)
        XCTAssertFalse(unlockedEnglish.showsLunarDate)
        XCTAssertTrue(unlockedEnglish.showsQuote)
        XCTAssertTrue(unlockedEnglish.followsDailyArtwork)
    }

    func testWidgetDatesIgnoreStoredOptOutAndFollowLanguage() throws {
        let suite = "WidgetDisplayTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        typealias Preferences = DesktopWidgetDisplayPreferences
        defaults.set(false, forKey: Preferences.showsDateKey)
        defaults.set(false, forKey: Preferences.showsLunarDateKey)
        defaults.set(false, forKey: Preferences.showsQuoteKey)
        let saved = Preferences(defaults: defaults)
        for preferences in [Preferences(defaults: nil), saved] {
            for unlocked in [false, true] {
                for language in ["zh-Hans", "zh-Hant", "en"] {
                    let display = preferences.resolved(hasFullAccess: unlocked, languageCode: language)
                    XCTAssertTrue(display.showsDate)
                    XCTAssertEqual(display.showsLunarDate, language != "en")
                    XCTAssertEqual(display.showsQuote, unlocked && preferences.showsQuote)
                    XCTAssertFalse(display.followsDailyArtwork)
                }
            }
        }
        XCTAssertEqual(saved.resolved(hasFullAccess: true, languageCode: "zh-Hans", allowsDateCustomization: true), saved)
    }

    func testPinnedWidgetContentRequiresFullAccess() {
        let preferences = DesktopWidgetDisplayPreferences(
            showsDate: true,
            showsLunarDate: true,
            showsQuote: true,
            followsDailyArtwork: false,
            pinnedContentID: "pack-0018"
        )
        XCTAssertNil(preferences.resolved(hasFullAccess: false, languageCode: "zh-Hans").pinnedContentID)
        XCTAssertEqual(preferences.resolved(hasFullAccess: true, languageCode: "zh-Hans").pinnedContentID, "pack-0018")
        XCTAssertNil(DesktopWidgetDisplayPreferences(pinnedContentID: "   ").pinnedContentID)
    }
}
