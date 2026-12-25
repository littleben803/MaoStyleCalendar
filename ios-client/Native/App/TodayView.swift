import SwiftUI
import CalendarCore
#if os(iOS)
import StoreKit
import UIKit
import WidgetKit
#endif

enum CalendarPalette {
    static let appBackground = Color(red: 0.965, green: 0.942, blue: 0.895)
    static let paper = Color(red: 0.985, green: 0.965, blue: 0.915)
    static let paperEdge = Color(red: 0.79, green: 0.73, blue: 0.63)
    static let vermilion = Color(red: 0.72, green: 0.07, blue: 0.065)
    static let ink = Color(red: 0.12, green: 0.105, blue: 0.085)
    static let secondaryInk = Color(red: 0.36, green: 0.28, blue: 0.20)
    static let overlay = Color(red: 0.23, green: 0.16, blue: 0.11)
}

private enum PaperVisualMetrics {
    static let cornerRadius: CGFloat = 4
}

private enum CalendarBindingMetrics {
    static let containerHeight: CGFloat = 48
    static let holeDiameter: CGFloat = 22
    static let holeVerticalOffset: CGFloat = 17
    static let ringWidth: CGFloat = 27
    static let ringHeight: CGFloat = 70
    static let ringOpticalHorizontalOffset: CGFloat = -0.7
    static let ringTopOffset: CGFloat = -23.5

    static var ringOffsetInsideContainer: CGFloat {
        ringTopOffset - ((containerHeight - ringHeight) / 2)
    }
}

enum PhoneCalendarLayout {
    static let headerHeight: CGFloat = 58
    static let headerSpacing: CGFloat = 26
    private static let frontBottomInset: CGFloat = 26
    static let detailTop = ceil(-CalendarBindingMetrics.ringTopOffset) + 4

    static func frontSize(in size: CGSize, tall: Bool) -> CGSize {
        let available = max(0, size.height - headerHeight - headerSpacing - frontBottomInset)
        let width = min(max(size.width - 28, 0), 620, available / 1.5)
        return CGSize(width: width, height: min(available, width * (tall ? 1.67 : 1.5)))
    }

    static func detailSize(in size: CGSize, isToday: Bool) -> CGSize {
        let sideInset: CGFloat = isToday ? 10 : 14
        let bottomInset: CGFloat = isToday ? 8 : 20
        return CGSize(width: min(max(size.width - 2 * sideInset, 0), 620),
                      height: max(0, size.height - detailTop - bottomInset))
    }
}

struct CalendarPunchedHole: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(CalendarPalette.paperEdge.opacity(0.34))
            Circle()
                .fill(CalendarPalette.overlay.opacity(0.52))
                .padding(2.5)
            Circle()
                .stroke(CalendarPalette.paper.opacity(0.7), lineWidth: 0.7)
                .padding(0.6)
                .offset(x: -0.35, y: -0.45)
        }
        .frame(width: CalendarBindingMetrics.holeDiameter, height: CalendarBindingMetrics.holeDiameter)
        .shadow(color: .black.opacity(0.18), radius: 1.5, x: 0.5, y: 1.5)
        .accessibilityHidden(true)
    }
}

private struct CalendarMetalRing: View {
    let verticalOffset: CGFloat

    var body: some View {
        Image("CalendarCopperRingCandidateV3")
            .resizable()
            .scaledToFit()
            .frame(width: CalendarBindingMetrics.ringWidth, height: CalendarBindingMetrics.ringHeight)
            .offset(
                x: CalendarBindingMetrics.ringOpticalHorizontalOffset,
                y: verticalOffset
            )
            .accessibilityHidden(true)
    }
}

struct TodayView: View {
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var settings: AppSettingsLibrary
    @EnvironmentObject private var quoteLibrary: UserQuoteLibraryStore
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    #if os(iOS)
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    @State private var readingStart: ContinuousClock.Instant?
    @State private var reviewPending = false
    @State private var showsShareStudio = false
    @State private var shareToast: String?
    @State private var shareToastRevision = 0
    #endif
    @State private var showsBookmarkPaywall = false
    @State private var pendingBookmarkContentID: String?
    @Binding var selectedDate: Date
    let routeRevision: Int
    let dateAccess: TodayCardAccess
    let hasFullAccess: Bool
    let onDateLimit: (Date) -> Void
    var permitsReview = false
    var usesDuoSpread = false
    var fitsTabletCalendar = false
    var fitsDuoSingleCard = false
    #if DEBUG && os(iOS)
    @State private var didApplyReviewArguments = false
    #endif
    @State private var showsDetail = false
    @State private var dragOffset = CGSize.zero
    @State private var isDraggingDate = false
    @State private var isChangingDate = false
    @State private var backingDirection = 1
    @State private var backingCards: [CatalogItem?] = []
    @AccessibilityFocusState private var detailHeadingFocused: Bool

    private let repository = MockDailyContentRepository()
    private let allocator = AnnualContentAllocator()
    private static let backingOffsets: [(rotation: Double, x: CGFloat, y: CGFloat)] = [
        (0.06, 1, 3), (-0.17, -5, 7), (0.26, 5, 11), (-0.48, -8, 15)
    ]

    private var usesTallerCard: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var singleCardHeaderHeight: CGFloat { fitsDuoSingleCard ? 44 : PhoneCalendarLayout.headerHeight }
    private let headerSpacing = PhoneCalendarLayout.headerSpacing

