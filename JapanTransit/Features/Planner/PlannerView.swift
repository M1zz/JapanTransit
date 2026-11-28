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
    private var from: Place? { network.place(fromJa) }
    private var to: Place? { network.place(toJa) }

    private var routes: [Route] {
        guard let from, let to else { return [] }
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
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    TripResumeBar()
                    ticket
                    if from != nil, to != nil {
                        results
                    } else if !fold.isUnfolded {
                        // 펴면 결과 쪽 판에 선다.
                        tips
                    }
                    // 개발자 응원하기 — 판매 중인 팁이 있어야 선다. 앱에 설정 화면이 없어 첫 화면 맨 아래에 둔다.
                    LeeoTipJarLink<JapanTransitSpec>(tipJar: JapanTransitSpec.tipJar)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.inkSoft)
                    // 백업 및 복원 — 설정 화면이 없어 팁 아래에 둔다.
                    NavigationLink { LeeoVaultView(appName: JapanTransitSpec.displayName) } label: {
                        Label(LeeoVaultText.entry, systemImage: "externaldrive.badge.timemachine")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Theme.paper.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { RouteDetailView(route: $0) }
            .onAppear {
                // 스크린샷·시험용: `-openFirstRoute` 로 띄우면 첫 경로를 바로 연다.
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-openFirstRoute"), path.isEmpty, let r = routes.first {
                    path = [r]
                }
            }
            .task {
                // `-openPicker` 로 도착역, `-openPickerFrom` 으로 출발역 고르기를 연다 (스크린샷용). 첫 화면이 뜬 뒤에.
                let args = ProcessInfo.processInfo.arguments
                guard args.contains("-openPicker") || args.contains("-openPickerFrom") else { return }
                try? await Task.sleep(for: .milliseconds(600))
                picking = args.contains("-openPickerFrom") ? .from : .to
            }
            .sheet(item: $picking) { field in
                StationPickerView(purpose: field == .from ? .departure : .arrival,
                                  region: (field == .from ? to ?? from : from ?? to)?.region ?? Region.tokyo.id) { place in
                    if field == .from { fromJa = place.id } else { toJa = place.id }
                }
            }
        }
    }

    private var header: some View {
        Text("어디로 갈까요?")
            .font(.title.weight(.heavy))
            .accessibilityAddTraits(.isHeader)
            .foregroundStyle(Theme.ink)
            .padding(.top, 8)
    }

    // MARK: Ticket

    /// 출발·도착을 기차표(切符)처럼: 두 칸 사이에 절취선, 오른쪽에 바꾸기.
    private var ticket: some View {
        // 경로가 있으면 탈 노선 · 내릴 노선의 마크를 앞에 세운다: 같은 노선이면 같은 색 마크가 위아래로 선다.
        let route = routes.first
        return VStack(spacing: 0) {
            ticketRow(.from, place: from, eyebrow: "출발", highlight: route?.segments.first?.line.id)
            ZStack(alignment: .trailing) {
                // 경로가 서면 가운데는 두 칸의 노선 색 선이 대신한다
                if route == nil {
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
            }
            // 버튼은 절취선 위에 얹는다: 줄 하나를 따로 차지하지 않게.
            // 점선이 없어도(경로가 서면) 표 너비 전체를 써서 버튼이 오른쪽 끝에 선다.
            .frame(maxWidth: .infinity, alignment: .trailing)
            .frame(height: 1)
            .zIndex(1)
            ticketRow(.to, place: to, eyebrow: "도착", highlight: route?.segments.last?.line.id)
        }
        .background {
            // 출발 칸은 탈 노선 색, 도착 칸은 내릴 노선 색으로 따로 두른다: 가운데는 두 선이 나란히 선다.
            // 테두리는 뒤에 그려 바꾸기 버튼이 선 위에 온다.
            TicketShape(notchY: 0.5).fill(Theme.card)
            if let first = route?.segments.first?.line, let last = route?.segments.last?.line {
                TicketHalf(top: true).stroke(first.swiftColor, lineWidth: 2)
                TicketHalf(top: false).stroke(last.swiftColor, lineWidth: 2)
            } else {
                TicketShape(notchY: 0.5).stroke(Theme.hairline)
            }
        }
        .shadow(color: Theme.ink.opacity(0.06), radius: 14, y: 6)
    }

    private func ticketRow(_ field: Field, place: Place?, eyebrow: String, highlight: String?) -> some View {
        Button {
            picking = field
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Eyebrow(text: eyebrow)
                    // 이 역에서 탈(내릴) 노선: 출발 오른쪽에 이름을 노선 색으로
                    if let line = highlight.flatMap({ network.line($0) }) {
                        Circle().fill(line.swiftColor).frame(width: 8, height: 8)
                        let ko = Text(line.nameKo).font(.caption.weight(.bold)).foregroundStyle(Theme.ink)
                        // 자리가 모자라면(작은 화면 · 큰 글자) 영어 이름을 자르지 않고 통째로 뺀다
                        ViewThatFits(in: .horizontal) {
                            ko + Text(" \(line.nameEn)").font(.caption2.weight(.medium)).foregroundStyle(Theme.inkSoft)
                            ko
                        }
                        .lineLimit(1)
                    }
                }
                if let place {
                    StationName(ko: place.ko, ja: place.ja, en: place.en, marks: place.marks, highlight: highlight)
                } else {
                    Text(field == .from ? "출발역 고르기" : "도착역 고르기")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.inkSoft.opacity(0.6))
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
            .padding(.leading, 16)
            // 오른쪽은 바꾸기 버튼(38 + 여백 22) 자리를 비워 둔다: 노선 이름이 버튼에 가리지 않게
            .padding(.trailing, 64)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(place.map { "\(eyebrow): \($0.ko)" } ?? "\(eyebrow)역 고르기")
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
                Text("경로")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                ForEach(routes) { route in
                    NavigationLink(value: route) {
                        RouteSummaryCard(route: route, label: RoutePlanner.label(for: route, in: routes))
                    }
                    .buttonStyle(.plain)
                    .foldShown(fold.isUnfolded && route == shown(in: routes))
                }
            }
        }
    }

    private var emptyMessage: String {
        guard let from, let to else { return "" }
        if from.id == to.id { return "출발역과 도착역이 같아요" }
        if from.region != to.region {
            let a = Region.named(from.region)?.ko ?? from.region, b = Region.named(to.region)?.ko ?? to.region
            return "\(a)와 \(b)는 다른 도시예요. 도시 사이(신칸센 등)는 아직 안내하지 않아요"
        }
        if network.transferNames(at: from.id).contains(to.id) {
            return network.isOutsideTransfer(from: from.id, to: to.id)
                ? "두 역은 가까워요. 개찰구를 나와 걸어서 가세요"
                : "두 역은 역 안 통로로 이어져 있어요. 걸어서 가세요"
        }
        return "이 두 역을 잇는 길을 찾지 못했어요"
    }

    // MARK: Tips

    private var tips: some View {
        VStack(alignment: .leading, spacing: 12) {
            tip(1, "역을 찾아요", "신주쿠, 新宿, Shinjuku, M08 무엇으로든")
            tip(2, "표지판 글자를 맞춰 봐요", "일본어를 못 읽어도 글자 모양만 맞추면 돼요")
            tip(3, "열차를 비춰 봐요", "승강장에서 카메라로 타도 되는 열차인지 확인해요")
        }
        .card()
    }

    private func tip(_ n: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.indigo)
                .frame(width: 30, height: 30)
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

