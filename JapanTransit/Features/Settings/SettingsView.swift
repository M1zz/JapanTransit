import StoreKit
import SwiftUI
import LeeoKit

/// 설정: 지금 있는 도시 하나를 고르면 길찾기 · 노선이 함께 따른다.
/// 팁 · 의견 보내기 · 백업도 여기 모아 첫 화면을 비운다.
struct SettingsView: View {
    @AppStorage(Region.homeKey) private var region = Region.tokyo.id
    @AppStorage(TripActivitySettings.enabledKey) private var liveActivity = true
    @AppStorage(TouristMode.key) private var touristMode = true
    @AppStorage(FareBasis.key) private var fareBasis = FareBasis.ticket
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                PlanSection()

                Section {
                    Picker("기본 요금", selection: $fareBasis) {
                        Label("표", systemImage: FareBasis.ticket.symbol).tag(FareBasis.ticket)
                        Label("교통카드", systemImage: FareBasis.card.symbol).tag(FareBasis.card)
                    }
                    .font(.body)
                } footer: {
                    PaperHeader("길마다 크게 보이는 금액이에요. 가장 싼 길도 이 금액으로 골라요")
                }

                // 도시를 지방별로 묶는다: 홋카이도(삿포로 · 하코다테), 간토(도쿄 · 요코하마 …)
                ForEach(RailNetwork.shared.regionsByArea, id: \.area) { group in
                    Section {
                        ForEach(group.regions) { r in
                            Button {
                                Region.move(to: r.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(r.name).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                                    Text(r.ja).font(.subheadline).foregroundStyle(Theme.inkSoft)
                                    Spacer()
                                    if r.id == region {
                                        Image(systemName: "checkmark").font(.body.weight(.bold)).foregroundStyle(Theme.indigo)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(r.id == region ? .isSelected : [])
                        }
                    } header: {
                        PaperHeader(group.area == RailNetwork.shared.regionsByArea.first?.area
                                    ? String(localized: "지금 있는 도시") + " · " + group.area.name : group.area.name)
                    } footer: {
                        if group.area == RailNetwork.shared.regionsByArea.last?.area {
                            PaperHeader("역을 고를 때 이 도시만 보여요. 다른 도시에서 출발하면 저절로 바뀌어요")
                        }
                    }
                }

                Section {
                    Toggle("관광 모드", isOn: $touristMode)
                        .font(.body)
                } footer: {
                    PaperHeader("관광지로 가려면 내려야 하는 역 옆에 그곳 이름을 보여 줘요")
                }

                Section {
                    Toggle("잠금화면 · 다이내믹 아일랜드", isOn: $liveActivity)
                        .font(.body)
                        .onChange(of: liveActivity) { TripSession.shared.liveActivitySettingChanged() }
                } header: {
                    PaperHeader("길 안내")
                } footer: {
                    PaperHeader("끄면 안내는 앱 안에서만 보여요. 안내 중에 잠금화면 카드의 끝내기를 눌러도 돼요")
                }

                Section {
                    NavigationLink { FirstRideView() } label: {
                        Label("일본 전철 처음 타기", systemImage: "figure.walk.arrival")
                    }
                }
                Section {
                    // 새 디자인 미리 써 보기 스위치가 여기 있다
                    NavigationLink { LeeoRoadmapView<JapanTransitSpec>() } label: {
                        Label(LeeoRoadmapText.entry, systemImage: "sparkles")
                    }
                }

                // 의견 보내기 · 리뷰 · Siri와 단축어 · 정책 링크 · 백업 · 버전 (LeeoKit)
                Section {
                    LeeoSupportSection<JapanTransitSpec>()
                    LeeoShareAppLink<JapanTransitSpec>()
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.paper)
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } }
            }
        }
    }
}

/// 설정 맨 위 ▸ 요금제와 응원. 줄은 LeeoKit 이 그린다.
private struct PlanSection: View {
    @ObservedObject private var store = Pro.store
    @State private var managing = false

    var body: some View {
        LeeoPlanSection<JapanTransitSpec>(tiers: ["Pro"], plan: store.hasPro ? .japanTransitPro : nil,
                                          tipJar: store.tipJar) {
            ProPaywall()
        } manage: {
            if !store.purchasedProductIDs.isDisjoint(with: [ProProduct.monthly, ProProduct.yearly]) {
                Button("구독 관리") { managing = true }
                    .manageSubscriptionsSheet(isPresented: $managing)
            }
        }
    }
}
