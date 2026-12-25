import CalendarCore
import SwiftUI
#if os(iOS)
import ImageIO
import StoreKit
import UIKit
#endif

struct LibraryQuoteItem: Identifiable, Hashable {
    let id: String
    let quote: String
    let title: String
    let source: String?
    let topics: [QuoteTopic]
    let content: DailyContentPack

    static func == (lhs: LibraryQuoteItem, rhs: LibraryQuoteItem) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

private enum LibraryCatalogBridge {
    static func count(in topic: QuoteTopic) -> Int {
        #if os(iOS)
        return DailyArtworkCatalog.pages(in: topic).count
        #else
        return items(in: topic, locale: Locale(identifier: "zh-Hans")).count
        #endif
    }

    static func items(in topic: QuoteTopic, locale: Locale) -> [LibraryQuoteItem] {
        #if os(iOS)
        return DailyArtworkCatalog.pages(in: topic).map { makeItem(from: $0, locale: locale) }
        #else
        let all = (try? MockDailyContentRepository().allContent()) ?? []
        let topics = QuoteTopic.allCases
        let index = topics.firstIndex(of: topic) ?? 0
        return all.enumerated()
            .filter { $0.offset % topics.count == index }
            .map { makeMockItem(from: $0.element, topic: topic, locale: locale) }
        #endif
    }

    static func item(contentID: String, locale: Locale) -> LibraryQuoteItem? {
        #if os(iOS)
        guard let page = DailyArtworkCatalog.page(contentID: contentID) else { return nil }
        return makeItem(from: page, locale: locale)
        #else
        guard let pack = try? MockDailyContentRepository().content(id: contentID) else { return nil }
        return makeMockItem(from: pack, topic: .contradiction, locale: locale)
        #endif
    }

    static func search(_ query: String, locale: Locale) -> [LibraryQuoteItem] {
        #if os(iOS)
        return DailyArtworkCatalog.search(query).map { makeItem(from: $0, locale: locale) }
        #else
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let simplified = trimmed.calendarSimplifiedChinese.lowercased()
        let raw = trimmed.lowercased()
        let all = (try? MockDailyContentRepository().allContent()) ?? []
        return all.compactMap { pack in
            let text = pack.localizedQuote(locale: locale).lowercased()
            guard text.contains(simplified) || text.contains(raw) else { return nil }
            return makeMockItem(from: pack, topic: .contradiction, locale: locale)
        }
        #endif
    }

    #if os(iOS)
    private static func makeItem(from page: ArtworkPage, locale: Locale) -> LibraryQuoteItem {
        LibraryQuoteItem(
            id: page.id,
            quote: page.localizedQuote(locale: locale),
            title: page.localizedTitle(locale: locale),
            source: DailyArtworkCatalog.briefSource(for: page.id, locale: locale),
            topics: DailyArtworkCatalog.topics(for: page.id),
            content: page.content
        )
    }
    #else
    private static func makeMockItem(from pack: DailyContentPack, topic: QuoteTopic, locale: Locale) -> LibraryQuoteItem {
        LibraryQuoteItem(
            id: pack.id,
            quote: pack.localizedQuote(locale: locale),
            title: pack.id,
            source: nil,
            topics: [topic],
            content: pack
        )
    }
    #endif
}

struct TopicsAndSavedView: View {
    var detailLayout: QuoteDetailOverlay.Layout = .standard

    private enum Segment: Hashable {
        case topics
        case saved
    }

    private enum SavedFilter: Hashable {
        case all
        case noted
    }

    @Environment(\.locale) private var locale
    #if os(iOS)
    @Environment(\.requestReview) private var requestReview
    @State private var reviewTrigger = 0
    #endif
    @EnvironmentObject private var settings: AppSettingsLibrary
    @EnvironmentObject private var quoteLibrary: UserQuoteLibraryStore

