import SwiftUI
import LeeoKit

@main
struct JapanTransitApp: App {
    /// 처음 연 사람에게만 안내를 띄운다. 그동안 앱 화면(감사 인사 같은 첫 실행 알림 포함)은 아직 만들지 않는다.
    @State private var showOnboarding = Onboarding.shouldShow()

    init() {
        // 켤 때마다 죽는지 센다. 두 번 연속이면 이번에는 이어 보던 안내를 건너뛴다(→ AppLaunch)
        AppLaunch.crashGuard.beginLaunch()
        // 맨 먼저: 백업 금고(예약된 복원 · 업데이트 직전 백업) · 실행 횟수 · 크래시 진단 · 사용 통계
        LeeoKit.bootstrap(JapanTransitSpec.self)
        // 숨은 기능(흔들어 카메라 열기)을 한 번 알려 줄 팁
        AppTips.configure()
        // 애플 워치에 지금 열차를 보낼 길을 연다
        WatchLink.shared.activate()
    }

    /// `-systemTextSize` 로 켜면 바닥 없이 시스템 글자 크기를 그대로 따른다 — 접근성 점검이 글자가
    /// 크기 설정을 따라 커지는지 볼 수 있게 한다(바닥이 있으면 작은 크기들이 다 같아 보인다).
    private static var smallestText: DynamicTypeSize {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-systemTextSize") { return .xSmall }
        #endif
        return .xxLarge
    }

    /// App Store 심사 그림용: `-reviewShot <상품 ID>` 로 켜면 요금제 화면을 바로 연다.
    private static var reviewShot: Bool {
        #if DEBUG
        UserDefaults.standard.string(forKey: "reviewShot") != nil
        #else
        false
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if Self.reviewShot {
                    ProPaywall()
                } else if showOnboarding {
                    OnboardingView { completed in
                        UserDefaults.standard.set(true, forKey: Onboarding.seenKey)
                        Onboarding.track(completed: completed)
                        withAnimation(.easeInOut(duration: 0.35)) { showOnboarding = false }
                    }
                    .transition(.opacity)
                } else {
                    RootView()
                }
            }
                // 3초 살아 있으면 무사히 뜬 것
                .onAppear { AppLaunch.crashGuard.markLaunchSucceededAfterSurvivalDelay() }
                // 글자를 늘 크게: 기본이 xxLarge, 사용자가 더 키우면 그대로 따른다
                .dynamicTypeSize(Self.smallestText...)
                // 아이폰 듀오: 접힘을 재서 아래로 흘리고, 시트 · 알림창이 접힌 선을 비키게 한다.
                .foldAware()
                // 산 요금제를 읽고 상품과 팁을 불러온다
                .task { await Pro.store.loadProducts() }
                // 아이폰 검색에 역 이름을 싣는다 (→ StationSpotlight)
                .task(priority: .utility) { await StationSpotlight.refresh() }
        }
    }
}

/// 켤 때 하는 무거운 일은 이어 보던 길 안내를 되살리는 것 하나다(→ TripSession.restore).
/// 저장된 안내 때문에 켤 때마다 죽으면(연속 두 번) 다음 실행은 세이프 모드: 그 안내를 버리고 빈 길찾기로 연다.
/// 세이프 모드로 무사히 뜨면 그다음부터는 평소대로.
enum AppLaunch {
    static let crashGuard = LeeoCrashLoopGuard(name: "app", defaults: .standard)
    static var isSafeMode: Bool { crashGuard.isInSafeMode }
}

struct RootView: View {
    private enum Tab { case planner, lines }
    // `-linesTab` 으로 노선 탭에서 연다 (스크린샷용)
    @State private var tab = ProcessInfo.processInfo.arguments.contains("-linesTab") ? Tab.lines : Tab.planner
    @Bindable private var router = TransitRouter.shared
    @Bindable private var trip = TripSession.shared

    var body: some View {
        TabView(selection: $tab) {
            PlannerView()
                .foldTabBarRoom()
                .tabItem { Label("길찾기", systemImage: Self.plannerSymbol) }
                .tag(Tab.planner)
            LinesView()
                .foldTabBarRoom()
                .tabItem { Label("노선", systemImage: "tram.fill") }
                .tag(Tab.lines)
        }
        // 아이폰 듀오를 펴면 시스템 탭바 대신 고르는 쪽 판 바닥에 막대가 선다.
        .foldTabBar(items: [
            .init(value: Tab.planner, title: String(localized: "길찾기"), symbol: Self.plannerSymbol),
            .init(value: Tab.lines, title: String(localized: "노선"), symbol: "tram.fill"),
        ], selected: tab) { tab = $0 }
        .tint(Theme.indigo)
        // Siri 로 길찾기를 시작하면 길찾기 탭으로 (→ TransitIntents.swift)
        .onChange(of: router.showPlannerRequest) { tab = .planner }
        // 모든 사용자가 한 번은 감사를 받는다
        .leeoCelebrations(appName: JapanTransitSpec.displayName)
        // 보낸 의견에 답장이 오면 앱을 열 때 알려 준다
        .leeoFeedbackReplyNotice(JapanTransitSpec.self)
        // 열차를 확인하고 탄 뒤 즐겁게 쓰는지 한 번 묻는다 (만족 → 리뷰, 아쉬움 → 의견)
        .leeoSatisfactionCheck(JapanTransitSpec.self)
        // 길 안내 중이면 어디서든 그 화면을 다시 띄운다 (앱을 다시 열거나 알림을 눌러도)
        .fullScreenCover(isPresented: $trip.isShowing) { GuideView().foldConfined() }
    }

    private static let plannerSymbol = "point.topleft.down.to.point.bottomright.curvepath"
}

#Preview {
    RootView()
}
