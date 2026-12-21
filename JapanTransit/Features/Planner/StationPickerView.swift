import SwiftUI

/// 출발역을 고르는지 도착역을 고르는지. 같은 검색이라도 말이 다르다:
/// 출발이면 "지금 있는 곳 근처 역", 도착이면 "가고 싶은 곳에서 내릴 역".
enum StationPickPurpose {
    case departure, arrival

    var title: String { self == .departure ? String(localized: "출발역") : String(localized: "도착역") }
    var prompt: String {
        self == .departure ? String(localized: "지금 있는 역이나 장소 (신주쿠, 新宿, 가부키초)") : String(localized: "역이나 가고 싶은 곳 (신주쿠, 新宿, 빅사이트)")
    }
    var spotSection: String { self == .departure ? String(localized: "지금 있는 곳") : String(localized: "가고 싶은 곳") }
    var spotCaption: String { self == .departure ? String(localized: "여기서 가까운 역이에요") : String(localized: "이 역에서 내리세요") }
}

/// Search a station by Korean, Japanese, English or code, by a place you want
/// to visit (빅사이트 → 国際展示場), on a map — or pick the nearest.
struct StationPickerView: View {
    let purpose: StationPickPurpose
    let onPick: (Place) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var region: String
    @State private var mode: Mode = .list

    private enum Mode: CaseIterable {
        case list, map

        var label: LocalizedStringKey { self == .list ? "목록" : "지도" }
    }

    init(purpose: StationPickPurpose, region: String, onPick: @escaping (Place) -> Void) {
        self.purpose = purpose
        self.onPick = onPick
        _region = State(initialValue: region)
        // 스크린샷·시험용: `-pickerMap`, `-pickerQuery <말>`.
        let args = ProcessInfo.processInfo.arguments
        _mode = State(initialValue: args.contains("-pickerMap") ? .map : .list)
        if let i = args.firstIndex(of: "-pickerQuery"), i + 1 < args.count {
            _query = State(initialValue: args[i + 1])
        }
    }
    @StateObject private var location = LocationFinder()
    @AppStorage(Region.homeKey) private var home = Region.tokyo.id

