import SwiftUI

// Shared with the existing paywall so both entry points describe identical rights.
struct FullAccessBenefit: Identifiable {
    let chinese: String
    let english: String
    let icon: String
    var id: String { chinese }

    static let all = [
        FullAccessBenefit(chinese: "所有插画和语录自由翻阅", english: "Browse all illustrations and quotes", icon: "open-book"),
        FullAccessBenefit(chinese: "6 大专题锦囊与全文搜索", english: "All 6 topic guides and full-text search", icon: "annual-books"),
        FullAccessBenefit(chinese: "无限语录收藏与感悟批注", english: "Unlimited saved quotes and reflections", icon: "calendar"),
        FullAccessBenefit(chinese: "桌面小组件每日换画、语录与单页钉选", english: "Daily widget art, quotes & pinned favorites", icon: "calendar-grid"),
        FullAccessBenefit(chinese: "4 套复古日签模板与无水印分享", english: "4 vintage share card templates, watermark-free", icon: "share"),
        FullAccessBenefit(chinese: "所有壁纸浏览、排版与高清导出", english: "All 365 wallpapers, layouts & HD export", icon: "wallpaper"),
        FullAccessBenefit(chinese: "4 套东方复古主题 App 图标", english: "4 vintage collector App Icons", icon: "grid")
    ]
}