/// 경로 한 장: 큰 시간, 노선색 띠, 탈 노선, 요약.
struct RouteSummaryCard: View {
    let route: Route
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(route.estimatedMinutes)")
                    .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                    .monospacedDigit()
                Text("분").font(.headline)
                Spacer()
                Text(label)
                    .font(.caption.weight(.heavy))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .foregroundStyle(label == "추천" ? .white : Theme.indigo)
                    .background(label == "추천" ? Theme.indigoFill : Theme.indigo.opacity(0.12), in: Capsule())
            }
            .foregroundStyle(Theme.ink)

            RouteStrip(route: route)

            FlowRow(spacing: 10) {
                ForEach(route.segments) { LineChip(line: $0.line) }
            }

            Text(summary)
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        var parts = ["\(route.stopCount)정거장"]
        parts.append(route.transferCount == 0 ? "갈아타지 않아요" : "환승 \(route.transferCount)번")
        if route.operatorChanges > 0 { parts.append("회사가 바뀌어 요금이 따로") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Shapes & layout

/// A ticket: rounded card with a half-circle notch cut into both sides.
struct TicketShape: Shape {
    var notchY: CGFloat
    var radius: CGFloat = Theme.corner
    var notch: CGFloat = 11

    func path(in r: CGRect) -> Path {
        let y = r.minY + r.height * notchY
        var p = Path()
        p.move(to: CGPoint(x: r.minX + radius, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
        p.addArc(center: CGPoint(x: r.maxX - radius, y: r.minY + radius), radius: radius,
                 startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: y - notch))
        p.addArc(center: CGPoint(x: r.maxX, y: y), radius: notch,
                 startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - radius))
        p.addArc(center: CGPoint(x: r.maxX - radius, y: r.maxY - radius), radius: radius,
                 startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + radius, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX + radius, y: r.maxY - radius), radius: radius,
                 startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX, y: y + notch))
        p.addArc(center: CGPoint(x: r.minX, y: y), radius: notch,
                 startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + radius))
        p.addArc(center: CGPoint(x: r.minX + radius, y: r.minY + radius), radius: radius,
                 startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// 표의 한 칸(위 · 아래) 테두리. 가운데 변은 한가운데에서 `gap` 만큼 물러나
/// 위 칸 선과 아래 칸 선이 겹치지 않고 나란히 선다.
struct TicketHalf: Shape {
    var top: Bool
    var gap: CGFloat = 1
    var radius: CGFloat = Theme.corner
    var notch: CGFloat = 11

    func path(in r: CGRect) -> Path {
        let y = r.midY
        let a = asin(min(gap / notch, 1))   // 가운데 변이 홈(notch)과 만나는 각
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
        p.addLine(to: CGPoint(x: r.minX + notch * cos(a), y: y - gap))
        p.addArc(center: CGPoint(x: r.minX, y: y), radius: notch,
                 startAngle: .radians(-a), endAngle: .degrees(-90), clockwise: true)
        p.closeSubpath()
        // 아래 칸은 위 칸을 가운데 기준으로 뒤집은 것
        return top ? p : p.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 2 * y))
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
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { y += line + spacing; x = 0; line = 0 }
            x += s.width + spacing
            widest = max(widest, x - spacing)
            line = max(line, s.height)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            // 반올림 오차로 마지막 칩이 다음 줄로 밀리지 않게 조금 봐준다
            if x > bounds.minX, x + s.width > bounds.maxX + 0.5 { y += line + spacing; x = bounds.minX; line = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            line = max(line, s.height)
        }
    }
}
