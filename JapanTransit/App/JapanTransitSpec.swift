import Foundation
import LeeoKit

/// LeeoKit 계약. 켜는 것은 앱 시작의 `LeeoKit.bootstrap` 한 줄(→ JapanTransitApp):
/// 백업 금고 · 실행 횟수(리뷰 요청의 근거) · 크래시 진단 · 사용 통계. 의견 보내기는 설정의 `LeeoSupportSection`.
enum JapanTransitSpec: LeeoAppSpec {
    static let appName = "일본길찾기"
    static let developerEmail = "leeo@kakao.com"
    static let feedback = LeeoFeedbackConfig(
        containerIdentifier: "iCloud.com.Ysoup.FeedbackHub",
        appIdentifier: "com.leeo.japantransit"
    )
    static let legal = LeeoLegalConfig(
        // 영어 페이지는 docs/en/ (스토어의 en-US 페이지와 같은 주소)
        privacyURL: URL(string: AppLanguage.isKorean ? "https://m1zz.github.io/JapanTransit/privacy.html" : "https://m1zz.github.io/JapanTransit/en/privacy.html")!,
        supportURL: URL(string: AppLanguage.isKorean ? "https://m1zz.github.io/JapanTransit/support.html" : "https://m1zz.github.io/JapanTransit/en/support.html")!
    )
    /// 무료로 쓰다가 Pro 를 월 · 연 구독이나 평생으로 산다. 한 칸뿐이다 (→ Pro.swift).
    static let monetization = LeeoMonetization.freemiumSubscription(
        LeeoSubscriptionConfig(
            productIDs: ProProduct.all,
            // 자체 약관이 없으므로 애플 표준 사용권 계약(EULA)을 건다. 구독을 파는 앱의 심사 필수 항목이다.
            termsURL: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!,
            gate: LeeoGatePolicy(
                freeLimits: [ProFeature.dayPlan.rawValue: ProFeature.freeStops],
                tiers: [LeeoTier(id: "pro", name: "Pro", productIDs: ProProduct.all,
                                 features: Set(ProFeature.allCases.map(\.rawValue)))]),
            // 팁: 소모성 상품 셋, 작은 것부터. ⚠️ 기능을 여는 상품이 아니다.
            tipJar: LeeoTipJarConfig(productIDs: [
                "com.leeo.japantransit.tip.small",
                "com.leeo.japantransit.tip.medium",
                "com.leeo.japantransit.tip.large",
            ])))
    /// 익명 사용 통계 — 하루 한 번 연 날 · 사용현황을 피드백 허브로 (→ LeeoKit.bootstrap)
    static let analytics: any LeeoAnalytics = LeeoUsageAnalytics(spec: JapanTransitSpec.self)
    /// 앞으로 만들 것 (설정 ▸ 앞으로 만들 기능). 사용자가 기다릴 만한 것만 적는다.
    static var roadmap: [LeeoRoadmapItem] {[
        // 새 디자인 미리 써 보기 (기본 꺼짐, → NewDesign). 모두에게 낼 때 이 줄과 옛 짜임 가지를 지운다.
        .newDesign(),
        // 다음 배포에서 Pro 로 나간다. 내보낼 때 .shipped("버전") 으로 옮긴다.
        .init(id: "dayplan", status: .building,
              title: NSLocalizedString("하루 일정을 이어서 안내", comment: "Roadmap item"),
              detail: NSLocalizedString("갈 곳을 차례로 넣어 두면 한 곳에 닿을 때마다 다음 길을 이어서 안내해요.", comment: "Roadmap item detail")),
        // 미리 써 보기 (기본 꺼짐, → DayPlanView). 정식으로 낼 때 Pro 에 둔다.
        .init(id: "dayplan.days", status: .building,
              title: NSLocalizedString("여행 날짜마다 일정 따로", comment: "Roadmap item"),
              detail: NSLocalizedString("며칠 치 일정을 미리 짜 두고 그날 것만 꺼내 안내받아요.", comment: "Roadmap item detail"),
              preview: true),
        .init(id: "fares.tokyo.subway", status: .shipped("2026.53.1"),
              title: NSLocalizedString("도쿄 지하철과 JR 요금을 금액으로", comment: "Roadmap item"),
              detail: NSLocalizedString("도쿄메트로, 도에이, 수도권 JR로 가는 길마다 요금을 보여 드려요.", comment: "Roadmap item detail")),
        .init(id: "sign.alight", status: .shipped("2026.53.1"),
              title: NSLocalizedString("여기서 내려도 되는지 비춰서 확인", comment: "Roadmap item"),
              detail: NSLocalizedString("타고 가는 동안 역 이름 표지판을 비추면 내릴지, 그대로 갈지 알려 드려요.", comment: "Roadmap item detail")),
        .init(id: "fares.more", status: .planned,
              title: NSLocalizedString("사철과 다른 도시 요금도", comment: "Roadmap item"),
              detail: NSLocalizedString("도쿄의 사철과 오사카 같은 다른 도시의 요금도 차례로 넣어요.", comment: "Roadmap item detail")),
        .init(id: "lasttrain.reminder", status: .shipped("2026.51.1"),
              title: NSLocalizedString("막차 전에 알림", comment: "Roadmap item"),
              detail: NSLocalizedString("밤 10시 30분에 돌아갈 열차를 확인하라고 알려 드려요.", comment: "Roadmap item detail")),
        .init(id: "search.stations", status: .shipped("2026.51.1"),
              title: NSLocalizedString("아이폰 검색에서 역을 바로 찾아요", comment: "Roadmap item"),
              detail: NSLocalizedString("역 이름을 검색해 누르면 그 역까지 가는 길이 열려요.", comment: "Roadmap item detail")),
    ]}
    /// 팁 상품을 불러오고 끝나지 않은 팁을 세는 일은 스토어가 한다.
    @MainActor static var tipJar: LeeoTipJar { Pro.store.tipJar! }
}

/// 팁을 부탁할 만한 순간 — 카메라로 "타세요" 를 확인한 열차 수. 비출 때마다가 아니라 한 번 비추기에 한 번 센다.
enum JapanTransitTipMoments {
    static let boardedKey = "tips.boardedTrains"
    /// 확인하고 탄 열차 수. 큰 것부터.
    static let boarded = [30, 10, 3]

    /// 카메라가 "타세요" 를 처음 보여 준 때 한 번 부른다.
    static func recordBoarding() {
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: boardedKey) + 1, forKey: boardedKey)
        // 이 앱이 해낸 일 — 리뷰를 물어도 되는 때의 근거
        LeeoEngagement.shared.registerSignificantEvent()
    }

    /// 넘어선 순간, 인상적인 것부터.
    static func reached(boardedCount count: Int) -> [LeeoTipMoment] {
        boarded.filter { count >= $0 }.map { threshold in
            LeeoTipMoment(id: "boarded.\(threshold)",
                          message: String(localized: "지금까지 열차 \(count)번을 카메라로 확인하고 탔어요",
                                          comment: "Tip ask card: how many trains the person confirmed with the camera before boarding"))
        }
    }
}
