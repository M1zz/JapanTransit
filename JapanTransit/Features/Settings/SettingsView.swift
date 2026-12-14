import SwiftUI
import LeeoKit

/// 설정: 지금 있는 도시 하나를 고르면 길찾기 · 노선이 함께 따른다.
/// 팁 · 의견 보내기 · 백업도 여기 모아 첫 화면을 비운다.
struct SettingsView: View {
    @AppStorage(Region.homeKey) private var region = Region.tokyo.id
    @AppStorage(TripActivitySettings.enabledKey) private var liveActivity = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(RailNetwork.shared.regions) { r in
                        Button {
                            region = r.id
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
                    Text("지금 있는 도시")
                } footer: {
                    Text("역을 고를 때 이 도시 노선이 맨 위에 와요. 다른 도시 역을 고르면 저절로 바뀌어요")
                }

                Section {
                    Toggle("잠금화면 · 다이내믹 아일랜드", isOn: $liveActivity)
                        .font(.body)
                        .onChange(of: liveActivity) { TripSession.shared.liveActivitySettingChanged() }
                } header: {
                    Text("길 안내")
                } footer: {
                    Text("끄면 안내는 앱 안에서만 보여요. 안내 중에 잠금화면 카드의 끝내기를 눌러도 돼요")
                }

                Section {
                    // 판매 중인 팁이 있어야 선다
                    LeeoTipJarLink<JapanTransitSpec>(tipJar: JapanTransitSpec.tipJar)
                    // 새 디자인 미리 써 보기 스위치가 여기 있다
                    NavigationLink { LeeoRoadmapView<JapanTransitSpec>() } label: {
                        Label(LeeoRoadmapText.entry, systemImage: "sparkles")
                    }
                }

                // 의견 보내기 · 리뷰 · Siri와 단축어 · 정책 링크 · 백업 · 버전 (LeeoKit)
                Section {
                    LeeoSupportSection<JapanTransitSpec>()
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
