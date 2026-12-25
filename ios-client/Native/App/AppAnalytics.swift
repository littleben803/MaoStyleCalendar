import CalendarCore
import Foundation
#if os(iOS)
import StoreKit
#endif
#if os(iOS) && !DEBUG
import FirebaseCore
import FirebaseAnalytics
#endif

/// Coarse product actions and verified StoreKit 2 revenue logging in non-Debug iOS builds.
/// No quote content, dates, or personal identifiers are accepted.
@MainActor
enum AppAnalytics {
    enum Event: String {
        case onboardingStep = "onboarding_step_viewed"
        case onboardingExit = "onboarding_exited"
        case dateLinkOpened = "date_link_opened"
        case dayChanged = "calendar_day_changed"
        case yearPickerOpened = "yearbook_picker_opened"
        case yearChanged = "yearbook_year_changed"
        case monthChanged = "yearbook_month_changed"
        case detailOpened = "quote_detail_opened"

        case librarySegment = "library_segment_changed"
        case topicOpened = "topic_opened"
        case librarySearched = "library_searched"
        case searchSuggestion = "search_suggestion_selected"
        case searchSubmitted = "library_search_submitted"
        case savedFilter = "saved_filter_changed"
        case quoteBookmarked = "quote_bookmarked"
        case quoteRemoved = "quote_bookmark_removed"
        case noteEditorOpened = "quote_note_editor_opened"
        case quoteNoteSaved = "quote_note_saved"
        case noteCleared = "quote_note_cleared"

        case widgetPinned = "widget_page_pinned"
        case widgetUnpinned = "widget_page_unpinned"
        case widgetChanged = "widget_setting_changed"
        case widgetGuide = "widget_guide_opened"
        case iconSelected = "app_icon_selected"
        case appIconChanged = "app_icon_changed"
        case iconFailed = "app_icon_change_failed"
        case legalOpened = "legal_document_opened"
        case reviewRequested = "review_requested"
        case reviewStoreOpenAccepted = "review_store_open_accepted"

        case studioOpened = "daily_card_studio_opened"
        case templateSelected = "daily_card_template_selected"
        case watermarkChanged = "daily_card_watermark_changed"
        case reflectionChanged = "daily_card_reflection_changed"
        case cardExportTapped = "daily_card_export_tapped"
        case cardPrepared = "daily_card_export_prepared"
        case cardFailed = "daily_card_export_failed"
        case dailyCardShared = "daily_card_shared"

        case wallpaperLayout = "wallpaper_layout_changed"
        case wallpaperChanged = "wallpaper_preview_changed"
        case wallpaperTapped = "wallpaper_export_tapped"
        case wallpaperExported = "wallpaper_export_prepared"
        case wallpaperFailed = "wallpaper_export_failed"
        case wallpaperShared = "wallpaper_shared"

        case paywallViewed = "paywall_viewed"
        case paywallClosed = "paywall_closed"
        case productRetry = "full_access_product_retry"
        case purchaseStarted = "full_access_purchase_started"
        case restoreStarted = "full_access_restore_started"
        case purchaseSucceeded = "full_access_purchase_succeeded"
        case purchaseFailed = "full_access_purchase_failed"
        case purchaseCancelled = "full_access_purchase_cancelled"
        case purchasePending = "full_access_purchase_pending"
        case purchaseAlreadyOwned = "full_access_purchase_already_owned"
        case purchaseVerificationFailed = "full_access_purchase_verification_failed"
        case restoreSucceeded = "full_access_restore_succeeded"
        case restoreNotFound = "full_access_restore_not_found"
        case restoreFailed = "full_access_restore_failed"
        case restoreCancelled = "full_access_restore_cancelled"
    }

    enum Source: String {
        case onboarding, today, yearbook, topics, topic, saved, search, wallpaper, settings, paywall
        case todayDetail = "today_detail"
        case dateLink = "date_link"
    }

    enum Entry: String {
        case onboarding, unlock, bookmark, note, pin, icon, year, month, detail
        case dayLimit = "day_limit", dateLink = "date_link"
        case widgetBanner = "widget_banner", dailyArtwork = "daily_artwork", showQuote = "show_quote"
        case topicIntro = "topic_intro", topicRow = "topic_row", topicFooter = "topic_footer"
        case savedQuota = "saved_quota", searchRow = "search_row"
        case preview, export, layout, template, watermark
        case templateAndWatermark = "template_and_watermark"
    }

