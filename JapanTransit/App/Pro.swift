import SwiftUI
import LeeoKit

/// 일본길찾기 Pro 상품. 월 2,200원 · 연 7,700원 · 평생 17,000원 (2027-01-01).
/// ⚠️ App Store Connect 와 산 사람 영수증과의 약속이다. 한 번 등록한 ID 는 바꾸지 않는다.
enum ProProduct {
    static let monthly = "com.leeo.japantransit.pro.monthly"
    static let yearly = "com.leeo.japantransit.pro.yearly"
    static let lifetime = "com.leeo.japantransit.pro.lifetime"
    /// 첫 상품이 처음 골라져 있다.
    static let all = [yearly, monthly, lifetime]
}

/// Pro 가 여는 것. 한 곳에서 한 곳으로 가는 길 찾기와 안내는 모두 무료다.
enum ProFeature: String, LeeoProFeature, CaseIterable {
    case dayPlan = "dayplan"

    /// 하루 일정에 무료로 넣는 곳의 수: 출발역과 갈 곳 하나. 길찾기 탭이 무료로 하는 일과 같다.
    static let freeStops = 2

    var leeoTitle: String { NSLocalizedString("하루 일정을 이어서 안내", comment: "Roadmap item") }
    var leeoDetail: String {
        NSLocalizedString("갈 곳을 차례로 넣어 두면 한 곳에 닿을 때마다 다음 길을 이어서 안내해요.", comment: "Roadmap item detail")
    }
    var leeoIcon: String { "list.number" }
}

@MainActor
enum Pro {
    /// 상품 · 구매 · 복원 · 권한과 팁. 앱을 여는 동안 하나만 둔다.
    static let store = LeeoStore(config: JapanTransitSpec.paywall!, unlockOverride: unlockForShots)

    /// 하루 일정에 한 곳을 더 넣을 수 있나. 이미 넣어 둔 일정은 몇 곳이든 끝까지 안내한다.
    static func canAddStop(to plan: DayPlan) -> Bool {
        store.gate.evaluate(ProFeature.dayPlan.rawValue, current: plan.stops.count).isAllowed
    }

    /// 스크린샷용: `-unlockPro` 로 켜면 Pro 로 연다.
    private static var unlockForShots: (() -> Bool?)? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-unlockPro") { return { true } }
        #endif
        return nil
    }
}

extension LeeoPlan {
    static var japanTransitPro: LeeoPlan {
        LeeoPlan(id: "pro", name: "Pro", features: ProFeature.allCases.map { .init($0) })
    }
}

/// Pro 요금제 화면. 틀은 LeeoKit 것이고 그림만 이 앱이 그린다.
struct ProPaywall: View {
    /// 막힌 자리에서 열었으면 그 기능. 설정에서 열었으면 없다.
    var lead: ProFeature?

    var body: some View {
        LeeoPaywallView<JapanTransitSpec>(leadFeature: lead, showcases: [
            LeeoShowcase(id: ProFeature.dayPlan.rawValue, title: ProFeature.dayPlan.leeoTitle,
                         detail: ProFeature.dayPlan.leeoDetail) { DayPlanArt() },
        ], onPurchased: { Task { await Pro.store.refreshEntitlements() } })
    }
}

/// 요금제 화면의 그림: 한 곳을 지나 다음 곳으로 이어지는 하루.
private struct DayPlanArt: View {
    private let places = ["上野", "浅草", "渋谷"].compactMap { RailNetwork.shared.place($0)?.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(places.enumerated()), id: \.offset) { index, name in
                HStack(spacing: 12) {
                    Image(systemName: ["checkmark.circle.fill", "smallcircle.filled.circle", "mappin.circle.fill"][index])
                        .foregroundStyle(index == 0 ? Theme.inkSoft : Theme.indigo)
                    Text(name)
                        .fontWeight(.bold)
                        .foregroundStyle(index == 0 ? Theme.inkSoft : Theme.ink)
                }
                .font(.title3)
            }
        }
        .padding(24)
        .frame(maxWidth: 280, alignment: .leading)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}