    private var expandsDetail: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone && !fitsDuoSingleCard && !fitsTabletCalendar
        #else
        false
        #endif
    }

    var body: some View {
        GeometryReader { proxy in
            if usesDuoSpread {
                duoSpread(size: proxy.size)
            } else {
                let card = calendarCardSize(in: proxy.size)
                ZStack(alignment: .top) {
                    CalendarPalette.appBackground.ignoresSafeArea()

                    VStack(spacing: headerSpacing) {
                        todayHeader
                            .frame(height: singleCardHeaderHeight, alignment: fitsDuoSingleCard ? .top : .center)
                            .opacity(showsDetail && expandsDetail ? 0 : 1)

                        calendarFront(cardWidth: card.width, cardHeight: card.height)
                            .opacity(showsDetail ? 0 : 1)
                    }
                    .frame(maxWidth: .infinity)
                    .blur(radius: showsDetail && !expandsDetail ? 3.5 : 0)
                    .accessibilityHidden(showsDetail)

                    if showsDetail && expandsDetail {
                        Color.clear
                            .allowsHitTesting(false)
                            .preference(key: PhoneQuoteDetailKey.self, value: .init(
                                content: selectedContent, showsBinding: true, source: .todayDetail, close: closeDetail
                            ))
                    } else if showsDetail {
                        CalendarPalette.overlay.opacity(0.52)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture(perform: closeDetail)
                            .transition(.opacity)
                            .zIndex(1)

                        TodayDetailCard(
                            content: selectedContent,
                            close: closeDetail,
                            headingFocused: $detailHeadingFocused,
                            showsBinding: true
                        )
                        .frame(width: card.width, height: card.height)
                        .padding(.top, singleCardHeaderHeight + headerSpacing)
                        .frame(maxWidth: .infinity)
                        .transition(reduceMotion
                                    ? .opacity
                                    : .scale(scale: 0.94).combined(with: .opacity))
                        .zIndex(2)
                    }
                }
            }
        }
        .animation(detailAnimation, value: showsDetail)
        #if os(iOS)
        .onChange(of: canReview, initial: true) { _, allowed in
            if allowed && CalendarReviewPolicy.hasPendingDelightMoment {
                reviewPending = true
            } else {
                reviewPending = false
            }
            readingStart = allowed && showsDetail ? .now : nil
        }
        .onDisappear { readingStart = nil; reviewPending = false }
        .onChange(of: selectedDate) { reviewPending = false; readingStart = nil }
        .onChange(of: routeRevision) { reviewPending = false; readingStart = nil }
        .onChange(of: isDraggingDate) { if isDraggingDate { reviewPending = false } }
        .task(id: reviewPending) {
            guard reviewPending else { return }
            do { try await Task.sleep(for: .seconds(reduceMotion ? 0.9 : 1.25)) } catch { return }
            guard !Task.isCancelled, canReview, !showsDetail, !isChangingDate else { return }
            reviewPending = false
            if CalendarReviewPolicy.claimIfEligible() {
                AppAnalytics.log(.reviewRequested, source: .today)
                requestReview()
            }
        }
        .sheet(isPresented: $showsShareStudio) {
            DailyShareCardStudioSheet(
                content: selectedContent,
                date: calendarDate,
                source: .today,
                onShared: {
                    reviewPending = true
                }
            )
            .environment(\.locale, locale)
        }
        .overlay(alignment: .bottom) {
            if let shareToast {
                Text(shareToast)
                    .font(CalendarTypography.font(.chineseBody, size: 14))
                    .foregroundStyle(CalendarPalette.paper)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(CalendarPalette.ink.opacity(0.90), in: Capsule())
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .task(id: shareToastRevision) {
            guard shareToast != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { shareToast = nil }
        }
        #endif
        .onChange(of: selectedDate) { _, _ in AppAnalytics.log(.dayChanged, source: .today) }
        .onChange(of: selectedDate, initial: true) { _, _ in
            updateBackingCards(direction: 1)
        }
        .onChange(of: dateAccess) { _, _ in
            updateBackingCards(direction: backingDirection)
        }
        .onChange(of: hasFullAccess) { _, _ in
            updateBackingCards(direction: backingDirection)
        }
        #if DEBUG && os(iOS)
        .task {
            guard !didApplyReviewArguments else { return }
            didApplyReviewArguments = true
            if ProcessInfo.processInfo.arguments.contains("--daily-artwork-qa") {
                do { try await DailyArtworkQA.run() } catch { assertionFailure("Artwork QA: \(error)") }
            }
            if let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--review-pack=") }) {
                let id = String(argument.dropFirst("--review-pack=".count))
                let calendar = Calendar.current
                let year = calendar.component(.year, from: Date())
                let yearStart = calendar.date(from: DateComponents(year: year, month: 1, day: 1))!
                for offset in 0..<(CalendarDate.isLeapYear(year) ? 366 : 365) {
                    guard let value = calendar.date(byAdding: .day, value: offset, to: yearStart) else { continue }
                    if DailyArtworkCatalog.page(for: calendarDate(for: value))?.id == id {
                        selectedDate = value
                        break
                    }
                }
            }
        }
        #endif
        .onChange(of: routeRevision) { _, _ in
            showsDetail = false
            detailHeadingFocused = false
            dragOffset = .zero
            isDraggingDate = false
            isChangingDate = false
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showsBookmarkPaywall, onDismiss: finishPendingTodayBookmark) {
            NavigationStack { todayBookmarkPaywall }
        }
        #else
        .sheet(isPresented: $showsBookmarkPaywall, onDismiss: finishPendingTodayBookmark) {
            NavigationStack { todayBookmarkPaywall }
        }
        #endif
    }

    private var todayBookmarkPaywall: some View {
        #if DEBUG
        V2LifetimePaywallView(context: .init(scene: .bookmarkLimit, entry: .bookmark, source: .today), onMockPurchase: {
            settings.mockIAP = true
            finishPendingTodayBookmark()
        })
        #else
        V2LifetimePaywallView(context: .init(scene: .bookmarkLimit, entry: .bookmark, source: .today))
        #endif
    }

    private func toggleTodayBookmark() {
        let contentID = selectedContent.id
        switch quoteLibrary.toggleBookmark(for: contentID, hasFullAccess: settings.hasFullAccess) {
        case .added:
            AppAnalytics.log(.quoteBookmarked, source: .today)
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showShareToast(locale.calendarText("已收藏到「锦囊」", "Saved to Topics"))
            if quoteLibrary.bookmarkCount >= 2 {
                CalendarReviewPolicy.markDelightMoment()
                reviewPending = true
            }
            #endif
        case .removed:
            AppAnalytics.log(.quoteRemoved, source: .today)
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showShareToast(locale.calendarText("已取消收藏", "Removed from Saved"))
            #endif
        case .requiresFullAccess:
            pendingBookmarkContentID = contentID
            showsBookmarkPaywall = true
        }
    }

    private func finishPendingTodayBookmark() {
        let targetID = pendingBookmarkContentID
        pendingBookmarkContentID = nil
        guard settings.hasFullAccess, let targetID else { return }
        if !quoteLibrary.isBookmarked(targetID) {
            quoteLibrary.toggleBookmark(for: targetID, hasFullAccess: true)
            AppAnalytics.log(.quoteBookmarked, source: .today)
            #if os(iOS)
            showShareToast(locale.calendarText("已收藏到「锦囊」", "Saved to Topics"))
            #endif
        }
    }

    private func calendarCardSize(in size: CGSize) -> CGSize {
        if fitsTabletCalendar || fitsDuoSingleCard {
            // Leave room for the header, the offset backing sheets, and their shadow.
            let horizontalInset: CGFloat = fitsDuoSingleCard ? 28 : 48
            let verticalInset: CGFloat = fitsDuoSingleCard ? singleCardHeaderHeight + 26 + 20 : 110
            let width = max(0, min(size.width - horizontalInset, (size.height - verticalInset) / 1.5))
            return CGSize(width: width, height: width * 1.5)
        }

        #if os(iOS)
        return PhoneCalendarLayout.frontSize(in: size, tall: usesTallerCard)
        #else
        let width = min(max(size.width - 28, 300), 620)
        let height = min(max(size.height - 110, 470), width * (usesTallerCard ? 1.67 : 1.56))
        return CGSize(width: width, height: height)
        #endif
    }

    private func calendarFront(cardWidth: CGFloat, cardHeight: CGFloat) -> some View {
        ZStack(alignment: .top) {
            ForEach(backingCards.indices.reversed(), id: \.self) { index in
                let offset = Self.backingOffsets[index]
                let settling = index == 0 ? 1 - swipeProgress(cardWidth: cardWidth) : 1
                Group {
                    if let card = backingCards[index] {
                        TodayFrontCard(
                            date: card.date, content: card.content, openDetail: {},
                            showsDetailEntry: false, fillsArtwork: usesTallerCard, showsDropShadow: !usesDuoSpread
                        )
                    } else {
                        PaperStack(showsBackingSheets: false)
                    }
                }
                .frame(width: cardWidth, height: cardHeight)
                .rotationEffect(.degrees(offset.rotation * Double(settling)))
                .offset(x: offset.x * settling, y: offset.y * settling)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            TodayFrontCard(
                date: calendarDate,
                content: selectedContent,
                openDetail: openDetail,
                showsDetailEntry: !usesDuoSpread,
                fillsArtwork: usesTallerCard,
                showsDropShadow: !usesDuoSpread
            )
            .frame(width: cardWidth, height: cardHeight)
            .offset(dragOffset)
            .rotationEffect(.degrees(swipeRotation(cardWidth: cardWidth)))
            .scaleEffect(reduceMotion ? 1 : (showsDetail ? 0.96 : 1 - swipeProgress(cardWidth: cardWidth) * 0.018))
            .highPriorityGesture(changeDateGesture(cardWidth: cardWidth))
            .allowsHitTesting(!showsDetail && !isChangingDate)
            .zIndex(1)

            CalendarMetalRing(verticalOffset: CalendarBindingMetrics.ringTopOffset)
                .allowsHitTesting(false)
                .zIndex(2)
        }
        .frame(width: cardWidth, height: cardHeight)
    }

    private func duoSpread(size: CGSize) -> some View {
        let pageWidth = max(1, min((size.width - 56) / 2, (size.height - 104) / 1.5))
        let pageHeight = pageWidth * 1.5
        return VStack(spacing: 26) {
            todayHeader.frame(height: 58)
            HStack(alignment: .top, spacing: 28) {
                calendarFront(cardWidth: pageWidth, cardHeight: pageHeight)
                    .padding(24)
                    .clipped()
                    .padding(-24)
                TodayDetailCard(
                    content: selectedContent,
                    close: {},
                    headingFocused: $detailHeadingFocused,
                    showsBinding: false,
                    showsClose: false,
                    showsDropShadow: false
                )
                .id(selectedDate)
                .frame(width: pageWidth, height: pageHeight)
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }
        .background(CalendarPalette.appBackground.ignoresSafeArea())
    }

    private var todayHeader: some View {
        let bookmarked = quoteLibrary.isBookmarked(selectedContent.id)
        return ZStack {
            VStack(spacing: 7) {
                Text(locale.calendarText("今日", "Today"))
                    .font(CalendarTypography.font(.chineseTitle, size: 28))
                    .foregroundStyle(CalendarPalette.ink)
                Rectangle()
                    .fill(CalendarPalette.vermilion)
                    .frame(width: 24, height: 1.5)
            }
            HStack {
                Button(action: toggleTodayBookmark) {
                    Image(systemName: bookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 21, weight: .regular))
                        .foregroundStyle(bookmarked ? CalendarPalette.vermilion : CalendarPalette.secondaryInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(showsDetail)
                .accessibilityLabel(bookmarked
                    ? locale.calendarText("取消收藏语录", "Remove saved quote")
                    : locale.calendarText("收藏语录", "Save quote"))
                .accessibilityIdentifier("today.bookmark")
                Spacer()
                #if os(iOS)
                Button {
                    AppAnalytics.log(.studioOpened, source: .today)
                    showsShareStudio = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(CalendarPalette.secondaryInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(showsDetail)
                .accessibilityLabel(locale.calendarText("打开日签分享工坊", "Open Share Card Studio"))
                .accessibilityIdentifier("today.shareCard")
                #endif
            }
            .padding(.horizontal, 14)
        }
        .frame(maxWidth: .infinity)
    }

    private var calendarDate: CalendarDate {
        calendarDate(for: selectedDate)
    }

    private func calendarDate(for date: Date) -> CalendarDate {
        (try? CalendarDate.localDate(at: date, timeZone: .autoupdatingCurrent))
            ?? (try! CalendarDate(year: 2026, month: 1, day: 1))
    }

    private var selectedContent: DailyContentPack {
        selectedContent(for: selectedDate)
    }

    private func selectedContent(for date: Date) -> DailyContentPack {
        #if os(iOS)
        if let page = DailyArtworkCatalog.page(for: calendarDate(for: date)) { return page.content }
        #endif
        let fallback = try! repository.content(id: "mock-base-001")!
        let targetDate = calendarDate(for: date)
        guard let baseIDs = try? repository.baseContentIDs(),
              let leapID = try? repository.leapDayContentID(),
              let schedule = try? allocator.schedule(
                  year: targetDate.year,
                  contentIDs: baseIDs,
                  leapDayContentID: leapID
              ),
              let contentID = schedule[targetDate],
              let content = try? repository.content(id: contentID) else {
            return fallback
        }
        return content
    }

    private func changeDateGesture(cardWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !showsDetail, !isChangingDate else { return }
                isDraggingDate = true
                let translation = value.translation
                guard abs(translation.width) > abs(translation.height) * 0.72 else {
                    if dragOffset != .zero {
                        dragOffset = .zero
                    }
                    return
                }
                if abs(translation.width) > 0.5 {
                    let direction = translation.width < 0 ? 1 : -1
                    if direction != backingDirection { updateBackingCards(direction: direction) }
                }
                dragOffset = CGSize(
                    width: translation.width,
                    height: translation.height * 0.14
                )
            }
            .onEnded { value in
                guard !showsDetail, !isChangingDate else { return }
                let translation = value.translation
                let projectedWidth = value.predictedEndTranslation.width
                let isHorizontal = abs(translation.width) > abs(translation.height) * 0.72
                let crossedDistance = abs(translation.width) > cardWidth * 0.22
                let hasFlingVelocity = abs(projectedWidth) > cardWidth * 0.48

                guard isHorizontal, crossedDistance || hasFlingVelocity else {
                    returnCardToCenter()
                    return
                }

                let directionWidth = abs(projectedWidth) > abs(translation.width)
                    ? projectedWidth
                    : translation.width
                completeDateSwipe(
                    by: directionWidth < 0 ? 1 : -1,
                    cardWidth: cardWidth
                )
            }
    }

    private func updateBackingCards(direction: Int) {
        backingDirection = direction
        backingCards = (1...Self.backingOffsets.count).map { depth in
            // The adjacent card is a noninteractive preview. completeDateSwipe checks access on release.
            guard let date = adjacentDate(for: direction * depth),
                  depth == 1 || dateAccess.allows(date, hasFullAccess: hasFullAccess) else { return nil }
            return CatalogItem(date: calendarDate(for: date), content: selectedContent(for: date))
        }
    }

    private func adjacentDate(for dayOffset: Int) -> Date? {
        dateAccess.date(byAddingDays: dayOffset, to: selectedDate)
    }

    private func swipeProgress(cardWidth: CGFloat) -> CGFloat {
        min(abs(dragOffset.width) / max(cardWidth * 0.72, 1), 1)
    }

    private func swipeRotation(cardWidth: CGFloat) -> Double {
        guard !reduceMotion else { return 0 }
        return Double(dragOffset.width / max(cardWidth, 1)) * 8
    }

    private var detailAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.12)
    }

    private func completeDateSwipe(by days: Int, cardWidth: CGFloat) {
        guard let destination = adjacentDate(for: days) else {
            returnCardToCenter()
            return
        }
        guard TodayCardAccess().allows(destination, hasFullAccess: hasFullAccess) else {
            showDateLimit(for: destination)
            return
        }

        if reduceMotion {
            withAnimation(.easeOut(duration: 0.16), completionCriteria: .logicallyComplete) {
                selectedDate = destination
                dragOffset = .zero
            } completion: {
                isDraggingDate = false
            }
            return
        }

        if days != backingDirection { updateBackingCards(direction: days) }
        isChangingDate = true
        let origin = selectedDate
        let horizontalSign: CGFloat = days > 0 ? -1 : 1
        let exitOffset = CGSize(
            width: horizontalSign * (cardWidth + 150),
            height: dragOffset.height * 1.8
        )

        withAnimation(.easeIn(duration: 0.24), completionCriteria: .logicallyComplete) {
            dragOffset = exitOffset
        } completion: {
            guard isChangingDate, selectedDate == origin else { return }
            guard TodayCardAccess().allows(destination, hasFullAccess: hasFullAccess) else {
                showDateLimit(for: destination)
                return
            }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                selectedDate = destination
                dragOffset = .zero
                isDraggingDate = false
                isChangingDate = false
            }
        }
    }

    private func showDateLimit(for destination: Date) {
        dragOffset = .zero
        isDraggingDate = false
        isChangingDate = false
        onDateLimit(destination)
    }

    private func returnCardToCenter() {
        withAnimation(.spring(duration: 0.42, bounce: 0.22), completionCriteria: .logicallyComplete) {
            dragOffset = .zero
        } completion: {
            isDraggingDate = false
        }
    }

    private func openDetail() {
        guard !showsDetail, !isDraggingDate, !isChangingDate else { return }
        #if os(iOS)
        reviewPending = false
        readingStart = canReview ? .now : nil
        #endif
        AppAnalytics.log(.detailOpened, source: .today)
        if !usesDuoSpread { showsDetail = true }
        detailHeadingFocused = true
    }

    #if os(iOS)
    private var canReview: Bool {
        permitsReview && scenePhase == .active && UIDevice.current.userInterfaceIdiom == .phone
    }

    private func showShareToast(_ message: String) {
        shareToast = message
        shareToastRevision += 1
    }
    #endif

    private func closeDetail() {
        #if os(iOS)
        if showsDetail, canReview, let readingStart, readingStart.duration(to: .now) >= .seconds(5) {
            CalendarReviewPolicy.recordReading(contentID: selectedContent.id)
            reviewPending = true
        } else if CalendarReviewPolicy.hasPendingDelightMoment {
            reviewPending = true
        }
        readingStart = nil
        #endif
        showsDetail = false
        detailHeadingFocused = false
    }

}

struct TodayFrontCard: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let date: CalendarDate
    let content: DailyContentPack
    let openDetail: () -> Void
    var showsDetailEntry = true
    var fillsArtwork = false
    var showsDropShadow = true

    @ScaledMetric(relativeTo: .largeTitle) private var dateSize = 90.0
    @ScaledMetric(relativeTo: .title2) private var quoteSize = 25.0
    @ScaledMetric(relativeTo: .body) private var bodySize = 15.0

    var body: some View {
        Group {
            #if os(iOS)
            if let page = DailyArtworkCatalog.page(contentID: content.id) {
                ArtworkPageTodayFace(sample: page, date: date, fillsArtwork: fillsArtwork)
            } else {
                standardFace
            }
            #else
            standardFace
            #endif
        }
        .contentShape(RoundedRectangle(cornerRadius: PaperVisualMetrics.cornerRadius, style: .continuous))
        .shadow(color: showsDropShadow ? .black.opacity(0.2) : .clear, radius: 10, x: 0, y: 7)
        .onTapGesture { if showsDetailEntry { openDetail() } }
        .accessibilityActions {
            if showsDetailEntry {
                Button(locale.calendarText("查看本日语录详解", "Read today’s quote details"), action: openDetail)
            }
        }
    }

    private var standardFace: some View {
        ZStack(alignment: .top) {
            PaperStack(showsBackingSheets: false)
                .overlay(alignment: .top) {
                    CardArtworkBackground()
                }

            VStack(spacing: 0) {
                ZStack {
                    CalendarPunchedHole()
                        .offset(y: CalendarBindingMetrics.holeVerticalOffset)
                }
                .frame(height: CalendarBindingMetrics.containerHeight)

                HStack(alignment: .top, spacing: 8) {
                    VerticalQuoteView(
                        text: quoteText,
                        fontSize: min(quoteSize, 30),
                        maxCharacters: dynamicTypeSize.isAccessibilitySize ? 10 : 18
                    )
                        .frame(width: 132, alignment: .leading)

                    Spacer(minLength: 4)

                    VStack(spacing: 3) {
                        Text(String(date.day))
                            .font(CalendarTypography.font(.date, size: min(dateSize, 100)))
                            .minimumScaleFactor(0.58)
                            .lineLimit(1)
                        CardDateMetadata(date: date, monthSize: min(bodySize + 1, 19),
                                          lunarSize: min(bodySize - 1, 16), alignment: .center,
                                          showsSolarTerm: true)
                        Rectangle()
                            .fill(CalendarPalette.vermilion)
                            .frame(width: 34, height: 1)
                            .padding(.top, 5)
                    }
                    .foregroundStyle(CalendarPalette.vermilion)
                    .frame(width: 126)
                }
                .frame(height: 212, alignment: .top)
                .padding(.horizontal, 26)

                Spacer(minLength: 0)
            }
        }
    }

    private var quoteText: String {
        content.localizedQuote(locale: locale)
    }
}