    enum Option: String {
        case widgets, today, topics, wallpaper, fullAccess = "full_access"
        case skip, free, unlocked, back, all, noted, home, lock, photos, other
        case dailyArtwork = "daily_artwork", showQuote = "show_quote"
        case matches, empty
    }

    struct Card {
        let template: ShareCardTemplate
        let hidesWatermark: Bool

        var entry: Entry {
            if !template.requiresFullAccess { return hidesWatermark ? .watermark : .export }
            return hidesWatermark ? .templateAndWatermark : .template
        }
    }

    // Capture the initiating action. A restore can finish after the originating sheet is gone.
    struct Paywall {
        let scene: FullAccessPaywallScene
        let entry: Entry
        let source: Source
        var topic: QuoteTopic?
        var card: Card?
        var layout: WallpaperLayout?
        var icon: VintageAppIconOption?

        static let onboarding = Self(scene: .onboarding, entry: .onboarding, source: .onboarding)
    }

    static func start() {
        #if os(iOS) && !DEBUG
        if FirebaseApp.app() == nil {
            guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
                  let options = FirebaseOptions(contentsOfFile: path),
                  options.projectID == "maostylecalendar",
                  options.bundleID == Bundle.main.bundleIdentifier else {
                // Missing or mismatched configuration must never break the calendar.
                return
            }
            FirebaseApp.configure(options: options)
        }
        Analytics.setConsent([
            .analyticsStorage: .granted,
            .adStorage: .denied,
            .adUserData: .denied,
            .adPersonalization: .denied
        ])
        Analytics.setAnalyticsCollectionEnabled(true)
        #endif
    }

    private static let buildType = "release"

    static func log(
        _ event: Event, source: Source? = nil, option: Option? = nil, enabled: Bool? = nil, step: Option? = nil,
        topic: QuoteTopic? = nil, card: Card? = nil, layout: WallpaperLayout? = nil,
        icon: VintageAppIconOption? = nil, document: LegalDocument? = nil,
        hasAccess: Bool? = nil, paywall: Paywall? = nil
    ) {
        #if os(iOS) && !DEBUG
        guard FirebaseApp.app() != nil else { return }
        var parameters = ["build_type": buildType]
        parameters["access_state"] = hasAccess.map { $0 ? "unlocked" : "free" }
        if event == .legalOpened { parameters["document"] = document?.rawValue ?? "eula" }
        parameters["scene"] = paywall?.scene.analyticsName
        parameters["entry"] = paywall?.entry.rawValue
        parameters["entry_source"] = (paywall?.source ?? source)?.rawValue
        parameters["step"] = step?.rawValue
        parameters["option"] = option?.rawValue
        parameters["enabled"] = enabled.map { $0 ? "yes" : "no" }
        parameters["topic"] = (paywall?.topic ?? topic)?.rawValue
        parameters["layout"] = (paywall?.layout ?? layout)?.rawValue
        parameters["icon"] = (paywall?.icon ?? icon)?.rawValue
        if let card = paywall?.card ?? card {
            parameters["template"] = card.template.rawValue
            parameters["watermark"] = card.hidesWatermark ? "hidden" : "visible"
        }
        Analytics.logEvent(event.rawValue, parameters: parameters)
        #endif
    }

    static func screen(_ tab: AppTab) {
        #if os(iOS) && !DEBUG
        guard FirebaseApp.app() != nil else { return }
        Analytics.logEvent(AnalyticsEventScreenView, parameters: [
            AnalyticsParameterScreenName: tab.rawValue, "build_type": buildType
        ])
        #endif
    }

    #if os(iOS)
    // Direct purchases and updates share this verified transaction path.
    static func logTransaction(_ transaction: StoreKit.Transaction) {
        #if !DEBUG
        guard transaction.revocationDate == nil, transaction.ownershipType == .purchased,
              transaction.environment == .production, FirebaseApp.app() != nil else { return }
        let key = "analytics.lastReportedLifetimeTransaction"
        let id = String(transaction.id)
        guard UserDefaults.standard.string(forKey: key) != id else { return }
        Analytics.logTransaction(transaction)
        UserDefaults.standard.set(id, forKey: key)
        #endif
    }
    #endif
}
