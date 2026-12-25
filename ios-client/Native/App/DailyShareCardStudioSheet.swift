#if os(iOS)
import CalendarCore
import SwiftUI
import UIKit

struct DailyShareCardStudioSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ScaledMetric(relativeTo: .subheadline) private var templateTitleSize: CGFloat = 14
    @EnvironmentObject private var settings: AppSettingsLibrary
    @EnvironmentObject private var quoteLibrary: UserQuoteLibraryStore

    let content: DailyContentPack
    let date: CalendarDate
    let source: AppAnalytics.Source
    var onShared: (() -> Void)? = nil

    @State private var selectedTemplate: ShareCardTemplate = .classicRing
    @State private var hidesWatermark = false
    @State private var includesPersonalNote = true
    @State private var previewImage: UIImage?
    @State private var isExporting = false
    @State private var shareRequest: ShareRequest?
    @State private var showsPaywall = false
    @State private var pendingExportAfterUnlock = false
    @State private var toastMessage: String?

    private var page: ArtworkPage? { DailyArtworkCatalog.page(contentID: content.id) }
    private var savedNote: String { quoteLibrary.note(for: content.id) }
    private var effectiveNote: String? {
        selectedTemplate == .editorialDigest && includesPersonalNote && !savedNote.isEmpty ? savedNote : nil
    }

    private var card: AppAnalytics.Card {
        .init(template: selectedTemplate, hidesWatermark: hidesWatermark)
    }

    private var requiresUnlockForSelection: Bool {
        !settings.hasFullAccess && (selectedTemplate.requiresFullAccess || hidesWatermark)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                previewStage
                templateStrip
                optionToggles
                primaryActionButton
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .background(CalendarPalette.appBackground.ignoresSafeArea())
            .navigationTitle(locale.calendarText("日签工坊", "Share Card Studio"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(locale.calendarText("关闭", "Close")) { dismiss() }
                }
            }
            .tint(CalendarPalette.vermilion)
        }
        .onChange(of: selectedTemplate) { _, _ in
            AppAnalytics.log(.templateSelected, source: source, card: card)
        }
        .onChange(of: hidesWatermark) { _, _ in
            AppAnalytics.log(.watermarkChanged, source: source, card: card)
        }
        .onChange(of: includesPersonalNote) { _, value in
            AppAnalytics.log(.reflectionChanged, source: source, enabled: value, card: card)
        }
        .task(id: content.id) {
            guard let page else { return }
            previewImage = await ArtworkPageImages.previewImage(page)
        }
        .fullScreenCover(isPresented: $showsPaywall, onDismiss: finishPaywall) {
            NavigationStack { paywall }
        }
        .sheet(item: $shareRequest) { request in
            ActivityShareSheet(
                activityItems: request.activityItems,
                onSaveToPhotos: {
                    toastMessage = locale.calendarText("已保存到相册", "Saved to Photos")
                },
                onCompleted: { activity in
                    AppAnalytics.log(.dailyCardShared, source: source,
                                     option: activity == .saveToCameraRoll ? .photos : .other, card: card)
                    if activity != .saveToCameraRoll {
                        toastMessage = locale.calendarText("已分享日签", "Share card sent")
                    }
                    CalendarReviewPolicy.markDelightMoment()
                    onShared?()
                }
            )
        }
        .overlay(alignment: .bottom) {
            if let toastMessage {
                Text(toastMessage)
                    .font(CalendarTypography.font(.chineseBody, size: 14))
                    .foregroundStyle(CalendarPalette.paper)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(CalendarPalette.ink.opacity(0.90), in: Capsule())
                    .padding(.bottom, 92)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .task(id: toastMessage) {
            guard toastMessage != nil else { return }
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeOut(duration: 0.16)) { toastMessage = nil }
        }
    }

    private var paywall: some View {
        let context = AppAnalytics.Paywall(scene: .shareCardStudio, entry: card.entry, source: source, card: card)
        #if DEBUG
        return V2LifetimePaywallView(context: context, onMockPurchase: {
            settings.mockIAP = true
            finishPaywall()
        })
        #else
        return V2LifetimePaywallView(context: context)
        #endif
    }

    private var previewStage: some View {
        GeometryReader { geometry in
            let ratio = selectedTemplate.aspectRatio
            let maxPreviewHeight = max(120, geometry.size.height)
            let fittedHeight = min(maxPreviewHeight, geometry.size.width / ratio)
            let fittedWidth = fittedHeight * ratio
            let scale = fittedWidth / selectedTemplate.canvasWidth

            Color.clear
                .frame(width: fittedWidth, height: fittedHeight)
                .overlay {
                    DailyShareCardCanvas(
                        page: page,
                        image: previewImage,
                        content: content,
                        date: date,
                        template: selectedTemplate,
                        hidesWatermark: hidesWatermark,
                        personalNote: effectiveNote
                    )
                    .environment(\.locale, locale)
                    .scaleEffect(scale)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(CalendarPalette.paperEdge.opacity(0.65), lineWidth: 1)
                )
                .shadow(color: CalendarPalette.ink.opacity(0.16), radius: 14, x: 0, y: 7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private var templateStrip: some View {
        if dynamicType.isAccessibilitySize {
            ScrollView(.horizontal, showsIndicators: false) {
                templateButtons.fixedSize(horizontal: true, vertical: false)
            }
        } else {
            templateButtons
        }
    }

    private var templateButtons: some View {
        HStack(spacing: 7) {
            ForEach(ShareCardTemplate.allCases) { template in
                let isSelected = selectedTemplate == template
                let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selectedTemplate = template
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text(template.title(locale: locale))
                            .font(CalendarTypography.font(locale.calendarIsChinese ? .chineseTitle : .englishTitle,
                                                          size: templateTitleSize))
                            .foregroundStyle(isSelected ? .white : CalendarPalette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                        HStack(spacing: 4) {
                            Image(systemName: template == .minimalSquare ? "square" : "rectangle.portrait")
                                .accessibilityHidden(true)
                            Text(template == .minimalSquare ? "1:1" : "3:4")
                                .monospacedDigit()
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(isSelected ? .white.opacity(0.92) : CalendarPalette.secondaryInk)
                    }
                    .padding(.horizontal, dynamicType.isAccessibilitySize ? 12 : 4)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(isSelected ? CalendarPalette.vermilion : CalendarPalette.paper, in: shape)
                    .overlay(shape.strokeBorder(isSelected ? .clear : CalendarPalette.paperEdge.opacity(0.7), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .accessibilityHint(template.subtitle(locale: locale))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var optionToggles: some View {
        VStack(spacing: 8) {
            Toggle(isOn: $hidesWatermark) {
                HStack(spacing: 6) {
                    Text(locale.calendarText("隐藏底部推广水印", "Hide Bottom Watermark"))
                        .font(CalendarTypography.font(.chineseBody, size: 14.5))
                        .foregroundStyle(CalendarPalette.ink)
                    if !settings.hasFullAccess {
                        Text(locale.calendarText("永久解锁", "Unlock"))
                            .font(CalendarTypography.font(.chineseBody, size: 11))
                            .foregroundStyle(CalendarPalette.vermilion)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(CalendarPalette.vermilion.opacity(0.12), in: Capsule())
                    }
                }
            }

            if selectedTemplate == .editorialDigest && !savedNote.isEmpty {
                Divider()
                Toggle(isOn: $includesPersonalNote) {
                    Text(locale.calendarText("附带我的感悟批注", "Include My Reflection"))
                        .font(CalendarTypography.font(.chineseBody, size: 14.5))
                        .foregroundStyle(CalendarPalette.ink)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(CalendarPalette.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CalendarPalette.paperEdge.opacity(0.55), lineWidth: 0.8))
    }

    private var primaryActionButton: some View {
        Button {
            AppAnalytics.log(.cardExportTapped, source: source, card: card)
            if requiresUnlockForSelection {
                pendingExportAfterUnlock = true
                showsPaywall = true
            } else {
                exportAndShare()
            }
        } label: {
            HStack(spacing: 8) {
                if isExporting {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: requiresUnlockForSelection ? "crown.fill" : "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                }
                Text(requiresUnlockForSelection
                     ? locale.calendarText("永久解锁并分享日签", "Unlock & Share Card")
                     : locale.calendarText("分享 / 保存高清日签", "Share / Save Card"))
                    .font(CalendarTypography.font(.chineseTitle, size: 18))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(CalendarPalette.vermilion, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isExporting)
    }

    private func finishPaywall() {
        let shouldExport = pendingExportAfterUnlock
        pendingExportAfterUnlock = false
        if shouldExport && settings.hasFullAccess {
            exportAndShare()
        }
    }

    private func exportAndShare() {
        guard !isExporting else { return }
        isExporting = true
        Task {
            defer { isExporting = false }
            await Task.yield()
            if let url = try? DailyShareCardExporter.export(
                content: content,
                date: date,
                template: selectedTemplate,
                hidesWatermark: hidesWatermark && settings.hasFullAccess,
                personalNote: effectiveNote,
                locale: locale
            ) {
                AppAnalytics.log(.cardPrepared, source: source, card: card)
                shareRequest = ShareRequest(activityItems: [url])
            } else {
                AppAnalytics.log(.cardFailed, source: source, card: card)
                toastMessage = locale.calendarText("生成日签失败，请稍后重试", "Could not create the share card.")
            }
        }
    }
}
#endif