struct CardDateMetadata: View {
    @Environment(\.locale) private var locale
    let date: CalendarDate
    let monthSize: CGFloat
    let lunarSize: CGFloat
    var alignment: HorizontalAlignment = .leading
    var showsSolarTerm = false

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(locale.calendarIsChinese
                 ? "\(date.month)月.\(date.displayDate(locale: locale, template: "EEEE"))"
                 : date.displayDate(locale: locale, template: "MMMEEE"))
                .font(CalendarTypography.font(.chineseTitle, size: monthSize))
                .frame(height: monthSize * 1.25, alignment: .top)
            if locale.language.languageCode?.identifier == "zh",
               let lunar = ArtworkLunarDate.text(year: date.year, month: date.month, day: date.day) {
                let term = showsSolarTerm ? ArtworkSolarTerm.name(year: date.year, month: date.month, day: date.day) : nil
                Text(locale.calendarChinese(term.map { "\(lunar) · \($0)" } ?? lunar))
                    .font(CalendarTypography.font(.chineseBody, size: lunarSize))
                    .frame(height: lunarSize * 1.25, alignment: .top)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

struct TodayDetailCard: View {
    private enum PendingLibraryAction {
        case bookmark
        case editNote
        case pinToWidget
    }

    @Environment(\.locale) private var locale
    @EnvironmentObject private var settings: AppSettingsLibrary
    @EnvironmentObject private var quoteLibrary: UserQuoteLibraryStore
    let content: DailyContentPack
    var source: AppAnalytics.Source = .todayDetail
    let close: () -> Void
    var headingFocused: AccessibilityFocusState<Bool>.Binding
    let showsBinding: Bool
    var showsClose = true
    var showsDropShadow = true
    private var contentInset: CGFloat { showsBinding ? 22 : 28 }

    @ScaledMetric(relativeTo: .title) private var titleSize = 30.0
    @State private var showsNoteEditor = false
    @State private var showsBookmarkPaywall = false
    @State private var detailPaywallScene: FullAccessPaywallScene = .bookmarkLimit
    @State private var pendingAction: PendingLibraryAction?
    #if os(iOS)
    @State private var showsShareStudio = false
    @State private var showsWidgetGuide = false
    @State private var detailToast: String?
    @State private var detailToastShowsGuide = false
    @State private var detailToastRevision = 0
    @State private var detailOpenedAt: ContinuousClock.Instant?
    #endif

    private var isBookmarked: Bool { quoteLibrary.isBookmarked(content.id) }
    private var isPinnedToWidget: Bool { settings.pinnedWidgetContentID == content.id }
    private var savedEntry: SavedQuoteEntry? { quoteLibrary.entry(for: content.id) }

    var body: some View {
        ZStack(alignment: .top) {
            PaperStack(showsBackingSheets: false)
                .shadow(color: showsDropShadow ? .black.opacity(0.32) : .clear, radius: 16, x: 0, y: 9)

            VStack(spacing: 0) {
                if showsBinding {
                    ZStack {
                        CalendarPunchedHole()
                            .offset(y: CalendarBindingMetrics.holeVerticalOffset)
                        CalendarMetalRing(verticalOffset: CalendarBindingMetrics.ringOffsetInsideContainer)
                    }
                    .frame(height: CalendarBindingMetrics.containerHeight)
                } else {
                    Color.clear.frame(height: 22)
                }

                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(locale.calendarText("语录详解", "Quote Details"))
                            .font(CalendarTypography.font(.chineseTitle, size: min(titleSize, 44)))
                            .foregroundStyle(CalendarPalette.ink)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityFocused(headingFocused)
                    }
                    Spacer()
                    if showsClose {
                        Button(action: close) {
                            Image(systemName: "xmark")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(CalendarPalette.secondaryInk)
                                .frame(width: 44, height: 44)
                                .overlay(Circle().stroke(CalendarPalette.paperEdge.opacity(0.7), lineWidth: 1))
                        }
                        .accessibilityLabel(locale.calendarText("关闭语录详解", "Close quote details"))
                    }
                }
                .padding(.horizontal, contentInset)
                .padding(.bottom, 8)

                detailActionStrip
                    .padding(.horizontal, contentInset)
                    .padding(.bottom, 10)

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(visibleEditorialSections) { section in
                            if let title = section.kind.detailTitle(locale: locale) {
                                DetailSection(title: title, body: section.body)
                            }
                        }
                        DetailReflectionSection(
                            note: savedEntry?.trimmedNote ?? "",
                            updatedAt: savedEntry?.noteUpdatedAt,
                            isLocked: !quoteLibrary.canEditNote(for: content.id, hasFullAccess: settings.hasFullAccess),
                            onEdit: handleEditNoteTap,
                            onDelete: handleDeleteNote
                        )
                    }
                    .padding(.horizontal, contentInset)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
                .clipped()
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: PaperVisualMetrics.cornerRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .sheet(isPresented: $showsNoteEditor) {
            QuoteNoteEditorSheet(
                quote: content.localizedQuote(locale: locale),
                initialNote: savedEntry?.trimmedNote ?? ""
            ) { updated in
                let hadNote = savedEntry?.hasNote == true
                let result = quoteLibrary.saveNote(updated, for: content.id, hasFullAccess: settings.hasFullAccess)
                if result == .saved {
                    AppAnalytics.log(.quoteNoteSaved, source: source)
                    #if os(iOS)
                    CalendarReviewPolicy.markDelightMoment()
                    #endif
                } else if result == .cleared && hadNote {
                    AppAnalytics.log(.noteCleared, source: source)
                }
            }
            .environment(\.locale, locale)
        }
        .onChange(of: showsNoteEditor) { _, presented in
            if presented { AppAnalytics.log(.noteEditorOpened, source: source) }
        }
        #if os(iOS)
        .onAppear { detailOpenedAt = .now }
        .onDisappear {
            if let opened = detailOpenedAt, opened.duration(to: .now) >= .seconds(5) {
                CalendarReviewPolicy.recordReading(contentID: content.id)
            }
            detailOpenedAt = nil
        }
        .sheet(isPresented: $showsShareStudio) {
            DailyShareCardStudioSheet(
                content: content,
                date: (try? CalendarDate.localDate()) ?? (try! CalendarDate(year: 2026, month: 1, day: 1)),
                source: source
            )
            .environment(\.locale, locale)
        }
        .sheet(isPresented: $showsWidgetGuide) {
            NavigationStack {
                WidgetSetupGuideView(guide: .homeScreen(locale: locale))
                    .onAppear { AppAnalytics.log(.widgetGuide, source: source, option: .home) }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(locale.calendarText("完成", "Done")) {
                                showsWidgetGuide = false
                            }
                        }
                    }
            }
            .tint(CalendarPalette.vermilion)
            .environment(\.locale, locale)
        }
        .overlay(alignment: .bottom) {
            if let detailToast {
                HStack(spacing: 10) {
                    Text(detailToast)
                        .font(CalendarTypography.font(.chineseBody, size: 13))
                        .foregroundStyle(CalendarPalette.paper)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if detailToastShowsGuide {
                        Button {
                            self.detailToast = nil
                            detailToastShowsGuide = false
                            showsWidgetGuide = true
                        } label: {
                            Text(locale.calendarText("添加教程", "How to Add"))
                                .font(CalendarTypography.font(.chineseTitle, size: 12.5))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(CalendarPalette.vermilion, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(CalendarPalette.ink.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
                .transition(.opacity)
                .allowsHitTesting(detailToastShowsGuide)
            }
        }
        .task(id: detailToastRevision) {
            guard detailToast != nil else { return }
            let duration: Duration = detailToastShowsGuide ? .seconds(4.2) : .seconds(2.4)
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.16)) {
                detailToast = nil
                detailToastShowsGuide = false
            }
        }
        .fullScreenCover(isPresented: $showsBookmarkPaywall, onDismiss: finishPendingAction) {
            NavigationStack { detailPaywall }
        }
        #else
        .sheet(isPresented: $showsBookmarkPaywall, onDismiss: finishPendingAction) {
            NavigationStack { detailPaywall }
        }
        #endif
    }

    private var detailActionStrip: some View {
        HStack(spacing: 6) {
            detailChipButton(
                title: isBookmarked ? locale.calendarText("已收藏", "Saved") : locale.calendarText("收藏", "Save"),
                icon: isBookmarked ? "bookmark.fill" : "bookmark",
                active: isBookmarked,
                action: handleBookmarkTap
            )
            #if os(iOS)
            detailChipButton(
                title: isPinnedToWidget
                    ? locale.calendarText("已固定到小组件", "Pinned to Widget")
                    : locale.calendarText("固定到桌面小组件", "Pin to Widget"),
                icon: isPinnedToWidget ? "pin.fill" : "pin",
                active: isPinnedToWidget,
                showsLock: !settings.hasFullAccess,
                action: handlePinTap
            )
            detailChipButton(
                title: locale.calendarText("做日签", "Share Card"),
                icon: "square.and.arrow.up",
                active: false
            ) {
                AppAnalytics.log(.studioOpened, source: source)
                showsShareStudio = true
            }
            #endif
            Spacer(minLength: 0)
        }
    }

    private func detailChipButton(
        title: String,
        icon: String,
        active: Bool,
        showsLock: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                Text(title)
                    .font(CalendarTypography.font(.chineseBody, size: 12.5))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if showsLock {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                }
            }
            .foregroundStyle(active ? .white : CalendarPalette.vermilion)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(active ? CalendarPalette.vermilion : CalendarPalette.vermilion.opacity(0.09), in: Capsule())
            .overlay(Capsule().strokeBorder(active ? .clear : CalendarPalette.vermilion.opacity(0.22), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private var detailPaywall: some View {
        let entry: AppAnalytics.Entry = switch pendingAction {
        case .editNote: .note
        case .pinToWidget: .pin
        case .bookmark, nil: .bookmark
        }
        let context = AppAnalytics.Paywall(scene: detailPaywallScene, entry: entry, source: source)
        #if DEBUG
        return V2LifetimePaywallView(context: context, onMockPurchase: {
            settings.mockIAP = true
            finishPendingAction()
        })
        #else
        return V2LifetimePaywallView(context: context)
        #endif
    }

    private func handleBookmarkTap() {
        switch quoteLibrary.toggleBookmark(for: content.id, hasFullAccess: settings.hasFullAccess) {
        case .added:
            AppAnalytics.log(.quoteBookmarked, source: source)
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showDetailToast(locale.calendarText("已收藏到「锦囊」", "Saved to Topics"))
            if quoteLibrary.bookmarkCount >= 2 {
                CalendarReviewPolicy.markDelightMoment()
            }
            #endif
        case .removed:
            AppAnalytics.log(.quoteRemoved, source: source)
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            let keptNote = quoteLibrary.entry(for: content.id)?.hasNote == true
            showDetailToast(keptNote
                ? locale.calendarText("已取消收藏，批注已保留", "Removed from Saved · Note kept")
                : locale.calendarText("已取消收藏", "Removed from Saved"))
            #endif
        case .requiresFullAccess:
            detailPaywallScene = .bookmarkLimit
            pendingAction = .bookmark
            showsBookmarkPaywall = true
        }
    }

    #if os(iOS)
    private func showDetailToast(_ message: String, showsGuide: Bool = false) {
        detailToast = message
        detailToastShowsGuide = showsGuide
        detailToastRevision += 1
    }

    private func confirmPinWithWidgetCheck() {
        settings.setPinnedWidgetContent(content.id, source: source)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let currentLocale = locale
        WidgetCenter.shared.getCurrentConfigurations { result in
            let hasDesktopWidget: Bool
            if case .success(let widgets) = result {
                hasDesktopWidget = widgets.contains { $0.kind == DesktopWidgetDisplayPreferences.widgetKind }
            } else {
                hasDesktopWidget = true
            }
            Task { @MainActor in
                if hasDesktopWidget {
                    CalendarReviewPolicy.markDelightMoment()
                    showDetailToast(currentLocale.calendarText(
                        "已固定为小组件常驻画句，日期仍每日更新",
                        "Pinned to Home Screen widget · Date updates daily"
                    ))
                } else {
                    showDetailToast(
                        currentLocale.calendarText(
                            "已固定！回桌面添加小组件即可显示",
                            "Pinned! Add the Home Screen widget to display it"
                        ),
                        showsGuide: true
                    )
                }
            }
        }
    }

    private func handlePinTap() {
        if !settings.hasFullAccess {
            detailPaywallScene = .widgetPin
            pendingAction = .pinToWidget
            showsBookmarkPaywall = true
            return
        }
        if isPinnedToWidget {
            settings.setPinnedWidgetContent(nil, source: source)
            showDetailToast(locale.calendarText("已取消固定，小组件恢复每日更新", "Unpinned · Widget resumes daily updates"))
        } else {
            confirmPinWithWidgetCheck()
        }
    }
    #endif

    private func handleEditNoteTap() {
        if quoteLibrary.canEditNote(for: content.id, hasFullAccess: settings.hasFullAccess) {
            showsNoteEditor = true
        } else {
            detailPaywallScene = .bookmarkLimit
            pendingAction = .editNote
            showsBookmarkPaywall = true
        }
    }

    private func handleDeleteNote() {
        guard quoteLibrary.entry(for: content.id)?.hasNote == true else { return }
        quoteLibrary.deleteNote(for: content.id)
        AppAnalytics.log(.noteCleared, source: source)
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        showDetailToast(locale.calendarText("已删除批注", "Note deleted"))
        #endif
    }

    private func finishPendingAction() {
        let action = pendingAction
        pendingAction = nil
        guard settings.hasFullAccess, let action else { return }
        switch action {
        case .bookmark:
            if !quoteLibrary.isBookmarked(content.id) {
                quoteLibrary.toggleBookmark(for: content.id, hasFullAccess: true)
                AppAnalytics.log(.quoteBookmarked, source: source)
            }
        case .editNote:
            showsNoteEditor = true
        case .pinToWidget:
            #if os(iOS)
            confirmPinWithWidgetCheck()
            #else
            settings.setPinnedWidgetContent(content.id, source: source)
            #endif
        }
    }

    private var visibleEditorialSections: [EditorialSection] {
        content.localizedEditorialSections(locale: locale)
            .filter {
                $0.kind != .originalContext || !content.sourceFragments.isEmpty
            }
            .sorted { $0.displayOrder < $1.displayOrder }
    }
}

private struct DetailReflectionSection: View {
    @Environment(\.locale) private var locale
    let note: String
    let updatedAt: Date?
    let isLocked: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    @State private var confirmsDelete = false
    @ScaledMetric(relativeTo: .body) private var bodySize = 15.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Rectangle()
                    .fill(CalendarPalette.vermilion)
                    .frame(width: 4, height: 21)
                Text(locale.calendarText("我的感悟批注", "My Reflections"))
                    .font(CalendarTypography.font(.chineseTitle, size: bodySize + 3))
                    .foregroundStyle(CalendarPalette.vermilion)
                Spacer()
                if !note.isEmpty {
                    Button {
                        confirmsDelete = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "trash")
                                .font(.system(size: 12, weight: .medium))
                            Text(locale.calendarText("删除", "Delete"))
                                .font(CalendarTypography.font(.chineseBody, size: 13))
                        }
                        .foregroundStyle(CalendarPalette.secondaryInk)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(CalendarPalette.paperEdge.opacity(0.22), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(locale.calendarText("删除批注", "Delete note"))
                }
                Button(action: onEdit) {
                    HStack(spacing: 4) {
                        if isLocked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 11, weight: .medium))
                        } else {
                            Image(systemName: note.isEmpty ? "square.and.pencil" : "pencil")
                                .font(.system(size: 13, weight: .medium))
                        }
                        Text(note.isEmpty
                             ? locale.calendarText("写批注", "Add Note")
                             : locale.calendarText("编辑", "Edit"))
                            .font(CalendarTypography.font(.chineseBody, size: 13))
                    }
                    .foregroundStyle(CalendarPalette.vermilion)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(CalendarPalette.vermilion.opacity(0.09), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .alert(
                locale.calendarText("删除这条感悟批注？", "Delete this reflection?"),
                isPresented: $confirmsDelete
            ) {
                Button(locale.calendarText("取消", "Cancel"), role: .cancel) {}
                Button(locale.calendarText("删除", "Delete"), role: .destructive) {
                    onDelete()
                }
            } message: {
                Text(locale.calendarText("删除后无法恢复，收藏状态不受影响。", "This note cannot be recovered. Your bookmark status won’t change."))
            }

            Button(action: onEdit) {
                if note.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: isLocked ? "lock.fill" : "pencil.line")
                            .font(.system(size: 14))
                            .foregroundStyle(CalendarPalette.secondaryInk.opacity(0.7))
                        Text(isLocked
                             ? locale.calendarText("已达免费 3 篇收藏上限，永久解锁可无限收藏并写批注", "Free limit reached. Unlock for life to save more notes.")
                             : locale.calendarText("记录这一刻的思考与启发…", "Jot down a thought or takeaway…"))
                            .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: bodySize - 1))
                            .foregroundStyle(CalendarPalette.secondaryInk.opacity(0.78))
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(CalendarPalette.appBackground.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(CalendarPalette.paperEdge.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    )
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(note)
                            .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: bodySize))
                            .foregroundStyle(CalendarPalette.ink)
                            .lineSpacing(6)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let updatedAt {
                            Text(updatedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(CalendarTypography.font(.chineseBody, size: 12))
                                .foregroundStyle(CalendarPalette.secondaryInk.opacity(0.7))
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(CalendarPalette.vermilion.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(CalendarPalette.vermilion.opacity(0.75))
                            .frame(width: 3)
                            .padding(.vertical, 8)
                            .padding(.leading, 4)
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 14)
    }
}

struct QuoteNoteEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    let quote: String
    @State private var draft: String
    let onSave: (String) -> Void
    @FocusState private var isEditorFocused: Bool

