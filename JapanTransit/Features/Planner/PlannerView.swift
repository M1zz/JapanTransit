import SwiftUI
import LeeoKit

/// 길찾기: 출발역과 도착역을 고르면 경로를 보여 준다.
struct PlannerView: View {
    @AppStorage("planner.from") private var fromJa = ""
    @AppStorage("planner.to") private var toJa = ""
    @State private var picking: Field?
    @State private var path: [Route] = []
    /// 아이폰 듀오를 폈을 때 결과 쪽 판에 펼친 경로. 없거나 지금 경로에 없으면 첫 경로.
    @State private var shownRoute: Route?
    @Environment(\.foldLayout) private var fold

    private enum Field: String, Identifiable {
        case from, to
        var id: String { rawValue }
    }

    private let network = RailNetwork.shared
    @AppStorage(Region.homeKey) private var home = Region.tokyo.id
    @State private var showSettings = false
    @AppStorage(FareBasis.key) private var fareBasis = FareBasis.ticket
    @AppStorage(NewDesign.key) private var newDesign = false
    /// 하루 일정 미리 써 보기 (기본 꺼짐, → DayPlan)
    @AppStorage(DayPlan.previewKey) private var dayPlan = false
    @State private var showDayPlan = false
    private var from: Place? { network.place(fromJa) }
    private var to: Place? { network.place(toJa) }
    /// 출발역과 도착역을 같은 역으로 골랐는가 — 방금 고른 칸을 살짝 흔들어 알린다.
    private var sameStation: Bool { from != nil && from?.id == to?.id }

    private var routes: [Route] {
        guard let from, let to else { return [] }
        _ = fareBasis   // 설정에서 기본 요금을 바꾸면 순서와 비교도 다시 셈한다
        return RoutePlanner(network: network).routes(from: from.id, to: to.id)
    }

    var body: some View {
        // 아이폰 듀오를 펴면 고르는 쪽(왼쪽 · 아래)에 출발 · 도착과 경로 목록, 결과 쪽(오른쪽 · 위)에 고른 경로.
        // 접혀 있거나 보통 아이폰이면 고르는 쪽만 그린다. 지금 화면 그대로.
        let routes = self.routes
        FoldSplitView {
            planner
        } result: {
            NavigationStack {
                if let route = shown(in: routes) {
                    RouteDetailView(route: route)
                        .id(route)
                } else {
                    ScrollView { tips.padding(16) }
                        .background(Theme.paper.ignoresSafeArea())
                        .toolbar(.hidden, for: .navigationBar)
                }
            }
        }
        .onChange(of: fold.isUnfolded) { _, unfolded in
            // 접힌 채 보던 경로가 있으면 펴는 순간 결과 쪽으로 옮긴다.
            guard unfolded, let last = path.last else { return }
            shownRoute = last
            path.removeAll()
        }
    }

    /// 결과 쪽 판에 설 경로. 고른 것이 지금 경로에 없으면(역을 바꿨으면) 첫 경로.
    private func shown(in routes: [Route]) -> Route? {
        shownRoute.flatMap { routes.contains($0) ? $0 : nil } ?? routes.first
    }

    /// 경로를 누르면: 접혀 있으면 밀어 넣고, 펴져 있으면 결과 쪽 판에 펼친다.
    private var routePath: Binding<[Route]> {
        Binding {
            path
        } set: { newPath in
            if fold.isUnfolded, newPath.count > path.count, let route = newPath.last {
                shownRoute = route
            } else {
                path = newPath
            }
        }
    }