struct FullAccessBenefitRow: View {
    @EnvironmentObject private var settings: AppSettingsLibrary
    let item: FullAccessBenefit
    var fontSize: CGFloat = 16
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 12 : 16) {
            Image("CalendarIcon-\(item.icon)-Candidate")
                .renderingMode(.template)
                .resizable().scaledToFit()
                .frame(width: compact ? 26 : 30, height: compact ? 30 : 34)
                .foregroundStyle(CalendarPalette.vermilion)
                .accessibilityHidden(true)
            Rectangle().fill(CalendarPalette.secondaryInk.opacity(0.55))
                .frame(width: 0.5, height: compact ? 22 : 26)
                .accessibilityHidden(true)
            Text(settings.text(item.chinese, item.english))
                .font(CalendarTypography.font(settings.isChinese ? .chineseTitle : .englishQuote, size: fontSize))
                .foregroundStyle(CalendarPalette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

#if os(iOS)
import CalendarCore
import UIKit

private enum OnboardingStep: Int, CaseIterable {
    case widgets, today, topics, wallpaper, fullAccess

    var analyticsStep: AppAnalytics.Option {
        switch self {
        case .widgets: .widgets
        case .today: .today
        case .topics: .topics
        case .wallpaper: .wallpaper
        case .fullAccess: .fullAccess
        }
    }
}

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettingsLibrary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var headingSize: CGFloat = 42
    @ScaledMetric(relativeTo: .body) private var navigationSize: CGFloat = 17
    @ScaledMetric(relativeTo: .body) private var modeSize: CGFloat = 16
    @State private var page: OnboardingStep
    @State private var recordedExit = false
    @State private var artworkOnly = false
    @State private var todayDetailInFront = false
    let onPresented: () -> Void
    let onFinished: () -> Void

    init(initialPage: Int = 0, onPresented: @escaping () -> Void, onFinished: @escaping () -> Void) {
        _page = State(initialValue: OnboardingStep(rawValue: max(0, initialPage)) ?? .fullAccess)
        #if DEBUG
        _todayDetailInFront = State(initialValue: ProcessInfo.processInfo.arguments.contains("--review-onboarding-detail-front"))
        #endif
        self.onPresented = onPresented
        self.onFinished = onFinished
    }

    private var isChinese: Bool { settings.isChinese }
    private var canLeave: Bool { !settings.isStoreOperationInProgress || settings.isRestoringFullAccess }
    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    navigation
                    if page == .fullAccess {
                        OnboardingFullAccessPage(onFinished: finish)
                            .contentShape(Rectangle())
                            .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { value in
                                guard value.translation.width > 35,
                                      value.translation.width > abs(value.translation.height) * 1.4 else { return }
                                move(by: -1)
                            })
                    } else {
                        portraitIntroduction(in: geometry.size)
                            .id("\(page)-\(settings.languageCode)")
                    }
                }
                .frame(maxWidth: FullAccessButton.containerWidth)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background { OnboardingPaper() }
            .toolbar(.hidden, for: .navigationBar)
            .tint(CalendarPalette.vermilion)
        }
        .preferredColorScheme(.light)
        .environment(\.locale, Locale(identifier: settings.languageCode))
        .onAppear(perform: onPresented)
        .onChange(of: page, initial: true) { previous, current in
            if previous != current { todayDetailInFront = false }
            AppAnalytics.log(.onboardingStep, source: .onboarding, step: current.analyticsStep)
            if current == .fullAccess {
                AppAnalytics.log(.paywallViewed, hasAccess: settings.hasFullAccess, paywall: .onboarding)
            } else if previous == .fullAccess {
                AppAnalytics.log(.paywallClosed, option: .back, paywall: .onboarding)
            }
        }
        #if DEBUG
        .task(id: page) {
            guard page == .wallpaper, ProcessInfo.processInfo.arguments.contains("--review-onboarding-wallpaper-switch") else { return }
            do {
                try await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                selectWallpaperMode(onlyArt: true)
                try await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled else { return }
                selectWallpaperMode(onlyArt: false)
            } catch { return }
        }
        #endif
    }

    private var navigation: some View {
        HStack {
            Button { move(by: -1) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .opacity(page == .widgets ? 0 : 1)
            .disabled(page == .widgets || !canLeave)
            .accessibilityLabel(settings.text("上一页", "Previous Page"))
            .accessibilityIdentifier("onboarding.back")
            Spacer()
            Button(settings.text("跳过", "Skip")) { finish(.skip) }
                .font(CalendarTypography.font(isChinese ? .chineseBody : .englishQuote, size: navigationSize))
                .frame(minWidth: 64, minHeight: 44)
                .disabled(!canLeave)
                .accessibilityIdentifier("onboarding.skip")
        }
        .foregroundStyle(CalendarPalette.ink)
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(1)
    }

    private func portraitIntroduction(in size: CGSize) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                heading()
                hero(in: size)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 15) {
                if page == .wallpaper { wallpaperModes() }
                OnboardingProgress(page: page)
                nextButton
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 12)
            .background { OnboardingPaper() }
        }
    }

    private func hero(in size: CGSize) -> some View {
        Group {
            if page == .topics {
                OnboardingTopicsPreview(availableHeight: heroHeight(in: size) - 36)
            } else {
                OnboardingHero(page: page, language: isChinese ? "zh" : "en", artworkOnly: artworkOnly,
                               detailInFront: $todayDetailInFront)
                    .frame(height: heroHeight(in: size))
            }
        }
            .contentShape(Rectangle())
            .accessibilityLabel(heroDescription)
            .accessibilityElement(children: page == .today || page == .topics ? .contain : .ignore)
            .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) * 1.4 else { return }
                move(by: value.translation.width < 0 ? 1 : -1)
            })
            .accessibilityAction(named: Text(settings.text("下一页", "Next Page"))) { move(by: 1) }
    }

    private var nextButton: some View {
        Button(settings.text("继续", "Next")) { move(by: 1) }
            .buttonStyle(OnboardingPrimaryButton())
            .accessibilityIdentifier("onboarding.next")
    }

    private func heading() -> some View {
        let title: (String, String, String, String) = switch page {
        case .widgets: ("把值得读的话", "放在桌面", "Worth reading", "Within reach")
        case .today: ("每天一页", "值得细读", "A page a day", "Worth exploring")
        case .topics: ("遇到难题", "翻翻锦囊", "Need a fresh take?", "Explore Topics")
        case .wallpaper: ("把喜欢的一页", "留在屏幕上", "Your favorite page", "On your screen")
        case .fullAccess: ("解锁", "完整日历", "Unlock", "Your full calendar")
        }
        return VStack(spacing: 2) {
            Text(settings.text(title.0, title.2)).foregroundStyle(CalendarPalette.ink)
            Text(settings.text(title.1, title.3)).foregroundStyle(CalendarPalette.vermilion)
        }
        .font(CalendarTypography.font(isChinese ? .chineseTitle : .englishTitle,
                                      size: headingSize * (isChinese ? 1 : 0.83)))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 2)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("onboarding.heading")
    }

    private func heroHeight(in size: CGSize) -> CGFloat {
        if dynamicTypeSize.isAccessibilitySize { return min(340, size.width * 1.15) }
        let available = size.height - 44 - 120 - (page == .wallpaper ? 72 : 0) - 124
        return max(240, min(size.width * 1.38, available))
    }

    private func wallpaperModes() -> some View {
        HStack(spacing: 0) {
            modeButton(onlyArt: false, chinese: "原稿排版", english: "Original Layout")
            modeButton(onlyArt: true, chinese: "仅插画", english: "Artwork Only")
        }
        .padding(3)
        .overlay(Capsule().stroke(CalendarPalette.secondaryInk.opacity(0.4), lineWidth: 0.7))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 35)
    }

    private func modeButton(onlyArt: Bool, chinese: String, english: String) -> some View {
        Button {
            selectWallpaperMode(onlyArt: onlyArt)
        } label: {
            Text(settings.text(chinese, english))
                .font(CalendarTypography.font(isChinese ? .chineseTitle : .englishQuote, size: modeSize))
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(artworkOnly == onlyArt ? Color.white : CalendarPalette.ink)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(artworkOnly == onlyArt ? CalendarPalette.vermilion : .clear, in: Capsule())
        }
        .accessibilityAddTraits(artworkOnly == onlyArt ? .isSelected : [])
        .accessibilityIdentifier(onlyArt ? "onboarding.artworkOnly" : "onboarding.originalLayout")
    }

    private func selectWallpaperMode(onlyArt: Bool) {
        guard artworkOnly != onlyArt else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.86)) {
            artworkOnly = onlyArt
        }
    }

    private var heroDescription: String {
        switch page {
        case .widgets: settings.text("多种尺寸的插画语录桌面小组件", "Illustrated quote widgets in different sizes")
        case .today: settings.text("铜环纸页日历与语录详解", "A paper calendar with a copper ring and quote details")
        case .topics: settings.text("六大专题锦囊", "Six topic guides")
        case .fullAccess: settings.text("永久解锁", "Unlock for Life")
        case .wallpaper: settings.text("带语录的锁屏壁纸与仅插画的主屏壁纸", "A Lock Screen wallpaper with a quote and an artwork-only Home Screen wallpaper")
        }
    }

    private func finish(_ reason: AppAnalytics.Option) {
        if !recordedExit {
            recordedExit = true
            AppAnalytics.log(.onboardingExit, source: .onboarding, option: reason, step: page.analyticsStep)
            if page == .fullAccess && reason != .unlocked {
                AppAnalytics.log(.paywallClosed, option: reason, paywall: .onboarding)
            }
        }
        onFinished()
    }

    private func move(by offset: Int) {
        guard canLeave, let next = OnboardingStep(rawValue: page.rawValue + offset) else { return }
        if next == .wallpaper {
            withTransaction(Transaction(animation: nil)) { artworkOnly = false }
        }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { page = next }
    }
}

