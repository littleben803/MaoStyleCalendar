import Foundation
import XCTest
@testable import CalendarCore

final class CalendarLocalizationTests: XCTestCase {
    func testChineseVariantsAndEnglishFallback() {
        XCTAssertEqual(Locale(identifier: "zh-Hans").calendarText("语录详解", "Quote Details"), "语录详解")
        XCTAssertEqual(Locale(identifier: "zh_CN").calendarText("语录详解", "Quote Details"), "语录详解")
        XCTAssertEqual(Locale(identifier: "zh-Hant").calendarText("语录详解", "Quote Details"), "語錄詳解")
        XCTAssertEqual(Locale(identifier: "zh-Hant-TW").calendarText("谷雨", "Grain Rain"), "穀雨")
        for code in ["en", "en-GB", "fr", "ja"] {
            XCTAssertEqual(Locale(identifier: code).calendarText("今日", "Today"), "Today")
            XCTAssertEqual(Locale(identifier: code).calendarMonth(11), "Nov")
        }
    }

    func testCivilDateFormattingDoesNotShiftDayOrUseSystemLanguage() throws {
        let date = try CalendarDate(year: 2028, month: 2, day: 29)
        XCTAssertEqual(date.displayDate(locale: Locale(identifier: "en")), "Feb 29, 2028")
        XCTAssertEqual(date.displayDate(locale: Locale(identifier: "en"), template: "EEE"), "Tue")
        XCTAssertEqual(date.displayDate(locale: Locale(identifier: "zh-Hans")), "2028年2月29日")
        XCTAssertEqual(date.displayDate(locale: Locale(identifier: "zh-Hant")), "2028年2月29日")
        XCTAssertEqual(Locale(identifier: "en").calendarMonth(0), "—")
        XCTAssertEqual(Locale(identifier: "en").calendarMonth(13), "—")
    }
    func testEveryMockPackIncludingLeapDayHasEnglishAndChinese() throws {
        for pack in try MockDailyContentRepository().allContent() {
            let english = pack.localizedQuote(locale: Locale(identifier: "en"))
            let chinese = pack.localizedQuote(locale: Locale(identifier: "zh-Hans"))
            let traditional = pack.localizedQuote(locale: Locale(identifier: "zh-Hant"))
            XCTAssertTrue(english.hasPrefix("Mock quote "))
            XCTAssertTrue(chinese.contains("待审核"))
            XCTAssertTrue(traditional.contains("待審核"))
            XCTAssertEqual(pack.reviewStatus, .candidate)
            XCTAssertEqual(pack.localizedEditorialSections(locale: Locale(identifier: "en")).count, 2)
            XCTAssertTrue(pack.localizedEditorialSections(locale: Locale(identifier: "en")).allSatisfy { $0.languageTag == "en" })
            XCTAssertTrue(pack.localizedEditorialSections(locale: Locale(identifier: "zh-Hant")).allSatisfy { $0.languageTag == "zh-Hant" })
            XCTAssertEqual(pack.localizedQuote(locale: Locale(identifier: "fr")), english)
        }
    }

}