    @State private var segment: Segment = .topics
    @State private var savedFilter: SavedFilter = .all
    @State private var searchQuery = ""
    @FocusState private var searchFocused: Bool
    @State private var selectedDetailItem: LibraryQuoteItem?
    @State private var showsPaywall = false
    @State private var paywallContext = AppAnalytics.Paywall(scene: .topicLibrary, entry: .topicIntro, source: .topics)
    @State private var detailSource: AppAnalytics.Source = .topic
    @State private var pendingUnlockItem: LibraryQuoteItem?

    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var searchResults: [LibraryQuoteItem] {
        guard isSearching else { return [] }
        return LibraryCatalogBridge.search(searchQuery, locale: locale)
    }

    private var savedItems: [LibraryQuoteItem] {
        let entries = savedFilter == .noted ? quoteLibrary.notedEntries : quoteLibrary.orderedEntries
        return entries.compactMap { LibraryCatalogBridge.item(contentID: $0.contentID, locale: locale) }
    }

    private var suggestedKeywords: [String] {
        if locale.calendarIsChinese {
            return ["主要矛盾", "持久战", "调查研究", "实事求是", "星星之火", "团结"].map { locale.calendarChinese($0) }
        }
        return ["contradiction", "investigation", "practice", "unity", "patience", "spark"]
    }

