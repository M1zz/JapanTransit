import SwiftUI
import LeeoKit

/// 노선: 회사별 노선 목록과 노선마다 역 순서.
struct LinesView: View {
    private let network = RailNetwork.shared
    @AppStorage(Region.homeKey) private var region = Region.tokyo.id
    @State private var path: [RailLine] = []
    /// 아이폰 듀오를 폈을 때 결과 쪽 판에 펼친 노선. 없거나 다른 도시면 그 도시 첫 노선.
    @State private var shownLine: RailLine?
    @Environment(\.foldLayout) private var fold
    /// 다가가기: 누른 노선 줄이 그대로 그 노선의 역 순서가 된다
    @Namespace private var camera

    private var groups: [(String, [RailLine])] {
        var order: [String] = []
        var byOperator: [String: [RailLine]] = [:]
        for line in network.lines where line.regionIDs.contains(region) {
            if byOperator[line.operatorName] == nil { order.append(line.operatorName) }
            byOperator[line.operatorName, default: []].append(line)
        }
        return order.map { ($0, byOperator[$0] ?? []) }
    }

    var body: some View {
        // 아이폰 듀오를 펴면 고르는 쪽(왼쪽 · 아래)에 노선 목록, 결과 쪽(오른쪽 · 위)에 그 노선의 역 순서.
        // 접혀 있거나 보통 아이폰이면 목록만 그린다. 지금 화면 그대로.
        FoldSplitView {
            list
        } result: {
            NavigationStack {
                if let line = shown {
                    LineDetailView(line: line)
                        .id(line.id)
                }
            }
        }
        .onChange(of: fold.isUnfolded) { _, unfolded in
            // 접힌 채 보던 노선이 있으면 펴는 순간 결과 쪽으로 옮긴다.
            guard unfolded, let last = path.last else { return }
            shownLine = last
            path.removeAll()
        }
    }

    private var shown: RailLine? {
        if let shownLine, shownLine.regionIDs.contains(region) { return shownLine }
        return groups.first?.1.first
    }

    /// 노선을 누르면: 접혀 있으면 밀어 넣고, 펴져 있으면 결과 쪽 판에 펼친다.
    private var linePath: Binding<[RailLine]> {
        Binding {
            path
        } set: { newPath in
            if fold.isUnfolded, newPath.count > path.count, let line = newPath.last {
                shownLine = line
            } else {
                path = newPath
            }
        }
    }

    private var list: some View {
        NavigationStack(path: linePath) {
            List {
                // 지금 도시의 사진 머리 — 사진이 있는 도시만
                if let city = Region.named(region), let photo = city.photo {
                    Section {
                        // 이름은 바로 위 제목이 말하므로 사진에는 글자를 얹지 않는다. 꾸밈이라 읽어 주지 않는다.
                        Color.clear
                            .frame(height: 150)
                            .background { Image(photo).resizable().scaledToFill() }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .accessibilityHidden(true)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                ForEach(groups, id: \.0) { name, lines in
                    Section {
                        ForEach(lines) { line in
                            NavigationLink(value: line) {
                                HStack(spacing: 14) {
                                    LineBadge(line: line, size: 34)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(line.name).font(.body.weight(.bold)).foregroundStyle(Theme.ink)
                                        Text("\(line.nameJa) · \(line.stations.count)개 역")
                                            .font(.body).foregroundStyle(Theme.inkSoft)
                                    }
                                }
                                .padding(.vertical, 2)
                                .leeoPushInSource(id: line.id, in: camera)
                            }
                            // 펼친 화면에서 결과 쪽에 열린 노선
                            .listRowBackground(fold.isUnfolded && line == shown ? Theme.indigo.opacity(0.12) : nil)
                            .accessibilityAddTraits(fold.isUnfolded && line == shown ? .isSelected : [])
                        }
                    } header: {
                        PaperHeader(name)
                    }
                }
                #if DEBUG
                Section {
                    NavigationLink {
                        BoardTestView()
                    } label: {
                        Label("전광판 시험", systemImage: "text.viewfinder")
                    }
                } header: {
                    PaperHeader("개발")
                }
                #endif
            }
            .scrollContentBackground(.hidden)
            .background(Theme.paper)
            .crispBottomEdge()
            // `-hideTabBar`: 접근성 점검이 막대에 가리는 줄 없이 목록 전체를 보게 한다 (시험용)
            .toolbar(ProcessInfo.processInfo.arguments.contains("-hideTabBar") ? .hidden : .automatic, for: .tabBar)
            // 도시는 설정에서 고른다 (길찾기 ▸ 톱니바퀴)
            .navigationTitle("\(Region.named(region)?.name ?? "") 노선")
            .navigationDestination(for: RailLine.self) { LineDetailView(line: $0).leeoPushIn(id: $0.id, in: camera) }
        }
    }
}

struct LineDetailView: View {
    let line: RailLine
    private let network = RailNetwork.shared

    var body: some View {
        List {
            if !line.skippingServices.isEmpty {
                Section {
                    ForEach(line.skippingServices, id: \.id) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            let sign = s.signWords.first ?? ""
                            Text(s.isPaid ? "\(sign) (\(s.name)) · 지정석 유료" : "\(sign) (\(s.name))")
                                .font(.subheadline.weight(.bold))
                            Text("서는 역: \(s.stops.map { network.place(line.placeID(named: $0))?.name ?? $0 }.joined(separator: ", "))")
                                .font(.caption).foregroundStyle(Theme.inkSoft)
                        }
                    }
                } header: {
                    PaperHeader("역을 건너뛰는 열차")
                }
            }
            Section {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(line.stations.enumerated()), id: \.element.code) { i, s in
                        HStack(spacing: 14) {
                            StationMark(code: s.code, color: line.swiftColor, size: 36)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(s.ja).font(.title3.weight(.bold)).foregroundStyle(Theme.ink)
                                Text(s.name).font(.caption).foregroundStyle(Theme.inkSoft)
                                TouristMarks(placeID: line.placeID(s))
                            }
                            Spacer()
                            HStack(spacing: 3) {
                                ForEach(transfers(at: s), id: \.id) { LineBadge(line: $0, size: 20) }
                            }
                        }
                        .padding(.vertical, 7)
                        // The line runs behind the marks, like a route map.
                        .background(alignment: .leading) {
                            VStack(spacing: 0) {
                                line.swiftColor.opacity(i == 0 && !line.circular ? 0 : 1)
                                line.swiftColor.opacity(i == line.stations.count - 1 && !line.circular ? 0 : 1)
                            }
                            .frame(width: 6)
                            .padding(.leading, 15)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .listRowBackground(Theme.card)
            } header: {
                PaperHeader(line.circular ? "순환선" : "\(line.stations.first?.name ?? "") ↔ \(line.stations.last?.name ?? "")")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
        .navigationTitle(line.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func transfers(at s: RailStation) -> [RailLine] {
        network.transferLines(at: line.placeID(s)).filter { $0.id != line.id }
    }
}