    private let network = RailNetwork.shared

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .list: list
                case .map:
                    MapPickerView(region: region, purpose: purpose) { pick($0) }
                        .id(region)   // recentre when the city changes
                }
            }
            .navigationTitle(purpose.title)
            // 출발역은 대개 지금 있는 역이다. 위치 권한이 이미 있으면 열자마자 근처 역을 찾는다.
            .task {
                if purpose == .departure, location.isAuthorized, location.state == .idle { location.locate() }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Picker("보기", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { Text($0.label) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }
            }
        }
    }

    private var list: some View {
        // With a query, look in every city: someone typing 도톤보리 while 도쿄 is
        // selected still finds it. Without one, the selected city's lines: 노선 → 역.
        let spots = network.searchSpots(query)
        let places = query.isEmpty ? [] : network.search(query, preferring: region)
        return List {
            if query.isEmpty {
                Section { nearbyRow } header: {
                    if purpose == .departure { PaperHeader("지금 있는 역") }
                }
                // 도시를 먼저 고르지 않고 노선을 바로 고른다: 지금 도시 노선이 맨 위, 다른 도시는 접어 둔다
                Section {
                    ForEach(lines(in: region)) { line in
                        NavigationLink { stations(of: line) } label: { lineRow(line) }
                    }
                } header: {
                    PaperHeader("\(Region.named(region)?.name ?? "") 노선")
                }
                // 다른 도시는 지방별로 묶어 접어 둔다: 홋카이도 ▸ 삿포로 · 하코다테
                ForEach(network.regionsByArea, id: \.area) { group in
                    let others = group.regions.filter { $0.id != region }
                    if !others.isEmpty {
                        Section {
                            ForEach(others) { r in
                                DisclosureGroup {
                                    ForEach(lines(in: r.id)) { line in
                                        NavigationLink { stations(of: line) } label: { lineRow(line) }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(r.name).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                                        Text(r.ja).font(.subheadline).foregroundStyle(Theme.inkSoft)
                                    }
                                }
                            }
                        } header: {
                            PaperHeader(group.area.name)
                        }
                    }
                }
            }
            if !spots.isEmpty {
                Section {
                    ForEach(spots.prefix(5)) { spot in
                        SpotCard(spot: spot, purpose: purpose) { pick($0) }
                            .padding(.vertical, 6)
                    }
                } header: {
                    PaperHeader(purpose.spotSection)
                }
            }
            Section {
                ForEach(places) { place in
                    Button {
                        pick(place)
                    } label: {
                        row(place)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                if !places.isEmpty { PaperHeader("역") }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: purpose.prompt)
        // 결과를 훑으려고 밀면 자판이 내려가 목록이 다 보인다
        .scrollDismissesKeyboard(.immediately)
        // 역도 가고 싶은 곳도 못 찾으면 빈 목록 대신 그렇다고 말한다
        .overlay {
            if !query.isEmpty, spots.isEmpty, places.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
    }

    private func lineRow(_ line: RailLine) -> some View {
        HStack(spacing: 12) {
            LineBadge(line: line, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(line.name).font(.body.weight(.bold)).foregroundStyle(Theme.ink)
                Text("\(line.operatorName) · \(line.nameJa)").font(.caption).foregroundStyle(Theme.inkSoft)
            }
        }
    }

    /// 한 노선의 역을 사전에서 찾듯 이름순으로(ㄱ–ㅎ · A–Z). 고르는 사람은 노선 순서는 몰라도 역 이름은 안다.
    /// 노선 순서 그대로는 노선 탭의 노선도에 있다.
    private func stations(of line: RailLine) -> some View {
        var seen = Set<String>()
        let sections = line.stations
            .compactMap { network.place(line.placeID($0)) }
            .filter { seen.insert($0.id).inserted }
            .dictionarySections()
        return List {
            ForEach(sections, id: \.initial) { section in
                Section {
                    ForEach(section.places) { place in
                        Button { pick(place) } label: { row(place) }
                            .buttonStyle(.plain)
                    }
                } header: {
                    PaperHeader(section.initial)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
        .navigationTitle(line.name)
    }

    private func lines(in region: String) -> [RailLine] {
        network.lines.filter { $0.regionIDs.contains(region) }
    }

    private func pick(_ place: Place) {
        // 고른 역의 도시를 기억한다: 다음엔 그 도시 노선이 맨 위
        home = place.region
        onPick(place)
        dismiss()
    }

    private func row(_ place: Place) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if place.region != region, let r = Region.named(place.region) {
                Text(r.name).font(.caption2.weight(.bold)).foregroundStyle(Theme.indigo)
            }
            StationName(name: place.name, ja: place.ja, en: place.en, marks: place.marks)
            TouristMarks(placeID: place.id)
            if let look = network.lookalike(of: place) {
                Label(lookalikeText(look), systemImage: look.linked ? "arrow.left.arrow.right" : "exclamationmark.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(look.linked ? Theme.inkSoft : Theme.caution)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    /// "신주쿠역과 다른 역이에요 · 약 350m" — 이름이 비슷해 헷갈리는 큰 역과 구별한다.
    private func lookalikeText(_ look: RailNetwork.Lookalike) -> String {
        look.linked ? String(localized: "\(look.place.name)역과 역 안 통로로 이어진 다른 역이에요")
            : String(localized: "\(look.place.name)역과 다른 역이에요 · 약 \(look.meters)m")
    }

    @ViewBuilder private var nearbyRow: some View {
        switch location.state {
        case .found(let c):
            let near = network.nearest(latitude: c.latitude, longitude: c.longitude).prefix(3)
            if near.isEmpty {
                Label("1.5km 안에 아는 역이 없어요", systemImage: "location.slash")
                    .foregroundStyle(Theme.inkSoft)
            }
            ForEach(Array(near), id: \.place.id) { item in
                Button {
                    pick(item.place)
                } label: {
                    HStack {
                        VStack(spacing: 2) {
                            Image(systemName: "location.fill").font(.caption).foregroundStyle(Theme.indigo)
                            Text("\(Int(item.meters))m").font(.caption2.monospacedDigit()).foregroundStyle(Theme.inkSoft)
                        }
                        .frame(width: 40)
                        row(item.place)
                    }
                }
                .buttonStyle(.plain)
            }
        case .locating:
            Label("현재 위치를 찾는 중…", systemImage: "location")
                .foregroundStyle(Theme.inkSoft)
        case .denied:
            Label("설정에서 위치 권한을 켜면 가까운 역을 찾아요", systemImage: "location.slash")
                .foregroundStyle(Theme.inkSoft)
        case .idle, .failed:
            Button {
                location.locate()
            } label: {
                // 아래 노선 줄과 같은 짜임. 목록 속 Label 은 글자를 크게 하면 잘린다.
                HStack(spacing: 12) {
                    Image(systemName: "location").frame(width: 30).accessibilityHidden(true)
                    Text(location.state == .failed ? "다시 찾기: 내 근처 역" : "내 근처 역 찾기")
                }
            }
        }
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