    private var planner: some View {
        NavigationStack(path: routePath) {
            Group {
                if newDesign { board } else { legacyPage }
            }
            // 피사계 심도: 설정 · 역 고르기 시트가 뜬 동안 길찾기 화면이 뒤로 물러난다
            .leeoDepth(showSettings || picking != nil)
            .navigationDestination(for: Route.self) { RouteDetailView(route: $0) }
            .navigationDestination(isPresented: $showDayPlan) { DayPlanView() }
            .onAppear {
                // 스크린샷·시험용: `-openFirstRoute` 로 띄우면 첫 경로를 바로 연다.
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-openFirstRoute"), path.isEmpty, let r = routes.first {
                    path = [r]
                }
                // `-openGuide <단계>` 로 첫 경로의 길 안내를 그 단계에서 연다 (스크린샷용)
                if let i = args.firstIndex(of: "-openGuide"), let r = routes.first {
                    TripSession.shared.start(r)
                    let step = i + 1 < args.count ? Int(args[i + 1]) ?? 0 : 0
                    for _ in 0..<step { TripSession.shared.next() }
                }
            }
            .task {
                // 첫 실행 안내를 "도착역 고르기" 로 마쳤으면 바로 고르게 한다.
                if TransitRouter.shared.pendingArrivalPick {
                    TransitRouter.shared.pendingArrivalPick = false
                    try? await Task.sleep(for: .milliseconds(400))
                    picking = .to
                    return
                }
                // `-openPicker` 로 도착역, `-openPickerFrom` 으로 출발역 고르기를 연다 (스크린샷용). 첫 화면이 뜬 뒤에.
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-openSettings") {   // 스크린샷용
                    try? await Task.sleep(for: .milliseconds(600))
                    showSettings = true
                    return
                }
                guard args.contains("-openPicker") || args.contains("-openPickerFrom") else { return }
                try? await Task.sleep(for: .milliseconds(600))
                picking = args.contains("-openPickerFrom") ? .from : .to
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(item: $picking) { field in
                StationPickerView(purpose: field == .from ? .departure : .arrival, region: home) { place in
                    if field == .from { fromJa = place.id } else { toJa = place.id }
                }
            }
        }
    }

    /// 지금 화면 (새 디자인 스위치가 꺼졌을 때)
    private var legacyPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                TripResumeBar()
                ticket
                if dayPlan { dayPlanRow.card() }
                if from != nil, to != nil {
                    results
                } else if !fold.isUnfolded {
                    // 펴면 결과 쪽 판에 선다.
                    tips
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: 새 짜임

    /// 새 짜임: 시스템 목록 하나. 출발 · 도착 두 줄, 그 아래 경로가 발차 안내판처럼 줄지어 선다.
    /// 제목 · 사용법 카드 · 표 모양 꾸밈은 뺐고, 바꾸기 · 설정은 위 막대로 옮겼다.
    private var board: some View {
        let routes = self.routes
        return List {
            if TripSession.shared.guide != nil, !TripSession.shared.isShowing {
                Section {
                    TripResumeBar()
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                PlannerStationRow(eyebrow: String(localized: "출발"), placeholder: String(localized: "출발역 고르기"), place: from,
                                  line: routes.first?.segments.first?.line) { picking = .from }
                    .leeoShake(trigger: fromJa, when: sameStation)
                PlannerStationRow(eyebrow: String(localized: "도착"), placeholder: String(localized: "도착역 고르기"), place: to,
                                  line: routes.first?.segments.last?.line) { picking = .to }
                    .leeoShake(trigger: toJa, when: sameStation)
            }
            if dayPlan { Section { dayPlanRow } }
            if from != nil, to != nil {
                Section {
                    if routes.isEmpty {
                        Text(emptyMessage)
                            .font(.subheadline)
                            .foregroundStyle(Theme.inkSoft)
                    } else {
                        ForEach(routes) { route in
                            NavigationLink(value: route) {
                                RouteBoardRow(route: route, label: RoutePlanner.label(for: route, in: routes), tradeoff: RoutePlanner.tradeoff(for: route, in: routes))
                            }
                            // 노선 색 띠가 줄 왼쪽 끝에 닿게
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 16))
                            .listRowBackground(fold.isUnfolded && route == shown(in: routes) ? Theme.indigo.opacity(0.12) : nil)
                            .accessibilityAddTraits(fold.isUnfolded && route == shown(in: routes) ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    withAnimation(.snappy) { swap(&fromJa, &toJa) }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .disabled(from == nil && to == nil)
                .accessibilityLabel("출발역과 도착역 바꾸기")
                // 음성 제어: 긴 이름 대신 "바꾸기" 만 말해도 된다
                .accessibilityInputLabels([Text("바꾸기"), Text("출발역과 도착역 바꾸기")])
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("설정")
            }
        }
    }

    /// 하루 일정으로 가는 한 줄. 돌고 있는 일정이 있으면 다음에 갈 곳을 함께 보인다.
    private var dayPlanRow: some View {
        Button { showDayPlan = true } label: {
            HStack(spacing: 10) {
                Label("하루 일정", systemImage: "list.number")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                if let next = DayPlanStore.shared.plan.next.flatMap({ network.place($0.place) }) {
                    Text(next.name).font(.body).foregroundStyle(Theme.inkSoft)
                }
                Image(systemName: "chevron.forward")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack {
            Text("어디로 갈까요?")
                .font(.title.weight(.heavy))
                .accessibilityAddTraits(.isHeader)
                .foregroundStyle(Theme.ink)
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("설정")
        }
        .padding(.top, 8)
    }

    // MARK: Ticket

    /// 출발·도착을 기차표(切符)처럼: 두 칸 사이에 절취선, 오른쪽에 바꾸기.
    private var ticket: some View {
        // 경로가 있으면 탈 노선 · 내릴 노선의 마크를 앞에 세운다: 같은 노선이면 같은 색 마크가 위아래로 선다.
        let route = routes.first
        return VStack(spacing: 0) {
            ticketRow(.from, place: from, eyebrow: String(localized: "출발"), highlight: route?.segments.first?.line.id)
                .background { ticketHalf(top: true, line: route?.segments.first?.line) }
            ticketRow(.to, place: to, eyebrow: String(localized: "도착"), highlight: route?.segments.last?.line.id)
                .background { ticketHalf(top: false, line: route?.segments.last?.line) }
                // 바꾸기 버튼은 두 칸의 경계에 얹는다: 줄 하나를 따로 차지하지 않고, 칸 높이가 달라도 경계를 따라간다
                .overlay(alignment: .top) { seam(perforated: route == nil) }
        }
        // 그림자는 표 모양에서만: 묶지 않으면 글자마다 회색 번짐이 생겨 대비가 떨어진다
        .compositingGroup()
        .shadow(color: Theme.ink.opacity(0.06), radius: 14, y: 6)
    }

    /// 표의 한 칸: 경로가 서면 그 칸의 노선 색으로 두르고, 가운데는 위 · 아래 칸 선이 나란히 선다.
    private func ticketHalf(top: Bool, line: RailLine?) -> some View {
        let shape = TicketHalf(top: top, closed: line != nil)
        // 바탕은 경계까지 빈틈없이 칠한다 (선만 경계에서 물러난다)
        return TicketHalf(top: top, gap: 0).fill(Theme.card)
            .overlay {
                if let line {
                    shape.stroke(line.swiftColor, lineWidth: 2)
                } else {
                    shape.stroke(Theme.hairline)
                }
            }
    }

    /// 두 칸의 경계: 경로가 없으면 절취선, 오른쪽 끝에 바꾸기 버튼.
    private func seam(perforated: Bool) -> some View {
        ZStack(alignment: .trailing) {
            if perforated {
                Perforation()
                    .stroke(Theme.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .frame(height: 1)
                    .padding(.horizontal, 18)
            }
            Button {
                withAnimation(.snappy) { swap(&fromJa, &toJa) }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Theme.indigoFill, in: Circle())
                    .overlay(Circle().stroke(Theme.card, lineWidth: 3))
            }
            .padding(.trailing, 22)
            .disabled(from == nil && to == nil)
            .accessibilityLabel("출발역과 도착역 바꾸기")
            .accessibilityInputLabels([Text("바꾸기"), Text("출발역과 도착역 바꾸기")])
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .frame(height: 0)
    }

    private func ticketRow(_ field: Field, place: Place?, eyebrow: String, highlight: String?) -> some View {
        Button {
            picking = field
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                let line = highlight.flatMap { network.line($0) }
                HStack(spacing: 6) {
                    // 출발은 동그라미, 도착은 핀: 지도에서 익숙한 모양. 탈(내릴) 노선이 서면 그 노선 색을 입는다
                    Image(systemName: field == .from ? "smallcircle.filled.circle" : "mappin.circle.fill")
                        .font(.body.weight(.bold))
                        .foregroundStyle(line?.swiftColor ?? Theme.indigo)
                        .accessibilityHidden(true)
                    if let line {
                        let name = Text(line.name).font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink)
                        // 곁에 다른 말 이름: 한국어면 영어, 영어면 표지판의 일본어.
                        // 자리가 모자라면(작은 화면 · 큰 글자) 자르지 않고 통째로 뺀다
                        let aside = AppLanguage.isKorean ? line.nameEn : line.nameJa
                        ViewThatFits(in: .horizontal) {
                            name + Text(verbatim: " \(aside)").font(.caption.weight(.medium)).foregroundStyle(Theme.inkSoft)
                            name
                        }
                        .lineLimit(1)
                    }
                }
                if let place {
                    StationName(name: place.name, ja: place.ja, en: place.en, marks: place.marks, large: true, highlight: highlight)
                } else {
                    Text(field == .from ? "출발역 고르기" : "도착역 고르기")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.inkSoft)
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
            .padding(.leading, 18)
            // 오른쪽은 바꾸기 버튼(38 + 여백 22) 자리를 비워 둔다: 노선 이름이 버튼에 가리지 않게
            .padding(.trailing, 64)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .leeoShake(trigger: field == .from ? fromJa : toJa, when: sameStation)
        .accessibilityLabel(place.map { "\(eyebrow): \($0.name)" } ?? (field == .from ? String(localized: "출발역 고르기") : String(localized: "도착역 고르기")))
        // 음성 제어: 고른 역 이름이 바뀌어도 "출발역" · "도착역" 으로 부른다
        .accessibilityInputLabels(field == .from ? [Text("출발역"), Text("출발")] : [Text("도착역"), Text("도착")])
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        let routes = self.routes   // one search per render
        if routes.isEmpty {
            Text(emptyMessage)
                .font(.subheadline)
                .foregroundStyle(Theme.inkSoft)
                .card()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(routes) { route in
                    NavigationLink(value: route) {
                        RouteSummaryCard(route: route, label: RoutePlanner.label(for: route, in: routes), tradeoff: RoutePlanner.tradeoff(for: route, in: routes))
                    }
                    .buttonStyle(.plain)
                    .foldShown(fold.isUnfolded && route == shown(in: routes))
                }
            }
        }
    }

    private var emptyMessage: String {
        guard let from, let to else { return "" }
        if from.id == to.id { return String(localized: "출발역과 도착역이 같아요") }
        if from.region != to.region {
            let a = Region.named(from.region)?.name ?? from.region, b = Region.named(to.region)?.name ?? to.region
            return String(localized: "\(a)와 \(b)는 다른 도시예요. 도시 사이(신칸센 등)는 아직 안내하지 않아요")
        }
        if network.transferNames(at: from.id).contains(to.id) {
            return network.isOutsideTransfer(from: from.id, to: to.id)
                ? String(localized: "두 역은 가까워요. 개찰구를 나와 걸어서 가세요")
                : String(localized: "두 역은 역 안 통로로 이어져 있어요. 걸어서 가세요")
        }
        return String(localized: "이 두 역을 잇는 길을 찾지 못했어요")
    }

    // MARK: Tips

    private var tips: some View {
        VStack(alignment: .leading, spacing: 12) {
            tip(1, String(localized: "역을 찾아요"), String(localized: "신주쿠, 新宿, Shinjuku, M08 무엇으로든"))
            tip(2, String(localized: "표지판 글자를 맞춰 봐요"), String(localized: "일본어를 못 읽어도 글자 모양만 맞추면 돼요"))
            tip(3, String(localized: "열차를 비춰 봐요"), String(localized: "승강장에서 카메라로 타도 되는 열차인지 확인해요"))
        }
        .card()
    }

    private func tip(_ n: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)")
                .font(.system(.subheadline, design: .rounded, weight: .heavy))
                .foregroundStyle(Theme.indigo)
                .frame(minWidth: 30, minHeight: 30)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.indigo, lineWidth: 3))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink)
                Text(detail).font(.footnote).foregroundStyle(Theme.inkSoft)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 아이폰 듀오

extension View {
    /// 펼친 화면에서 결과 쪽에 열린 카드에 테두리를 세운다.
    func foldShown(_ isShown: Bool) -> some View {
        overlay {
            if isShown {
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .strokeBorder(Theme.indigo, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

// MARK: - Route summary

/// 경로 한 장: 환승과 요금, 노선색 띠, 탈 노선, 갈아타는 곳.
struct RouteSummaryCard: View {
    let route: Route
    let label: String
    var tradeoff: Tradeoff? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RouteHeadline(route: route) {
                Text(label)
                    .font(.body.weight(.heavy))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .foregroundStyle(isPick ? .white : Theme.indigo)
                    .background(isPick ? Theme.indigoFill : Theme.indigo.opacity(0.12), in: Capsule())
            }
            .foregroundStyle(Theme.ink)

            RouteStrip(route: route)

            FlowRow(spacing: 10) {
                ForEach(route.segments) { LineChip(line: $0.line) }
            }

            if let tradeoff { TradeoffNote(tradeoff: tradeoff) }
            RouteSteps(route: route)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private var isPick: Bool { [String(localized: "추천"), String(localized: "가장 싼 길")].contains(label) }
}

// MARK: - Shapes & layout

/// 기차표의 한 칸(위 · 아래). 두 칸이 만나는 변 양 끝에 반달 홈이 파인다.
/// 가운데 변은 경계에서 `gap` 만큼 물러나 위 칸 선과 아래 칸 선이 겹치지 않고 나란히 선다.
/// `closed` 가 아니면 가운데 변을 긋지 않는다 (절취선이 대신한다).
struct TicketHalf: Shape {
    var top: Bool
    var closed = true
    var gap: CGFloat = 1
    var radius: CGFloat = Theme.corner
    var notch: CGFloat = 11

    func path(in r: CGRect) -> Path {
        // 위 칸으로 그리고, 아래 칸은 위아래로 뒤집는다. 경계는 위 칸의 아랫변.
        let y = r.maxY
        let a = asin(min(gap / notch, 1))   // 가운데 변이 홈과 만나는 각
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: y - notch))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + radius))
        p.addArc(center: CGPoint(x: r.minX + radius, y: r.minY + radius), radius: radius,
                 startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
        p.addArc(center: CGPoint(x: r.maxX - radius, y: r.minY + radius), radius: radius,
                 startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: y - notch))
        p.addArc(center: CGPoint(x: r.maxX, y: y), radius: notch,
                 startAngle: .degrees(-90), endAngle: .radians(-.pi + a), clockwise: true)
        if closed {
            p.addLine(to: CGPoint(x: r.minX + notch * cos(a), y: y - gap))
        } else {
            p.move(to: CGPoint(x: r.minX + notch * cos(a), y: y - gap))
        }
        p.addArc(center: CGPoint(x: r.minX, y: y), radius: notch,
                 startAngle: .radians(-a), endAngle: .degrees(-90), clockwise: true)
        if closed { p.closeSubpath() }
        return top ? p : p.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: r.minY + r.maxY))
    }
}

/// The dashed tear line across the ticket.
struct Perforation: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        return p
    }
}

/// Wraps its children onto new lines, left to right.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = size(of: v, within: width)
            if x > 0, x + s.width > width { y += line + spacing; x = 0; line = 0 }
            x += s.width + spacing
            widest = max(widest, x - spacing)
            line = max(line, s.height)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }

    /// 한 줄보다 긴 칩은 밖으로 넘치지 않고 그 안에서 줄을 바꾼다.
    private func size(of view: LayoutSubview, within width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width > width + 0.5 ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for v in subviews {
            let s = size(of: v, within: bounds.width)
            // 반올림 오차로 마지막 칩이 다음 줄로 밀리지 않게 조금 봐준다
            if x > bounds.minX, x + s.width > bounds.maxX + 0.5 { y += line + spacing; x = bounds.minX; line = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            line = max(line, s.height)
        }
    }
}
