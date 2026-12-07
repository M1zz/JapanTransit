import SwiftUI
import LeeoKit

/// 설정: 지금 있는 도시 하나를 고르면 길찾기 · 노선이 함께 따른다.
/// 팁 · 백업도 여기 모아 첫 화면을 비운다.
struct SettingsView: View {
    @AppStorage(Region.homeKey) private var region = Region.tokyo.id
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
                                Text(r.ko).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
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
                    // 판매 중인 팁이 있어야 선다
                    LeeoTipJarLink<JapanTransitSpec>(tipJar: JapanTransitSpec.tipJar)
                    NavigationLink { LeeoVaultView(appName: JapanTransitSpec.displayName) } label: {
                        Label(LeeoVaultText.entry, systemImage: "externaldrive.badge.timemachine")
                    }
                    // 말로 길을 묻고 · 내릴 때 알림을 켜는 문장 (LeeoKit)
                    NavigationLink { LeeoShortcutsView(appName: JapanTransitSpec.displayName) } label: {
                        Label(LeeoShortcutsText.entry, systemImage: "mic")
                    }
                    // 새 디자인 미리 써 보기 스위치가 여기 있다
                    NavigationLink { LeeoRoadmapView<JapanTransitSpec>() } label: {
                        Label(LeeoRoadmapText.entry, systemImage: "sparkles")
                    }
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
