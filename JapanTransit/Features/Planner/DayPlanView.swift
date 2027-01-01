import SwiftUI
import LeeoKit

/// 하루 일정 화면: 갈 곳이 차례로 서고, 다음에 갈 곳 한 줄에만 단추가 있다.
struct DayPlanView: View {
    @Bindable private var store = DayPlanStore.shared
    @AppStorage(Region.homeKey) private var home = Region.tokyo.id
    @AppStorage(FareBasis.key) private var fareBasis = FareBasis.ticket
    /// 날짜마다 일정 따로 미리 써 보기 (기본 꺼짐)
    @AppStorage(LeeoPreview.key("dayplan.days")) private var daysOn = false
    @State private var isPicking = false
    @State private var showsPro = false
    @ObservedObject private var pro = Pro.store
    /// 줄마다 그곳까지 가는 첫 번째 길. 길 찾기가 무거워 일정이 바뀔 때만 다시 찾는다.
    @State private var routes: [UUID: Route] = [:]

    private let network = RailNetwork.shared
    private var plan: DayPlan { store.plan }

    var body: some View {
        List {
            Section {
                ForEach(Array(plan.stops.enumerated()), id: \.element.id) { index, stop in
                    row(stop, index: index)
                }
                .onDelete { store.plan.remove(at: $0) }
                .onMove { store.plan.move(from: $0, to: $1) }
                Button { if Pro.canAddStop(to: plan) { isPicking = true } else { showsPro = true } } label: {
                    Label(plan.stops.isEmpty ? "출발역 고르기" : "갈 곳 더하기", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold))
                        .frame(minHeight: 44)
                }
            } footer: {
                PaperHeader(plan.stops.isEmpty
                            ? String(localized: "출발역부터 갈 곳을 차례로 넣으면 한 곳씩 이어서 안내해요")
                            : total)
            }
            if plan.isFinished {
                Section {
                    Label("오늘 일정을 다 돌았어요", systemImage: "checkmark.circle.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Button("새 일정 만들기") { withAnimation { store.plan = DayPlan() } }
                        .font(.body)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle(daysOn ? Text("\(store.day + 1)일째") : Text("하루 일정"))
        .toolbarTitleMenu { if daysOn { dayMenu } }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar { if plan.stops.count > 1 { EditButton() } }
        .sheet(isPresented: $isPicking) {
            StationPickerView(purpose: plan.stops.isEmpty ? .departure : .arrival, region: home) { store.plan.add($0.id) }
        }
        .sheet(isPresented: $showsPro) { ProPaywall(lead: .dayPlan) }
        .task(id: "\(plan.stops.map(\.place))\(fareBasis.rawValue)") { findRoutes() }
    }

    /// 제목을 누르면 날을 고르고, 더하고, 지운다.
    @ViewBuilder
    private var dayMenu: some View {
        Picker("날 고르기", selection: $store.day) {
            ForEach(0..<store.dayCount, id: \.self) { Text("\($0 + 1)일째").tag($0) }
        }
        Button("다음 날 더하기", systemImage: "plus") { store.addDay() }
        if store.dayCount > 1 {
            Button("이 날 지우기", systemImage: "trash", role: .destructive) { store.removeDay() }
        }
    }

    private func row(_ stop: DayPlan.Stop, index: Int) -> some View {
        let isNext = stop.id == plan.next?.id
        let isPast = index < plan.hereIndex || plan.isFinished
        let place = network.place(stop.place)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: symbol(isPast: isPast, isHere: index == plan.hereIndex))
                    .foregroundStyle(isPast ? Theme.inkSoft : Theme.indigo)
                    .accessibilityLabel(isPast ? Text("지나온 곳") : index == plan.hereIndex ? Text("지금 있는 역") : Text("갈 곳"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(place?.name ?? stop.place)
                        .font(.body.weight(.bold))
                        .foregroundStyle(isPast ? Theme.inkSoft : Theme.ink)
                    if index > 0, !isPast, index != plan.hereIndex {
                        Text(routes[stop.id].map(detail) ?? String(localized: "열차로 잇는 길이 없어요"))
                            .font(.body)
                            .foregroundStyle(Theme.inkSoft)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            if isNext { action(stop) }
        }
        .padding(.vertical, 4)
    }

    private func symbol(isPast: Bool, isHere: Bool) -> String {
        isPast ? "checkmark.circle.fill" : isHere ? "smallcircle.filled.circle" : "mappin.circle.fill"
    }

    /// 길이 있으면 안내를 시작하고, 걸어갈 곳이면 도착했다고만 알려 받는다.
    @ViewBuilder
    private func action(_ stop: DayPlan.Stop) -> some View {
        Group {
            if let route = routes[stop.id] {
                Button("안내 시작") {
                    LeeoAnalyticsCenter.track(.custom(name: "dayplan_leg_started", parameters: [:]))
                    TripSession.shared.start(route, planStop: stop.id)
                }
            } else {
                Button("도착했어요") { withAnimation { store.plan.arrive(at: stop.id) } }
            }
        }
        .font(.body.weight(.bold))
        .buttonStyle(.borderedProminent)
        .tint(Theme.indigoFill)
        .controlSize(.large)
    }

    private func detail(_ route: Route) -> String {
        var parts = [String(localized: "약 \(route.estimatedMinutes)분")]
        if route.transferCount > 0 { parts.append(String(localized: "환승 \(route.transferCount)번")) }
        if let yen = route.fare?.yen { parts.append(String(localized: "\(yen)엔")) }
        return parts.joined(separator: " · ")
    }

    /// 남은 구간을 더한 시간. 요금은 모든 구간의 값을 알 때만 더한다(→ Fares: 틀린 금액보다 없는 편이 낫다).
    private var total: String {
        let left = plan.stops.dropFirst(plan.hereIndex + 1)
        let found = left.compactMap { routes[$0.id] }
        guard !found.isEmpty else { return "" }
        var parts = [String(localized: "남은 열차 시간 약 \(found.map(\.estimatedMinutes).reduce(0, +))분")]
        let fares = found.compactMap { $0.fare?.yen }
        if fares.count == left.count { parts.append(String(localized: "\(fares.reduce(0, +))엔")) }
        return parts.joined(separator: " · ")
    }

    private func findRoutes() {
        let planner = RoutePlanner(network: network)
        routes = Dictionary(uniqueKeysWithValues: zip(plan.stops, plan.stops.dropFirst()).compactMap { from, to in
            planner.routes(from: from.place, to: to.place).first.map { (to.id, $0) }
        })
    }
}