    init(quote: String, initialNote: String, onSave: @escaping (String) -> Void) {
        self.quote = quote
        _draft = State(initialValue: initialNote)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("「\(quote)」")
                    .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseQuote : .englishQuote, size: 15))
                    .foregroundStyle(CalendarPalette.secondaryInk)
                    .lineSpacing(4)
                    .lineLimit(3)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(CalendarPalette.paper, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(CalendarPalette.paperEdge.opacity(0.5), lineWidth: 0.8))

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $draft)
                        .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: 16))
                        .foregroundStyle(CalendarPalette.ink)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .focused($isEditorFocused)
                    if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(locale.calendarText("写下结合工作、学习或生活的感悟…", "Write your reflection on work, study, or life…"))
                            .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: 16))
                            .foregroundStyle(CalendarPalette.secondaryInk.opacity(0.5))
                            .padding(.horizontal, 15)
                            .padding(.vertical, 18)
                            .allowsHitTesting(false)
                    }
                }
                .frame(minHeight: 180, maxHeight: .infinity)
                .background(CalendarPalette.paper, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(CalendarPalette.vermilion.opacity(0.28), lineWidth: 1))

                if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(role: .destructive) {
                        draft = ""
                    } label: {
                        Label(locale.calendarText("清空批注", "Clear Note"), systemImage: "trash")
                            .font(CalendarTypography.font(.chineseBody, size: 14))
                    }
                }
            }
            .padding(18)
            .background(CalendarPalette.appBackground.ignoresSafeArea())
            .navigationTitle(locale.calendarText("感悟批注", "Reflection"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(locale.calendarText("取消", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(locale.calendarText("保存", "Save")) {
                        onSave(draft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .tint(CalendarPalette.vermilion)
            .onAppear { isEditorFocused = true }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #else
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }
}

private struct DetailSection: View {
    @Environment(\.locale) private var locale
    let title: String
    let text: String
    @ScaledMetric(relativeTo: .body) private var bodySize = 16.0

    init(title: String, body: String) {
        self.title = title
        text = body
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Rectangle()
                    .fill(CalendarPalette.vermilion)
                    .frame(width: 4, height: 21)
                Text(title)
                    .font(CalendarTypography.font(.chineseTitle, size: bodySize + 2))
                    .foregroundStyle(CalendarPalette.vermilion)
            }
            Text(text)
                .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseBody : .englishQuote, size: bodySize))
                .foregroundStyle(CalendarPalette.ink)
                .lineSpacing(7)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(CalendarPalette.vermilion.opacity(0.48))
                .frame(height: 0.7)
        }
    }
}