private struct OnboardingTopicsPreview: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .headline) private var titleSize: CGFloat = 20
    let availableHeight: CGFloat

    var body: some View {
        let topics = QuoteTopic.allCases
        let rowHeight = max(60, (availableHeight - 52 - CGFloat(topics.count - 1) * 8) / CGFloat(topics.count))
        VStack(spacing: 18) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { features }.fixedSize()
                VStack(spacing: 6) { features }
            }
            .font(.subheadline)
            .foregroundStyle(CalendarPalette.secondaryInk)
            VStack(spacing: 8) {
                ForEach(Array(topics.enumerated()), id: \.element.id) { index, topic in
                    banner(topic, height: rowHeight)
                        .modifier(OnboardingEntrance(delay: 0.07 * Double(index), initialX: 16))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .accessibilityIdentifier("onboarding.topics")
    }

    @ViewBuilder private var features: some View {
        Label(locale.calendarText("全文搜索", "Search"), systemImage: "magnifyingglass")
        Label(locale.calendarText("收藏语录", "Save"), systemImage: "bookmark")
        Label(locale.calendarText("随手批注", "Annotate"), systemImage: "pencil.line")
    }

    private func banner(_ topic: QuoteTopic, height: CGFloat) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(topic.title(locale: locale))
                    .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseTitle : .englishTitle,
                                                  size: titleSize * (locale.calendarIsChinese ? 1 : 0.83)))
                    .foregroundStyle(CalendarPalette.ink)
                Text(topic.subtitle(locale: locale))
                    .font(.footnote)
                    .foregroundStyle(CalendarPalette.secondaryInk)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 15)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !dynamicTypeSize.isAccessibilitySize {
                TopicPrint(topic: topic)
                    .frame(width: height * (locale.calendarIsChinese ? 2.2 : 1.7), height: height,
                           alignment: .bottomTrailing)
                    .accessibilityHidden(true)
            }
        }
        .background(topic.stock)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct OnboardingHero: View {
    let page: OnboardingStep
    let language: String
    let artworkOnly: Bool
    @Binding var detailInFront: Bool

    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            ZStack {
                if page == .widgets {
                    layer("widget-cards", width: w * 0.9, height: h * 0.96, delay: 0.2, x: 20)
                        .position(x: w * 0.61, y: h * 0.49)
                    layer("widget-phone", width: w * 0.74, height: h, delay: 0, x: 0)
                        .position(x: w * 0.34, y: h * 0.51)
                } else if page == .today {
                    OnboardingTodayCards(language: language, detailInFront: $detailInFront)
                } else {
                    layer("wallpaper-lock", width: w * (artworkOnly ? 0.60 : 0.66), height: h * 1.02,
                          delay: 0, x: -18)
                        .position(x: w * 0.26, y: h * 0.52)
                    layer("wallpaper-home", width: w * (artworkOnly ? 0.79 : 0.73), height: h * 1.16,
                          delay: 0.2, x: 20)
                        .position(x: w * 0.63, y: h * 0.50)
                }
            }
        }
    }

    private func layer(_ name: String, width: CGFloat, height: CGFloat, delay: Double, x: CGFloat) -> some View {
        OnboardingLayer(name: "\(name)-\(language)", delay: delay, initialX: x)
            .frame(width: width, height: height)
            .opacity(name == "wallpaper-lock" && artworkOnly ? 0.5 : 1)
            .shadow(color: CalendarPalette.ink.opacity(name == "wallpaper-home" && artworkOnly ? 0.20 : 0),
                    radius: 14, x: 0, y: 7)
            .zIndex(name == "wallpaper-home" ? (artworkOnly ? 2 : 1) : 0)
    }
}