    var body: some View {
        ZStack {
            NavigationStack {
                VStack(spacing: 0) {
                    ScreenTitle(title: locale.calendarText("锦囊", "Topics"))
                        .padding(.bottom, 10)
                        .contentShape(Rectangle())
                        .onTapGesture { searchFocused = false }
                    searchBar
                    VStack(spacing: 0) {
                        if isSearching {
                            searchResultsList.padding(.top, 14)
                        } else {
                            segmentPicker
                            GeometryReader { viewport in
                                ScrollView {
                                    if segment == .topics {
                                        topicIndex(height: viewport.size.height)
                                    } else {
                                        savedSection
                                    }
                                }
                                .scrollIndicators(.hidden)
                                .id(segment)
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
                    #if os(iOS)
                    .scrollDismissesKeyboard(.immediately)
                    #endif
                }
                .background(CalendarPalette.appBackground.ignoresSafeArea())
                #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
                #endif
                .navigationDestination(for: QuoteTopic.self) { topic in
                    TopicDetailListView(
                        topic: topic,
                        onOpenDetail: { item in openDetail(item, source: .topic, topic: topic) },
                        onRequestPaywall: { item in
                            pendingUnlockItem = item
                            paywallContext = .init(scene: .topicLibrary, entry: item == nil ? .topicFooter : .topicRow,
                                                   source: .topic, topic: topic)
                            showsPaywall = true
                        }
                    )
                }
            }
            .tint(CalendarPalette.vermilion)

            if let selectedDetailItem {
                QuoteDetailOverlay(content: selectedDetailItem.content, layout: detailLayout, source: detailSource) {
                    self.selectedDetailItem = nil
                    #if os(iOS)
                    reviewTrigger += 1
                    #endif
                }
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: selectedDetailItem?.id)
        .onChange(of: segment) { _, value in
            AppAnalytics.log(.librarySegment, source: value == .saved ? .saved : .topics)
        }
        .onChange(of: savedFilter) { _, value in
            AppAnalytics.log(.savedFilter, source: .saved, option: value == .noted ? .noted : .all)
        }
        .onChange(of: searchQuery) { oldValue, newValue in
            let wasEmpty = oldValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let isNowNonEmpty = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if wasEmpty && isNowNonEmpty {
                AppAnalytics.log(.librarySearched, source: segment == .saved ? .saved : .topics)
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showsPaywall, onDismiss: finishPaywall) {
            NavigationStack { paywall }
        }
        .task(id: reviewTrigger) {
            guard reviewTrigger > 0,
                  selectedDetailItem == nil,
                  !showsPaywall,
                  UIDevice.current.userInterfaceIdiom == .phone else { return }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, selectedDetailItem == nil, !showsPaywall else { return }
            if CalendarReviewPolicy.claimIfEligible() {
                AppAnalytics.log(.reviewRequested, source: .topics)
                requestReview()
            }
        }
        #else
        .sheet(isPresented: $showsPaywall, onDismiss: finishPaywall) {
            NavigationStack { paywall }
        }
        #endif
    }

    private var paywall: some View {
        #if DEBUG
        V2LifetimePaywallView(context: paywallContext, onMockPurchase: {
            settings.mockIAP = true
            finishPaywall()
        })
        #else
        V2LifetimePaywallView(context: paywallContext)
        #endif
    }

    private func openDetail(_ item: LibraryQuoteItem, source: AppAnalytics.Source, topic: QuoteTopic? = nil) {
        detailSource = source
        selectedDetailItem = item
        AppAnalytics.log(.detailOpened, source: source, topic: topic)
    }

    private func finishPaywall() {
        let item = pendingUnlockItem
        pendingUnlockItem = nil
        if settings.hasFullAccess, let item {
            openDetail(item, source: paywallContext.source, topic: paywallContext.topic)
        } else {
            #if os(iOS)
            if CalendarReviewPolicy.hasPendingDelightMoment {
                reviewTrigger += 1
            }
            #endif
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(CalendarPalette.secondaryInk.opacity(0.75))
            TextField(
                locale.calendarText("搜索语录、出处或关键词", "Search quotes, sources, or keywords"),
                text: $searchQuery
            )
            .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: 15))
            .foregroundStyle(CalendarPalette.ink)
            .textFieldStyle(.plain)
            .focused($searchFocused)
            .onSubmit {
                searchFocused = false
                if isSearching {
                    AppAnalytics.log(.searchSubmitted, source: .search, option: searchResults.isEmpty ? .empty : .matches)
                }
            }
            #if os(iOS)
            .submitLabel(.search)
            #endif
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(CalendarPalette.secondaryInk.opacity(0.55))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(locale.calendarText("清空搜索", "Clear search"))
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
        .background(CalendarPalette.paper.opacity(0.52), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(CalendarPalette.paperEdge.opacity(0.65), lineWidth: 0.9))
        .padding(.horizontal, 18)
    }

    private var segmentPicker: some View {
        HStack(spacing: 0) {
            segmentButton(.topics, title: locale.calendarText("专题锦囊", "Topics"))
            Divider().frame(height: 20)
            segmentButton(.saved, title: locale.calendarText("我的收藏", "Saved"))
        }
        .overlay(alignment: .bottom) { LibraryRule() }
        .padding(.horizontal, 16)
    }

    private func segmentButton(_ value: Segment, title: String) -> some View {
        let selected = segment == value
        return Button {
            segment = value
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                if value == .saved && quoteLibrary.bookmarkCount > 0 {
                    Text(String(quoteLibrary.bookmarkCount))
                }
            }
            .font(CalendarTypography.font(.chineseTitle, size: 18))
            .foregroundStyle(CalendarPalette.ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .overlay(alignment: .bottom) {
                if selected { Capsule().fill(CalendarPalette.vermilion).frame(width: 64, height: 2.5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func topicIndex(height: CGFloat) -> some View {
        let count = CGFloat(QuoteTopic.allCases.count)
        let intro: CGFloat = settings.hasFullAccess ? 14 : 48
        let row = min(110, max(72, (height - intro - (count - 1) * 9 - 10) / count))
        return VStack(spacing: 0) {
            if !settings.hasFullAccess {
                Button {
                    pendingUnlockItem = nil
                    paywallContext = .init(scene: .topicLibrary, entry: .topicIntro, source: .topics)
                    showsPaywall = true
                } label: {
                    HStack(spacing: 8) {
                        Text(locale.calendarText("共 365 篇 · 每个专题可试读 \(QuoteTopic.freePreviewCount) 篇",
                                                 "365 readings · \(QuoteTopic.freePreviewCount) free per topic"))
                            .font(.subheadline)
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .foregroundStyle(CalendarPalette.secondaryInk)
                    .frame(maxWidth: .infinity, minHeight: intro)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            VStack(spacing: 9) {
                ForEach(QuoteTopic.allCases) { topic in
                    NavigationLink(value: topic) {
                        TopicCard(topic: topic, count: LibraryCatalogBridge.count(in: topic), height: row)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, settings.hasFullAccess ? intro : 0)
        }
        .padding(.bottom, 10)
    }

    private var savedSection: some View {
        let items = savedItems
        return VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    savedCount.fixedSize()
                    Spacer(minLength: 4)
                    savedFilters.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) { savedCount; savedFilters }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 62)
            LibraryRule()
            if items.isEmpty {
                emptySavedState.padding(.top, 20)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        LibraryQuoteRow(item: item, entry: quoteLibrary.entry(for: item.id), style: .saved) {
                            openDetail(item, source: .saved)
                        }
                    }
                }
            }
        }
        .padding(.bottom, 18)
    }

    private var savedCount: some View {
        HStack(spacing: 5) {
            if settings.hasFullAccess {
                Text(locale.calendarText("已收藏 \(quoteLibrary.bookmarkCount) 篇 · \(quoteLibrary.noteCount) 条批注",
                                         "\(quoteLibrary.bookmarkCount) saved · \(quoteLibrary.noteCount) notes"))
            } else {
                Text(locale.calendarText("免费 \(quoteLibrary.savedSlotCount) / \(UserQuoteLibraryStore.freeBookmarkLimit) 篇 ·",
                                         "Free \(quoteLibrary.savedSlotCount)/\(UserQuoteLibraryStore.freeBookmarkLimit) ·"))
                Button(locale.calendarText("解锁无限", "Unlock unlimited")) {
                    pendingUnlockItem = nil
                    paywallContext = .init(scene: .bookmarkLimit, entry: .savedQuota, source: .saved)
                    showsPaywall = true
                }
                .buttonStyle(.plain)
                .foregroundStyle(CalendarPalette.vermilion)
            }
        }
        .font(.subheadline)
        .foregroundStyle(CalendarPalette.secondaryInk)
    }

    @ViewBuilder private var savedFilters: some View {
        if quoteLibrary.bookmarkCount > 0 || quoteLibrary.noteCount > 0 || savedFilter == .noted {
            HStack(spacing: 6) {
                filterChip(locale.calendarText("全部", "All"), value: .all)
                filterChip(locale.calendarText("含批注", "Noted"), value: .noted)
            }
        }
    }

    private func filterChip(_ title: String, value: SavedFilter) -> some View {
        let selected = savedFilter == value
        return Button {
            savedFilter = value
        } label: {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(selected ? .white : CalendarPalette.ink)
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(selected ? CalendarPalette.vermilion : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? .clear : CalendarPalette.paperEdge, lineWidth: 0.7))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var emptySavedState: some View {
        VStack(spacing: 14) {
            Image(systemName: savedFilter == .noted ? "pencil.and.outline" : "bookmark")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(CalendarPalette.vermilion.opacity(0.75))
            Text(savedFilter == .noted
                 ? locale.calendarText("还没有写下感悟批注", "No reflections yet")
                 : locale.calendarText("还没有收藏语录", "No saved quotes yet"))
                .font(CalendarTypography.font(.chineseTitle, size: 18))
                .foregroundStyle(CalendarPalette.ink)
            Text(savedFilter == .noted
                 ? locale.calendarText("打开任意一篇「语录详解」，在底部即可随手记下你的工作与人生心得。", "Open any Quote Details card and jot down your thoughts at the bottom.")
                 : locale.calendarText("在「今日」轻点书签，或在「语录详解」轻点「收藏」，把喜欢的语录收进锦囊。", "Tap the bookmark on Today or Save in Quote Details to add a quote here."))
                .font(CalendarTypography.font(.chineseBody, size: 13.5))
                .foregroundStyle(CalendarPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 12)
            if savedFilter == .all {
                Button {
                    segment = .topics
                } label: {
                    Text(locale.calendarText("去逛专题锦囊", "Explore Topics"))
                        .font(CalendarTypography.font(.chineseTitle, size: 15))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(CalendarPalette.vermilion, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .padding(.horizontal, 20)
        .background(CalendarPalette.paper.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(CalendarPalette.paperEdge.opacity(0.55), lineWidth: 0.8))
    }

    private var searchResultsList: some View {
        let results = searchResults
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(locale.calendarText("找到 \(results.count) 篇相关语录", "\(results.count) matching quotes"))
                        .font(CalendarTypography.font(.chineseBody, size: 13))
                        .foregroundStyle(CalendarPalette.secondaryInk)
                    Spacer()
                    if !settings.hasFullAccess && results.count > QuoteTopic.freePreviewCount {
                        Text(locale.calendarText("免费可看前 \(QuoteTopic.freePreviewCount) 条", "First \(QuoteTopic.freePreviewCount) free"))
                            .font(CalendarTypography.font(.chineseBody, size: 12))
                            .foregroundStyle(CalendarPalette.vermilion)
                    }
                }

                if results.isEmpty {
                    VStack(spacing: 14) {
                        Text(locale.calendarText("未找到匹配的语录，试试这些关键词：", "No matches found. Try these keywords:"))
                            .font(CalendarTypography.font(.chineseBody, size: 14))
                            .foregroundStyle(CalendarPalette.secondaryInk)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                            ForEach(suggestedKeywords, id: \.self) { keyword in
                                Button {
                                    AppAnalytics.log(.searchSuggestion, source: .search)
                                    searchQuery = keyword
                                } label: {
                                    Text(keyword)
                                        .font(CalendarTypography.font(.chineseBody, size: 13))
                                        .foregroundStyle(CalendarPalette.vermilion)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .frame(maxWidth: .infinity)
                                        .background(CalendarPalette.vermilion.opacity(0.08), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .background(CalendarPalette.paper.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                            let locked = !settings.hasFullAccess && index >= QuoteTopic.freePreviewCount
                            LibraryQuoteRow(
                                item: item,
                                entry: quoteLibrary.entry(for: item.id),
                                style: .search, isLocked: locked
                            ) {
                                if detailLayout == .phone { searchFocused = false }
                                if locked {
                                    pendingUnlockItem = item
                                    paywallContext = .init(scene: .searchLimit, entry: .searchRow, source: .search)
                                    showsPaywall = true
                                } else {
                                    openDetail(item, source: .search)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 28)
        }
        .safeAreaPadding(.horizontal, 16)
        .scrollIndicators(.hidden)
    }
}

private struct LibraryRule: View {
    var body: some View {
        Rectangle().fill(CalendarPalette.paperEdge.opacity(0.76)).frame(height: 0.65)
    }
}

extension QuoteTopic {
    var stock: Color {
        switch self {
        case .contradiction, .teamwork: Color(red: 0.987, green: 0.898, blue: 0.837)
        case .protracted, .reflection: Color(red: 0.921, green: 0.913, blue: 0.838)
        case .investigation, .independence: Color(red: 0.894, green: 0.91, blue: 0.924)
        }
    }
}

struct TopicPrint: View {
    let topic: QuoteTopic

    var body: some View {
        #if os(iOS)
        Image(decorative: "Topic-" + topic.rawValue)
            .resizable()
            .scaledToFit()
            .blendMode(.multiply)
        #else
        Image(systemName: topic.systemImage).font(.largeTitle).foregroundStyle(CalendarPalette.vermilion)
        #endif
    }
}

private struct TopicCard: View {
    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 23
    let topic: QuoteTopic
    let count: Int
    let height: CGFloat

    var body: some View {
        let artFraction: CGFloat = locale.calendarIsChinese ? 0.49 : 0.39
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                let title = Text(topic.title(locale: locale))
                    .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseTitle : .englishTitle,
                                                 size: locale.calendarIsChinese ? titleSize : titleSize * 0.75))
                let number = Text(locale.calendarText("\(count) 篇", "\(count)"))
                    .font(.subheadline)
                    .foregroundStyle(CalendarPalette.secondaryInk)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title.minimumScaleFactor(0.85)
                    number.fixedSize()
                }
                Text(topic.subtitle(locale: locale))
                    .font(locale.calendarIsChinese ? .subheadline : .footnote)
                    .foregroundStyle(CalendarPalette.secondaryInk)
            }
            .foregroundStyle(CalendarPalette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
            .padding(.leading, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.containerRelativeFrame(.horizontal) { width, _ in width * (artFraction - 0.03) }
        }
        .frame(minHeight: height)
        .background(alignment: .bottomTrailing) {
            GeometryReader { proxy in
                TopicPrint(topic: topic)
                    .frame(width: proxy.size.width * artFraction, height: proxy.size.height, alignment: .bottomTrailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .background {
            Image(decorative: "CalendarPaperIvoryCandidate")
                .resizable()
                .opacity(0.46)
                .blendMode(.multiply)
                .allowsHitTesting(false)
        }
        .background(topic.stock)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct TopicDetailListView: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var settings: AppSettingsLibrary
    @EnvironmentObject private var quoteLibrary: UserQuoteLibraryStore

    let topic: QuoteTopic
    let onOpenDetail: (LibraryQuoteItem) -> Void
    let onRequestPaywall: (LibraryQuoteItem?) -> Void
    @State private var recordedOpen = false

    var body: some View {
        let items = LibraryCatalogBridge.items(in: topic, locale: locale)
        let remaining = items.count - QuoteTopic.freePreviewCount
        ScrollView {
            VStack(spacing: 0) {
                header(count: items.count)
                LibraryRule()
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let locked = !settings.hasFullAccess && index >= QuoteTopic.freePreviewCount
                        LibraryQuoteRow(
                            item: item,
                            entry: quoteLibrary.entry(for: item.id),
                            style: .topic,
                            isLocked: locked
                        ) {
                            if locked { onRequestPaywall(item) } else { onOpenDetail(item) }
                        }
                    }
                }
            }
        }
        .safeAreaPadding(.horizontal, 16)
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !settings.hasFullAccess && remaining > 0 {
                Button { onRequestPaywall(nil) } label: {
                    Label(locale.calendarText("永久解锁其余 \(remaining) 篇", "Unlock \(remaining) more readings"),
                          systemImage: "lock.fill")
                        .font(.headline)
                        .foregroundStyle(CalendarPalette.vermilion)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(CalendarPalette.appBackground)
                .overlay(alignment: .top) { LibraryRule().padding(.horizontal, 16) }
            }
        }
        .background(CalendarPalette.appBackground.ignoresSafeArea())
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
        .onAppear {
            guard !recordedOpen else { return }
            recordedOpen = true
            AppAnalytics.log(.topicOpened, source: .topics, topic: topic)
        }
    }

    private func header(count: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(topic.title(locale: locale))
                .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseTitle : .englishTitle, size: 28))
                .foregroundStyle(CalendarPalette.ink)
                .accessibilityAddTraits(.isHeader)
            Text(topic.subtitle(locale: locale) + locale.calendarText("，\(count) 篇", " · \(count)"))
                .font(.subheadline)
                .foregroundStyle(CalendarPalette.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 160)
        .padding(.vertical, 15)
        .frame(minHeight: 88)
        .background(alignment: .trailing) {
            GeometryReader { proxy in
                TopicPrint(topic: topic)
                    .frame(width: proxy.size.width * 0.53)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.trailing, -16)
                    .offset(x: 8, y: -12)
            }
        }
    }
}

private struct LibraryQuoteRow: View {
    enum Style { case topic, saved, search }

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicType
    @EnvironmentObject private var settings: AppSettingsLibrary
    @ScaledMetric(relativeTo: .headline) private var quoteSize: CGFloat = 16
    let item: LibraryQuoteItem
    let entry: SavedQuoteEntry?
    let style: Style
    var isLocked = false
    let action: () -> Void

    private func shortSource(_ source: String) -> String {
        guard locale.calendarIsChinese, source.hasPrefix(locale.calendarChinese("毛泽东《")),
              let start = source.firstIndex(of: "《"), let end = source.lastIndex(of: "》") else { return source }
        return String(source[start...end])
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    artwork
                    VStack(alignment: .leading, spacing: 7) {
                        if !showsArtwork {
                            HStack(spacing: 6) {
                                bookmark
                                accessBadge
                            }
                        }
                        Text(item.quote)
                            .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseQuote : .englishQuote,
                                                           size: quoteSize))
                            .foregroundStyle(CalendarPalette.ink)
                            .lineSpacing(2)
                            .lineLimit(4)
                        if let source = item.source, !source.isEmpty {
                            Text(shortSource(source))
                                .accessibilityLabel(source)
                                .font(.footnote)
                                .foregroundStyle(CalendarPalette.secondaryInk.opacity(0.9))
                                .lineSpacing(2)
                                .lineLimit(3)
                        }
                        if style != .topic, let primary = item.topics.first {
                            Text(primary.title(locale: locale))
                                .font(.caption)
                                .foregroundStyle(CalendarPalette.secondaryInk)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .fixedSize(horizontal: false, vertical: true)
                if !isLocked, let note = entry?.trimmedNote, !note.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Label(locale.calendarText("我的批注", "My note"), systemImage: "pencil")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(CalendarPalette.vermilion)
                        Text(note)
                            .font(.body)
                            .foregroundStyle(CalendarPalette.ink)
                            .lineLimit(3)
                            .lineSpacing(5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 6)
                            .overlay(alignment: .bottom) { LibraryRule() }
                    }
                    .padding(14)
                    .background(Color(red: 0.973, green: 0.921, blue: 0.84),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(.vertical, 18)
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { LibraryRule() }
    }

    private var lockIcon: some View {
        Image(systemName: "lock.fill")
            .font(.subheadline)
            .foregroundStyle(CalendarPalette.vermilion)
            .accessibilityLabel(locale.calendarText("已锁定", "Locked"))
    }

    @ViewBuilder private var accessBadge: some View {
        if style != .saved {
            if isLocked {
                lockIcon
                    .padding(5)
                    .background(CalendarPalette.paper.opacity(0.94), in: Circle())
            } else if !settings.hasFullAccess {
                Text(locale.calendarText("试读", "Preview"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(CalendarPalette.vermilion, in: RoundedRectangle(cornerRadius: 3))
            }
        }
    }

    @ViewBuilder private var bookmark: some View {
        if entry?.isBookmarked == true && !isLocked {
            Image(systemName: "bookmark.fill")
                .font(.headline)
                .foregroundStyle(CalendarPalette.vermilion)
                .accessibilityLabel(locale.calendarText("已收藏", "Saved"))
        }
    }

    private var showsArtwork: Bool {
        #if os(iOS)
        !dynamicType.isAccessibilitySize && DailyArtworkCatalog.page(contentID: item.id) != nil
        #else
        false
        #endif
    }

    @ViewBuilder private var artwork: some View {
        #if os(iOS)
        if showsArtwork, let page = DailyArtworkCatalog.page(contentID: item.id) {
            LibraryArtworkThumbnail(page: page, preferredAspect: 0.96)
                .containerRelativeFrame(.horizontal) { width, _ in
                    min(162, width * 0.33)
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .blendMode(.multiply)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .overlay(alignment: .topLeading) {
                    bookmark
                        .shadow(color: .white.opacity(0.85), radius: 1.5)
                        .padding(6)
                }
                .overlay(alignment: entry != nil && !isLocked ? .topTrailing : .topLeading) {
                    accessBadge.padding(6)
                }
        }
        #endif
    }
}

#if os(iOS)
private struct LibraryArtworkThumbnail: View {
    let page: ArtworkPage
    let preferredAspect: CGFloat
    @State private var image: UIImage?

    var body: some View {
        let framing = coverFraming()
        Color.clear.aspectRatio(framing.aspect, contentMode: .fit)
        .overlay(alignment: .top) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                CalendarPalette.appBackground
            }
        }
        .task(id: page.filename) {
            guard let decoded = await LibraryThumbnailCache.shared.thumbnail(for: page.filename, bounds: framing.bounds),
                  !Task.isCancelled else { return }
            image = UIImage(cgImage: decoded)
        }
        .onDisappear { image = nil }
    }
}

private actor LibraryThumbnailCache {
    static let shared = LibraryThumbnailCache()
    private let cache: NSCache<NSURL, CGImage> = {
        let cache = NSCache<NSURL, CGImage>()
        cache.totalCostLimit = 6 * 1024 * 1024
        cache.countLimit = 48
        return cache
    }()

    func thumbnail(for filename: String, bounds: CGRect) -> CGImage? {
        guard !Task.isCancelled,
              let url = DailyArtworkCatalog.directory?.appendingPathComponent(filename) else { return nil }
        if let existing = cache.object(forKey: url as NSURL) { return existing }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 600,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary), !Task.isCancelled else { return nil }
        let thumbnail = renderCover(cgImage, bounds: bounds) ?? cgImage
        cache.setObject(thumbnail, forKey: url as NSURL, cost: thumbnail.bytesPerRow * thumbnail.height)
        return thumbnail
    }

    // Cropping a downsampled HEIC directly can sample the original pixel grid on iOS.
    // Draw the whole thumbnail into a crop-sized bitmap using its decoded dimensions.
    private func renderCover(_ image: CGImage, bounds: CGRect) -> CGImage? {
        let size = CGSize(width: image.width, height: image.height)
        let crop = bounds.applying(CGAffineTransform(scaleX: size.width, y: size.height))
            .integral.intersection(CGRect(origin: .zero, size: size))
        guard !crop.isEmpty,
              let context = CGContext(data: nil, width: Int(crop.width), height: Int(crop.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // The composition grid starts at the top left, Core Graphics at the bottom left.
        context.draw(image, in: CGRect(x: -crop.minX, y: crop.maxY - size.height,
                                       width: size.width, height: size.height))
        return context.makeImage()
    }
}

private extension LibraryArtworkThumbnail {
    // The calendar region includes room for text. Use the existing ink grid to
    // trim paper before aspect-fill, leaving a little space above the heads.
    func coverFraming() -> (bounds: CGRect, aspect: CGFloat) {
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        let fallback = page.illustrationRegion.map {
            CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height)
        } ?? full
        guard let grid = page.widgetComposition else { return (fallback, preferredAspect) }
        let dx = 1 / CGFloat(grid.columns), dy = 1 / CGFloat(grid.rows)
        var ink = CGRect.null
        for (index, weight) in grid.weights.enumerated() where weight >= 70 {
            ink = ink.union(CGRect(x: CGFloat(index % grid.columns) * dx,
                                   y: CGFloat(index / grid.columns) * dy, width: dx, height: dy))
        }
        guard !ink.isNull else { return (fallback, preferredAspect) }
        let faces = grid.protectedRegions.reduce(CGRect.null) { bounds, face in
            bounds.union(CGRect(x: face.x, y: face.y, width: face.width, height: face.height))
        }
        let subject = ink.union(faces)
        // Keep context around narrow portraits and avoid excessive enlargement.
        let width = min(1, max(0.58, subject.width + dx))
        let left = min(1 - width, max(0, subject.midX - width / 2))
        var top = subject.minY - dy * (faces.width > 0.65 ? 1.8 : 0.6)
        if !faces.isNull {
            // Painted backgrounds can have ink all the way to the top.
            top = max(top, faces.minY - max(0.08, min(0.14, faces.height * 0.8)))
        }
        let bounds = CGRect(x: left, y: top, width: width, height: subject.maxY + dy - top)
            .intersection(full)
        guard !faces.isNull else { return (bounds, preferredAspect) }

        // Aspect-fill is centered horizontally and anchored at the top. Allow
        // wider or taller groups to change the cover ratio to keep faces in view.
        let sourceAspect = dx / dy
        let span = 2 * max(bounds.midX - faces.minX, faces.maxX - bounds.midX)
        let widest = min(bounds.width, span + dx) / (bounds.height * sourceAspect)
        let tallest = bounds.width / (min(bounds.height, faces.maxY + dy - bounds.minY) * sourceAspect)
        return (bounds, min(tallest, max(widest, preferredAspect)))
    }
}
#endif