private struct PaperPileBackdrop: View {
    var body: some View {
        ZStack {
            backingSheet(rotation: -0.48, x: -8, y: 15, shadowOpacity: 0.05, shadowX: -1)
            backingSheet(rotation: 0.26, x: 5, y: 11, shadowOpacity: 0.06, shadowX: 0.5)
            backingSheet(rotation: -0.17, x: -5, y: 7, shadowOpacity: 0.08, shadowX: -0.5)
            backingSheet(rotation: 0.06, x: 1, y: 3, shadowOpacity: 0.10, shadowX: 0)
        }
        .shadow(color: CalendarPalette.secondaryInk.opacity(0.16), radius: 10, x: -1, y: 7)
    }

    private func backingSheet(
        rotation: Double,
        x: CGFloat,
        y: CGFloat,
        shadowOpacity: Double,
        shadowX: CGFloat
    ) -> some View {
        PaperStack(showsBackingSheets: false)
            .rotationEffect(.degrees(rotation))
            .offset(x: x, y: y)
            .shadow(color: CalendarPalette.secondaryInk.opacity(shadowOpacity + 0.06), radius: 1.2, x: shadowX, y: 1.2)
    }
}

struct PaperStack: View {
    var showsBackingSheets = true

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if showsBackingSheets {
                    PaperPileBackdrop()
                }