private struct OnboardingTodayCards: View {
    let language: String
    private let detailImage: UIImage?
    private let calendarImage: UIImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding private var detailInFront: Bool
    @State private var separation: CGFloat = 0
    @State private var isSwitching = false

    init(language: String, detailInFront: Binding<Bool>) {
        self.language = language
        _detailInFront = detailInFront
        detailImage = Self.loadImage("today-detail-\(language)")
        calendarImage = Self.loadImage("today-front-\(language)")
    }

    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            // Leave room around the full sheet so the soft shadow is never cut at the footer.
            let baseDetailWidth = min(w * 0.86, h * 0.90 * detailAspectRatio)
            let detailWidth = baseDetailWidth
            let calendarWidth = min(w * 0.72, baseDetailWidth / detailAspectRatio * 0.74 * calendarAspectRatio)
            ZStack {
                Button { bringForward(detail: true) } label: {
                    cardImage(detailImage, delay: 0.2, initialX: 18)
                        .frame(width: detailWidth, height: detailWidth / detailAspectRatio)
                        .shadow(color: CalendarPalette.ink.opacity(detailInFront ? 0.20 : 0.14),
                                radius: 2.5, x: 0, y: 1.5)
                        .shadow(color: CalendarPalette.secondaryInk.opacity(detailInFront ? 0.28 : 0.21),
                                radius: detailInFront ? 16 : 11, x: 1, y: detailInFront ? 9 : 5)
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .rotationEffect(.degrees(detailInFront ? -1 + separation * 3 : 1.5 + separation * 3))
                .scaleEffect(1 - separation * 0.025)
                .position(x: w * (detailInFront ? 0.46 : 0.63) + separation * w * 0.25, y: h * 0.48)
                .zIndex(detailInFront ? 2 : 0)
                .accessibilityLabel(language == "zh" ? "语录详解" : "Quote Details")
                .accessibilityValue(detailInFront ? (language == "zh" ? "已在前面" : "In front") : (language == "zh" ? "在日历后面" : "Behind calendar"))
                .accessibilityHint(language == "zh" ? "轻点将详情卡切到前面" : "Tap to bring the detail card forward")
                .accessibilityIdentifier("onboarding.today.detail")

                Button { bringForward(detail: false) } label: {
                    cardImage(calendarImage, delay: 0, initialX: 0)
                        .frame(width: calendarWidth, height: calendarWidth / calendarAspectRatio)
                        .shadow(color: CalendarPalette.secondaryInk.opacity(detailInFront ? 0.08 : 0.13),
                                radius: detailInFront ? 6 : 9, x: 0, y: 4)
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .rotationEffect(.degrees(detailInFront ? 3 - separation * 3 : -1 - separation * 3))
                .scaleEffect(detailInFront ? 0.96 : 1)
                .position(x: w * (detailInFront ? 0.67 : 0.28) - separation * w * 0.25, y: h * 0.39)
                .zIndex(detailInFront ? 0 : 2)
                .accessibilityLabel(language == "zh" ? "今日日历" : "Today's Calendar")
                .accessibilityValue(detailInFront ? (language == "zh" ? "在详情卡后面" : "Behind details") : (language == "zh" ? "已在前面" : "In front"))
                .accessibilityHint(language == "zh" ? "轻点将日历切到前面" : "Tap to bring the calendar forward")
                .accessibilityIdentifier("onboarding.today.calendar")
            }
            .allowsHitTesting(!isSwitching)
        }
        #if DEBUG
        .task {
            // Debug-only review uses the same transition as either card's button.
            guard ProcessInfo.processInfo.arguments.contains("--review-onboarding-card-switch") else { return }
            do {
                try await Task.sleep(for: .seconds(2))
                bringForward(detail: true)
                try await Task.sleep(for: .seconds(6))
                bringForward(detail: false)
            } catch { return }
        }
        #endif
    }

