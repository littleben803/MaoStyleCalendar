import SwiftUI

struct StartupView: View {
    #if os(iOS)
    @EnvironmentObject private var settings: AppSettingsLibrary
    @AppStorage("onboarding.hasPresented.v1") private var hasPresentedOnboarding = false
    @State private var showsOnboarding = false
    @State private var evaluatedOnboarding = false
    #endif

    var body: some View {
        RootTabView()
            #if os(iOS)
            .fullScreenCover(isPresented: $showsOnboarding) {
                OnboardingView(initialPage: reviewPage, onPresented: {
                    hasPresentedOnboarding = true
                }, onFinished: {
                    showsOnboarding = false
                })
                .allowsHitTesting(true)
                .accessibilityHidden(false)
                .interactiveDismissDisabled()
            }
            .task {
                guard !evaluatedOnboarding else { return }
                evaluatedOnboarding = true
                var shouldPresent = !hasPresentedOnboarding
                #if DEBUG
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("--review-onboarding-language=en") { settings.debugLanguage = .english }
                if arguments.contains("--review-onboarding-language=zh") { settings.debugLanguage = .chinese }
                if arguments.contains("--review-onboarding-language=zh-Hant") { settings.debugLanguage = .traditionalChinese }
                shouldPresent = shouldPresent || settings.alwaysShowsOnboarding ||
                    arguments.contains("--review-onboarding") || reviewPage > 0
                #endif
                showsOnboarding = shouldPresent
            }
            #endif
    }

    #if os(iOS)
    private var reviewPage: Int {
        #if DEBUG
        let prefix = "--review-onboarding-page="
        guard let value = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }),
              let page = Int(value.dropFirst(prefix.count)) else { return 0 }
        return max(0, page)
        #else
        return 0
        #endif
    }
    #endif
}