                Image(decorative: "CalendarPaperIvoryCandidate")
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .contrast(1.16)
                    .overlay {
                        LinearGradient(colors: [.white.opacity(0.12), .clear, CalendarPalette.paperEdge.opacity(0.09)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: PaperVisualMetrics.cornerRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: PaperVisualMetrics.cornerRadius, style: .continuous)
                            .strokeBorder(CalendarPalette.paperEdge.opacity(0.48), lineWidth: 0.6)
                            .overlay {
                                RoundedRectangle(cornerRadius: PaperVisualMetrics.cornerRadius, style: .continuous)
                                    .inset(by: 0.7)
                                    .strokeBorder(.white.opacity(0.42), lineWidth: 0.6)
                            }
                    }
                    .accessibilityHidden(true)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }


}

struct VerticalQuoteView: View {
    @Environment(\.locale) private var locale
    let text: String
    let fontSize: CGFloat
    var maxCharacters = 18

    var body: some View {
        Group {
            if !locale.calendarIsChinese {
                Text(text)
                    .font(CalendarTypography.font(.englishQuote, size: fontSize))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .top, spacing: 9) {
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                        VStack(spacing: 2) {
                            ForEach(Array(column.enumerated()), id: \.offset) { _, character in
                                Text(String(character))
                                    .font(CalendarTypography.font(.chineseQuote, size: fontSize))
                                    .foregroundStyle(CalendarPalette.ink)
                            }
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .contentShape(Rectangle())
    }

    private var columns: [[Character]] {
        let allCharacters = Array(text.filter { !$0.isWhitespace })
        var visible = Array(allCharacters.prefix(maxCharacters))
        if allCharacters.count > maxCharacters, !visible.isEmpty {
            visible[visible.count - 1] = "…"
        }
        let split = max(1, Int(ceil(Double(visible.count) / 2)))
        let natural = stride(from: 0, to: visible.count, by: split).map {
            Array(visible[$0..<min($0 + split, visible.count)])
        }
        return natural.reversed()
    }
}

// One composition, uniformly scaled and center-cropped for each card's bounds.
// Replace the placeholder with the designer's independent illustration master.
struct CardArtworkBackground: View {
    var body: some View {
        GeometryReader { proxy in
            let scale = max(proxy.size.width / 360, proxy.size.height / 540)
            MockArtworkView()
                .frame(width: 360, height: 540)
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
                .overlay {
                    // Placeholder artwork has no designer-defined text safe area yet.
                    LinearGradient(
                        stops: [.init(color: CalendarPalette.paper.opacity(0.78), location: 0),
                                .init(color: .clear, location: 0.62)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
                .overlay {
                    Image(decorative: "CalendarPaperIvoryCandidate")
                        .resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .contrast(1.35)
                        .blendMode(.multiply)
                        .opacity(0.28)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: PaperVisualMetrics.cornerRadius))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MockArtworkView: View {
    var body: some View {
        Canvas { context, size in
            let red = CalendarPalette.vermilion.opacity(0.72)
            let ink = CalendarPalette.ink.opacity(0.62)
            let wash = Color(red: 0.64, green: 0.62, blue: 0.52).opacity(0.22)

            var distantMountain = Path()
            distantMountain.move(to: CGPoint(x: 0, y: size.height * 0.58))
            distantMountain.addCurve(
                to: CGPoint(x: size.width, y: size.height * 0.48),
                control1: CGPoint(x: size.width * 0.24, y: size.height * 0.28),
                control2: CGPoint(x: size.width * 0.64, y: size.height * 0.72)
            )
            distantMountain.addLine(to: CGPoint(x: size.width, y: size.height))
            distantMountain.addLine(to: CGPoint(x: 0, y: size.height))
            context.fill(distantMountain, with: .color(wash))

            var ground = Path()
            ground.move(to: CGPoint(x: 0, y: size.height * 0.78))
            ground.addCurve(
                to: CGPoint(x: size.width, y: size.height * 0.72),
                control1: CGPoint(x: size.width * 0.35, y: size.height * 0.88),
                control2: CGPoint(x: size.width * 0.66, y: size.height * 0.60)
            )
            context.stroke(ground, with: .color(ink.opacity(0.45)), lineWidth: 1.2)

            var trunk = Path()
            trunk.move(to: CGPoint(x: size.width * 0.82, y: size.height * 0.75))
            trunk.addCurve(
                to: CGPoint(x: size.width * 0.76, y: size.height * 0.22),
                control1: CGPoint(x: size.width * 0.86, y: size.height * 0.53),
                control2: CGPoint(x: size.width * 0.70, y: size.height * 0.42)
            )
            trunk.move(to: CGPoint(x: size.width * 0.77, y: size.height * 0.37))
            trunk.addCurve(
                to: CGPoint(x: size.width * 0.56, y: size.height * 0.24),
                control1: CGPoint(x: size.width * 0.69, y: size.height * 0.28),
                control2: CGPoint(x: size.width * 0.62, y: size.height * 0.31)
            )
            context.stroke(trunk, with: .color(ink), style: StrokeStyle(lineWidth: 4, lineCap: .round))

            for index in 0..<20 {
                let x = size.width * (0.50 + Double((index * 37) % 40) / 100)
                let y = size.height * (0.13 + Double((index * 23) % 28) / 100)
                let radius = CGFloat(3 + (index % 4))
                context.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 1.2)),
                    with: .color(index.isMultiple(of: 5) ? red : ink.opacity(0.72))
                )
            }

            let figureX = size.width * 0.53
            let figureY = size.height * 0.53
            context.fill(Path(ellipseIn: CGRect(x: figureX, y: figureY, width: 20, height: 20)), with: .color(ink))
            var figure = Path()
            figure.move(to: CGPoint(x: figureX + 9, y: figureY + 18))
            figure.addLine(to: CGPoint(x: figureX - 13, y: figureY + 78))
            figure.addLine(to: CGPoint(x: figureX + 43, y: figureY + 83))
            figure.addLine(to: CGPoint(x: figureX + 28, y: figureY + 25))
            figure.closeSubpath()
            context.fill(figure, with: .color(ink.opacity(0.78)))

            var book = Path()
            book.addRoundedRect(
                in: CGRect(x: figureX - 11, y: figureY + 30, width: 52, height: 23),
                cornerSize: CGSize(width: 2, height: 2)
            )
            context.fill(book, with: .color(CalendarPalette.paper.opacity(0.92)))
            context.stroke(book, with: .color(red), lineWidth: 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

}

extension CalendarDate {
    var foundationDate: Date? {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = .autoupdatingCurrent
        components.year = year
        components.month = month
        components.day = day
        return components.date
    }
}

private extension EditorialSectionKind {
    func detailTitle(locale: Locale) -> String? {
        switch self {
        case .excerptNote, .translationNote: nil
        case .originalContext: locale.calendarText("原文与出处", "Original Text & Source")
        case .historicalBackground: locale.calendarText("历史背景", "Historical Context")
        case .plainLanguageInterpretation: locale.calendarText("当下解读", "Reading for Today")
        case .readingNote: locale.calendarText("阅读提示", "Reading Notes")
        }
    }
}

#if os(iOS)
@MainActor
enum CalendarReviewPolicy {
    private static let defaults = UserDefaults.standard
    private static let delightPendingKey = "review.delightPending"
    private static let readPackIDsKey = "review.readPackIDs"
    private static let versionRequestCountKey = "review.versionRequestCount"
    private static let cooldownSeconds: TimeInterval = 14 * 86400
    private static let maxRequestsPerVersion = 2

    private static func recordDay(_ key: String, limit: Int, now: Date) {
        let day = Calendar(identifier: .gregorian).dateComponents(in: .current, from: now)
        let dayKey = "\(day.year!)-\(day.month!)-\(day.day!)"
        var days = defaults.stringArray(forKey: key) ?? []
        guard days.count < limit, !days.contains(dayKey) else { return }
        days.append(dayKey)
        defaults.set(days, forKey: key)
    }

    static func recordVisit(now: Date = .now) {
        if defaults.object(forKey: "review.firstVisit") == nil {
            defaults.set(now, forKey: "review.firstVisit")
        }
        recordDay("review.visitDays", limit: 3, now: now)
    }

    static func recordReading(contentID: String? = nil, now: Date = .now) {
        recordDay("review.readingDays", limit: 2, now: now)
        guard let contentID, !contentID.isEmpty else { return }
        var ids = defaults.stringArray(forKey: readPackIDsKey) ?? []
        if !ids.contains(contentID), ids.count < 5 {
            ids.append(contentID)
            defaults.set(ids, forKey: readPackIDsKey)
        }
    }

    static func markDelightMoment() {
        defaults.set(true, forKey: delightPendingKey)
    }

    static var hasPendingDelightMoment: Bool {
        defaults.bool(forKey: delightPendingKey)
    }

    private static func canClaimInCurrentVersion(now: Date) -> String? {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return nil
        }
        let lastVersion = defaults.string(forKey: "review.lastVersion")
        let countInVersion = (lastVersion == version) ? defaults.integer(forKey: versionRequestCountKey) : 0
        guard countInVersion < maxRequestsPerVersion else { return nil }
        if let last = defaults.object(forKey: "review.lastRequest") as? Date,
           now.timeIntervalSince(last) < cooldownSeconds { return nil }
        return version
    }

    private static func commitClaim(version: String, now: Date) {
        let lastVersion = defaults.string(forKey: "review.lastVersion")
        let nextCount = (lastVersion == version) ? defaults.integer(forKey: versionRequestCountKey) + 1 : 1
        defaults.set(false, forKey: delightPendingKey)
        defaults.set(now, forKey: "review.lastRequest")
        defaults.set(version, forKey: "review.lastVersion")
        defaults.set(nextCount, forKey: versionRequestCountKey)
    }

    static func claimDelightRequest(now: Date = .now) -> Bool {
        guard hasPendingDelightMoment else { return false }
        defaults.set(false, forKey: delightPendingKey)
        guard let version = canClaimInCurrentVersion(now: now) else { return false }
        commitClaim(version: version, now: now)
        return true
    }

    static func claimRequest(now: Date = .now) -> Bool {
        let readPacks = defaults.stringArray(forKey: readPackIDsKey)?.count ?? 0
        let firstDayDeepReader = readPacks >= 2
        let returningReader: Bool = {
            guard let first = defaults.object(forKey: "review.firstVisit") as? Date else { return false }
            return now.timeIntervalSince(first) >= 86400
                && (defaults.stringArray(forKey: "review.visitDays")?.count ?? 0) >= 2
                && (defaults.stringArray(forKey: "review.readingDays")?.count ?? 0) >= 1
        }()
        guard (firstDayDeepReader || returningReader),
              let version = canClaimInCurrentVersion(now: now) else { return false }
        commitClaim(version: version, now: now)
        return true
    }

    static func claimIfEligible(now: Date = .now) -> Bool {
        claimDelightRequest(now: now) || claimRequest(now: now)
    }
}
#endif