    private var detailAspectRatio: CGFloat { aspectRatio(of: detailImage) }
    private var calendarAspectRatio: CGFloat { aspectRatio(of: calendarImage) }

    private static func loadImage(_ name: String) -> UIImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "heic", subdirectory: "OnboardingPreview") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    private func aspectRatio(of image: UIImage?) -> CGFloat {
        guard let image else { return 2 / 3 }
        return image.size.width / image.size.height
    }

    private func cardImage(_ image: UIImage?, delay: Double, initialX: CGFloat) -> some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit() }
        }
        .modifier(OnboardingEntrance(delay: delay, initialX: initialX))
        .accessibilityHidden(true)
    }

    private func bringForward(detail: Bool) {
        guard detail != detailInFront, !isSwitching else { return }
        guard !reduceMotion else {
            withTransaction(Transaction(animation: nil)) { detailInFront = detail }
            return
        }
        isSwitching = true
        // Separate the sheets before swapping their order, then settle the new stack.
        withAnimation(.easeInOut(duration: 0.2), completionCriteria: .logicallyComplete) {
            separation = 1
        } completion: {
            withAnimation(.spring(response: 0.46, dampingFraction: 0.86), completionCriteria: .logicallyComplete) {
                detailInFront = detail
                separation = 0
            } completion: {
                isSwitching = false
            }
        }
    }
}

private struct OnboardingLayer: View {
    let name: String
    let delay: Double
    let initialX: CGFloat

    private var image: UIImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "heic", subdirectory: "OnboardingPreview") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            }
        }
        .modifier(OnboardingEntrance(delay: delay, initialX: initialX))
        .accessibilityHidden(true)
    }
}

private struct OnboardingEntrance: ViewModifier {
    let delay: Double
    var initialX: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
        .opacity(appeared ? 1 : 0)
        .offset(x: appeared || reduceMotion ? 0 : initialX, y: appeared || reduceMotion ? 0 : 22)
        .scaleEffect(appeared || reduceMotion ? 1 : 0.97)
        .task {
            if !reduceMotion {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.7)) { appeared = true }
        }
    }
}

private struct OnboardingFullAccessPage: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @EnvironmentObject private var settings: AppSettingsLibrary
    @ScaledMetric(relativeTo: .title) private var headingSize: CGFloat = 36
    @ScaledMetric(relativeTo: .body) private var benefitSize: CGFloat = 16
    @State private var feedback: FullAccessResult?
    @State private var operation: Task<Void, Never>?
    let onFinished: (AppAnalytics.Option) -> Void
    private var isChinese: Bool { settings.isChinese }
    private var canLeave: Bool { !settings.isStoreOperationInProgress || settings.isRestoringFullAccess }

    var body: some View {
        let layout = verticalSizeClass == .compact
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))
        layout {
            content
            purchaseArea
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(verticalSizeClass == .compact ? 0 : 1)
        }
        .task { await settings.loadFullAccessProduct() }
        .onChange(of: settings.hasFullAccess) { _, owns in
            if owns { onFinished(.unlocked) }
        }
        .onDisappear {
            operation?.cancel()
            operation = nil
        }
        .alert(item: $feedback) { result in
            Alert(title: Text(result.onboardingMessage(settings)), dismissButton: .default(Text(settings.text("好", "OK"))))
        }
    }

    private var content: some View {
        // Keep the purchase controls reachable even when the benefits need extra lines.
        ViewThatFits(in: .vertical) {
            introduction(compact: false, spacing: 12)
            introduction(compact: true, spacing: 9)
            introduction(compact: true, spacing: 6, fontScale: 0.9)
            ScrollView {
                introduction(compact: true, spacing: 9)
            }
        }
        .padding(.horizontal, FullAccessButton.horizontalInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func introduction(compact: Bool, spacing: CGFloat, fontScale: CGFloat = 1) -> some View {
        VStack(spacing: compact ? 16 : 24) {
            introductionHeader(compact: compact)
            VStack(spacing: spacing) {
                ForEach(Array(FullAccessBenefit.all.enumerated()), id: \.element.id) { index, item in
                    FullAccessBenefitRow(item: item, fontSize: benefitSize * fontScale, compact: compact)
                        .modifier(OnboardingEntrance(delay: 0.08 * Double(index)))
                }
            }
            .padding(.horizontal, compact ? 6 : 12)
        }
        .padding(.vertical, 8)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func introductionHeader(compact: Bool) -> some View {
        VStack(spacing: compact ? 5 : 8) {
            Image("CalendarIcon-calendar-Candidate")
                .renderingMode(.template).resizable().scaledToFit()
                .foregroundStyle(CalendarPalette.vermilion)
                .frame(width: compact ? 34 : 42, height: compact ? 34 : 42)
                .accessibilityHidden(true)
            (
                Text(settings.text("解锁", "Unlock ")).foregroundColor(CalendarPalette.ink)
                + Text(settings.text("完整日历", "Your full calendar")).foregroundColor(CalendarPalette.vermilion)
            )
            .font(CalendarTypography.font(isChinese ? .chineseTitle : .englishQuote,
                                          size: headingSize * (compact ? 0.86 : 1) * (isChinese ? 1 : 0.8)))
            .minimumScaleFactor(0.82)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            Text(settings.text("一次买断，永久使用", "One purchase. Yours for life."))
                .font(CalendarTypography.font(isChinese ? .chineseTitle : .englishQuote, size: compact ? 17 : 19))
                .foregroundStyle(CalendarPalette.secondaryInk)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 10)
        .padding(.vertical, compact ? 12 : 18)
        .frame(maxWidth: .infinity)
        .background(CalendarPalette.paper.opacity(0.55))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(CalendarPalette.vermilion, lineWidth: 1))
        .modifier(OnboardingEntrance(delay: 0))
    }

    private var purchaseArea: some View {
        VStack(spacing: 6) {
            Text(settings.text("一次买断 · 365 页经典与小组件每日插画语录", "One-time purchase · 365 pages & daily widget art and quotes"))
                .font(CalendarTypography.font(isChinese ? .chineseBody : .englishQuote, size: 13))
                .foregroundStyle(CalendarPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Text(price)
                .font(CalendarTypography.font(settings.fullAccessProduct == nil ? (isChinese ? .chineseBody : .englishQuote) : .date,
                                              size: settings.fullAccessProduct == nil ? 18 : 40))
                .foregroundStyle(CalendarPalette.ink)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("onboarding.price")
            FullAccessButton(
                title: purchaseTitle,
                unlocked: settings.hasFullAccess,
                isProcessing: settings.isStoreOperationInProgress,
                emphasized: !settings.hasFullAccess && !settings.isStoreOperationInProgress &&
                    (settings.fullAccessProduct != nil || settings.isFullAccessProductUnavailable),
                action: purchase
            )
            .disabled(settings.isStoreOperationInProgress ||
                      (!settings.hasFullAccess && settings.fullAccessProduct == nil && !settings.isFullAccessProductUnavailable))
            .accessibilityIdentifier("onboarding.purchase")
            if !settings.hasFullAccess {
                Button(settings.text("先免费使用", "Continue for Free")) { onFinished(.free) }
                    .font(CalendarTypography.font(isChinese ? .chineseBody : .englishQuote, size: 15))
                    .foregroundStyle(CalendarPalette.secondaryInk.opacity(0.85))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(!canLeave)
                    .accessibilityIdentifier("onboarding.free")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { links }
                VStack(spacing: 8) { links }
            }
            .font(CalendarTypography.font(isChinese ? .chineseBody : .englishQuote, size: 12))
            .foregroundStyle(CalendarPalette.secondaryInk)
        }
        .padding(.horizontal, verticalSizeClass == .compact ? 8 : FullAccessButton.horizontalInset)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background { OnboardingPaper() }
    }

    @ViewBuilder private var links: some View {
        Button(action: restore) {
            Text(settings.text("恢复购买", "Restore Purchases"))
                .frame(minHeight: 44)
        }
            .disabled(settings.isStoreOperationInProgress)
            .accessibilityIdentifier("onboarding.restore")
        NavigationLink {
            LegalDocumentPage(document: .purchase, source: .onboarding).toolbar(.visible, for: .navigationBar)
        } label: { Text(settings.text("购买协议", "Purchase Terms")).frame(minHeight: 44) }
        NavigationLink {
            LegalDocumentPage(document: .privacy, source: .onboarding).toolbar(.visible, for: .navigationBar)
        } label: { Text(settings.text("隐私政策", "Privacy Policy")).frame(minHeight: 44) }
    }

    private var price: String {
        if settings.hasFullAccess { return settings.text("已永久解锁", "Full Access Unlocked") }
        if let product = settings.fullAccessProduct { return product.displayPrice }
        return settings.text(settings.isFullAccessProductUnavailable ? "暂时无法获取价格" : "正在获取价格…",
                             settings.isFullAccessProductUnavailable ? "Price unavailable" : "Loading price…")
    }

    private var purchaseTitle: String {
        if settings.hasFullAccess { return settings.text("开始使用", "Get Started") }
        if settings.isStoreOperationInProgress {
            return settings.text(settings.isRestoringFullAccess ? "正在恢复购买…" : "正在处理…",
                                 settings.isRestoringFullAccess ? "Restoring…" : "Processing…")
        }
        if settings.isFullAccessProductUnavailable { return settings.text("重试", "Retry") }
        return settings.text("永久解锁", "Unlock for Life")
    }

    private func purchase() {
        guard operation == nil, !settings.isStoreOperationInProgress else { return }
        if settings.hasFullAccess { onFinished(.unlocked); return }
        operation = Task {
            if settings.fullAccessProduct == nil {
                AppAnalytics.log(.productRetry, paywall: .onboarding)
                await settings.loadFullAccessProduct()
            } else {
                handle(await settings.purchaseFullAccess(from: .onboarding))
            }
            operation = nil
        }
    }

    private func restore() {
        guard operation == nil, !settings.isStoreOperationInProgress else { return }
        operation = Task {
            let result = await settings.restoreFullAccess(from: .onboarding)
            guard !Task.isCancelled else { return }
            operation = nil
            handle(result)
        }
    }

    private func handle(_ result: FullAccessResult) {
        switch result {
        case .unlocked: onFinished(.unlocked)
        case .cancelled: break
        default: feedback = result
        }
    }
}

private extension FullAccessResult {
    @MainActor
    func onboardingMessage(_ settings: AppSettingsLibrary) -> String {
        switch self {
        case .pending: settings.text("购买待批准，完成后将自动解锁。", "Purchase pending. Full Access unlocks once approved.")
        case .nothingToRestore: settings.text("未找到可恢复的购买。", "No purchase was found to restore.")
        case .verificationFailed: settings.text("暂时无法确认购买权益。", "Your purchase could not be verified.")
        case .purchaseFailed: settings.text("购买未能完成，请重试。", "The purchase could not be completed. Please try again.")
        case .restoreFailed: settings.text("恢复购买失败，请重试。", "Purchases could not be restored. Please try again.")
        case .restorePending: settings.text("Apple 仍在同步购买记录。你可以先进入 App，权益将在完成后更新。", "Apple is still syncing purchases. You can continue to the app while it finishes.")
        case .unlocked, .cancelled: ""
        }
    }
}

private struct OnboardingProgress: View {
    let page: OnboardingStep
    var body: some View {
        HStack(spacing: 10) {
            ForEach(OnboardingStep.allCases, id: \.self) { index in
                Circle().fill(index == page ? CalendarPalette.vermilion : CalendarPalette.secondaryInk.opacity(0.27))
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(page.rawValue + 1) / \(OnboardingStep.allCases.count)"))
    }
}

private struct OnboardingPrimaryButton: ButtonStyle {
    @EnvironmentObject private var settings: AppSettingsLibrary
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .headline) private var titleSize: CGFloat = 23
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(CalendarTypography.font(settings.isChinese ? .chineseTitle : .englishQuote, size: titleSize))
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(CalendarPalette.vermilion.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .opacity(isEnabled ? 1 : 0.55)
    }
}

private struct OnboardingPaper: View {
    var body: some View {
        Color("LaunchPaper").overlay {
            Image(decorative: "CalendarPaperIvoryCandidate").resizable().scaledToFill().opacity(0.16)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}


#endif
