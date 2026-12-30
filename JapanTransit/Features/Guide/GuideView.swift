import SwiftUI
import TipKit
import LeeoKit

/// 길 안내: 지금 할 일 하나만 크게. 타는 곳 → 타고 가기 → 갈아타기 → 나가기를
/// 한 단계씩 넘긴다. 타고 가는 동안은 남은 정거장과 내릴 역을 보여 주고,
/// 차내 화면과 다르면 지금 역을 눌러 맞춘다.
struct GuideView: View {
    @Bindable private var session = TripSession.shared
    @State private var scanning: RouteSegment?
    @State private var confirmingEnd = false
    @State private var showPast = false
    /// 카메라 창을 접었는가. 접으면 노선 색 띠 하나로 남는다 (한국길찾기와 같다)
    @State private var cameraHidden = false
    /// 타고 가는 동안 지금 역 바로잡기
    @State private var fixingHere = false
    /// 타고 가는 동안 역 표지판을 비추는 카메라 창을 열었는가 (배터리를 아끼려고 누를 때만 켠다)
    // 시험 · 스크린샷용: `-checkSign` 으로 켜면 표지판 확인 창을 연 채 시작한다
    @State private var checkingSign = ProcessInfo.processInfo.arguments.contains("-checkSign")
    @AppStorage(NewDesign.key) private var newDesign = false

    var body: some View {
        if let guide = session.guide, let step = session.step {
            VStack(spacing: 0) {
                header(guide)
                ScrollView {
                    content(step, guide)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(session.stepIndex)   // 단계가 바뀌면 맨 위부터
                .onChange(of: session.stepIndex) { showPast = false; checkingSign = false }
                footer(step)
            }
            .background(Theme.paper.ignoresSafeArea())
            // 타기 전에 폰을 흔들면 카메라가 화면 가득 열린다
            .onShake {
                guard scanning == nil else { return }
                switch step {
                case .board, .change:
                    scanning = session.leg?.first
                    ShakeForCameraTip().invalidate(reason: .actionPerformed)
                case .ride, .leave: break
                }
            }
            .fullScreenCover(item: $scanning) { seg in
                BoardScannerView(segment: seg).foldConfined()
            }
            .confirmationDialog("안내를 끝낼까요?", isPresented: $confirmingEnd, titleVisibility: .visible) {
                Button("안내 끝내기", role: .destructive) { session.end() }
            }
        }
    }

    // MARK: Header

    private func header(_ guide: TripGuide) -> some View {
        VStack(spacing: 12) {
            HStack {
                Button { session.isShowing = false } label: {
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.bold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("안내 접기")
                Spacer()
                Text("\(guide.route.segments.first?.boarding.name ?? "") → \(guide.route.segments.last?.alighting.name ?? "")")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Button("끝내기") { confirmingEnd = true }
                    .font(.subheadline.weight(.semibold))
                    .frame(height: 44)
            }
            .tint(Theme.inkSoft)
            progress(guide)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .background(Theme.card)
    }

    /// 단계마다 한 칸. 지난 칸과 지금 칸은 그 열차의 노선색.
    private func progress(_ guide: TripGuide) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(guide.steps.enumerated()), id: \.offset) { i, step in
                Capsule()
                    .fill(i <= session.stepIndex ? color(of: step, in: guide) : Theme.hairline)
                    .frame(height: i == session.stepIndex ? 6 : 4)
            }
        }
        .padding(.horizontal, 8)
        .accessibilityElement()
        .accessibilityLabel("\(guide.steps.count)단계 중 \(session.stepIndex + 1)단계")
    }

    private func color(of step: TripGuide.Step, in guide: TripGuide) -> Color {
        switch step {
        case .board(let i), .ride(let i): guide.legs[i].first.line.swiftColor
        case .change, .leave: Theme.inkSoft
        }
    }

    // MARK: Steps

    @ViewBuilder
    private func content(_ step: TripGuide.Step, _ guide: TripGuide) -> some View {
        switch step {
        case .board(let i): board(guide.legs[i], number: i + 1, of: guide.legs.count)
        case .ride(let i): ride(guide.legs[i])
        case .change(let i): change(from: guide.legs[i], to: guide.legs[i + 1])
        case .leave: leave(guide.legs[guide.legs.count - 1])
        }
    }

    /// 탑승 전: 어느 쪽 열차인지 하나만. 방면 표지판 → 카메라 창 → (나뉘는 열차면) 탈 칸.
    private func board(_ leg: TripGuide.Leg, number: Int, of total: Int) -> some View {
        let seg = leg.first
        return VStack(alignment: .leading, spacing: 16) {
            statusPill(total > 1 ? String(localized: "\(number)번째 열차 · 탑승 전") : String(localized: "탑승 전"), icon: "clock", line: seg.line)
            DirectionSign(segment: seg)
            cameraPane(seg)
            TipView(ShakeForCameraTip())
            if let split = leg.cars {
                CarAdvice(split: split)
            }
        }
    }

    @ViewBuilder private func cameraPane(_ seg: RouteSegment) -> some View {
        if cameraHidden {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { cameraHidden = false }
            } label: {
                Label("카메라로 열차 확인", systemImage: "camera.viewfinder")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(seg.line.swiftColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(seg.line.swiftColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityInputLabels([Text("카메라"), Text("카메라로 열차 확인")])
        } else {
            InlineBoardScanner(segment: seg)
                .overlay(alignment: .topTrailing) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { cameraHidden = true }
                    } label: {
                        Image(systemName: "eye.slash.fill")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(9)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("카메라 접기")
                    .padding(8)
                }
        }
    }

    /// 탑승 중: 지금 역 · 다음 역 · 남은 정거장 · 내릴 역. 역 목록은 바로잡을 때만 연다.
    private func ride(_ leg: TripGuide.Leg) -> some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            let clock = session.clock ?? RideClock(index: 0, at: context.date)
            let here = clock.stopIndex(on: leg, at: context.date)
            let left = leg.stops.count - 1 - here
            let minutes = max(Int((clock.arrival(at: leg.stops.count - 1, on: leg).timeIntervalSince(context.date) / 60).rounded(.up)), 0)
            let line = leg.stops[here].line
            VStack(alignment: .leading, spacing: 16) {
                statusPill(String(localized: "탑승 중"), icon: "tram.fill", line: leg.first.line)
                hereCard(leg, here: here)
                HStack(alignment: .firstTextBaseline) {
                    Text(left == 0 ? "도착" : "\(left)정거장 남음")
                        .font(.title2.weight(.black))
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText())
                    Spacer()
                    if left > 0 {
                        Text(minutes <= 1 ? "곧" : "약 \(minutes)분")
                            .font(.headline.weight(.heavy))
                            .foregroundStyle(line.swiftColor)
                            // 남은 분이 줄 때 숫자가 굴러서 바뀐다
                            .leeoRolling(minutes)
                    }
                }
                if left > 0 { stopsStrip(left: left, color: line.swiftColor) }
                alightCard(leg, left: left)
                signPane(leg)
            }
            .sensoryFeedback(.warning, trigger: left <= 1)
            .animation(.spring(response: 0.4), value: here)
        }
        .sheet(isPresented: $fixingHere) {
            NavigationStack {
                ScrollView {
                    stopList(leg, here: session.clock.map { $0.stopIndex(on: leg, at: .now) } ?? 0)
                        .padding(16)
                }
                .background(Theme.paper.ignoresSafeArea())
                .navigationTitle("지금 어느 역이에요?")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("닫기") { fixingHere = false } }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// 여기서 내려도 되는지: 역 이름 표지판을 비추면 답한다.
    @ViewBuilder private func signPane(_ leg: TripGuide.Leg) -> some View {
        if checkingSign, let guide = session.guide {
            StationSignScanner(judge: StationSignJudge(leg: leg, route: guide.route, alternatives: alternatives(to: guide.route))) {
                session.setHere($0)
            }
            .id(leg)
        } else {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { checkingSign = true }
            } label: {
                Label("여기서 내려도 되는지 확인", systemImage: "camera.viewfinder")
                    .font(.body.weight(.bold))
                    .foregroundStyle(leg.first.line.swiftColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(leg.first.line.swiftColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint("역 이름 표지판을 카메라로 비춥니다")
        }
    }

    /// 같은 출발 · 도착의 다른 길: 지나가는 역에서 갈아타면 얼마나 더 드는지 견준다.
    private func alternatives(to route: Route) -> [Route] {
        guard let first = route.segments.first, let last = route.segments.last else { return [] }
        return RoutePlanner(network: .shared)
            .routes(from: first.line.placeID(first.boarding), to: last.line.placeID(last.alighting))
            .filter { $0 != route }
    }

    /// 현재 역(작게) · 다음 역(크게, 노선 색). 누르면 지금 역을 바로잡는다.
    /// 다음 역이 곧 내릴 역이면(한 정거장 남음 · 도착) 아래 '내릴 역' 카드가 크게 말하므로 현재 역만 보인다.
    private func hereCard(_ leg: TripGuide.Leg, here: Int) -> some View {
        let now = leg.stops[here]
        let next = leg.stops[min(here + 1, leg.stops.count - 1)]
        let showsNext = here + 1 < leg.stops.count - 1
        let color = now.line.swiftColor
        return Button { fixingHere = true } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    Circle().fill(color).frame(width: 14, height: 14)
                    if showsNext {
                        Rectangle().fill(color).frame(width: 3).frame(maxHeight: .infinity)
                        Circle().strokeBorder(color, lineWidth: 3).frame(width: 14, height: 14)
                    }
                }
                .padding(.vertical, 6)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        tag(String(localized: "현재 역"), color: color, filled: false)
                        Text(now.station.name).font(.headline).foregroundStyle(Theme.inkSoft)
                    }
                    if showsNext {
                        VStack(alignment: .leading, spacing: 2) {
                            tag(String(localized: "다음 역"), color: color, filled: true)
                            Text(next.station.name)
                                .font(.system(size: 30, weight: .black))
                                .foregroundStyle(color)
                                .minimumScaleFactor(0.6)
                                .lineLimit(1)
                                .allowsTightening(true)
                            Text("\(next.station.ja) · \(next.station.en)").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.inkSoft)
                        }
                        .id(next.station.ja)
                        .transition(.push(from: .bottom))
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "mappin.and.ellipse").font(.body.weight(.bold)).foregroundStyle(Theme.inkSoft)
            }
            .padding(16)
            .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(color.opacity(0.25)))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("지금 역이 다르면 눌러 바로잡습니다")
    }

    /// 내릴 역: 가까워질수록 색이 짙어지고 커진다 (4곳 이상 차분 · 2~3 주황 · 1 빨강 · 0 초록).
    private func alightCard(_ leg: TripGuide.Leg, left: Int) -> some View {
        let stop = leg.alighting.station
        let color: Color = left == 0 ? Theme.go : left == 1 ? Theme.vermilion : left <= 3 ? Theme.caution : Theme.inkSoft
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("내릴 역").font(.caption.weight(.heavy)).foregroundStyle(color)
                Spacer()
                if left == 1 {
                    Label("문 쪽으로", systemImage: "door.left.hand.open")
                        .font(.caption.weight(.heavy)).foregroundStyle(color)
                }
            }
            Text(stop.name)
                .font(.system(size: left <= 1 ? 40 : 26, weight: .black))
                .foregroundStyle(left <= 3 ? color : Theme.ink)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .allowsTightening(true)
            Text("\(stop.ja) · \(stop.en)").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.inkSoft)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(left <= 3 ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(left <= 3 ? color.opacity(0.6) : Theme.hairline, lineWidth: left <= 3 ? 2 : 1))
        .animation(.spring(response: 0.4), value: left)
    }

    /// 남은 정거장을 그림으로: 지금 열차 ●━○━○━◉ 내릴 역. 3정거장보다 많이 남으면 가운데는 ⋯.
    private func stopsStrip(left: Int, color: Color) -> some View {
        GeometryReader { geo in
            let y = geo.size.height / 2
            let x0: CGFloat = 13, x1 = geo.size.width - 11
            Path { p in
                p.move(to: CGPoint(x: x0, y: y))
                p.addLine(to: CGPoint(x: x1, y: y))
            }
            .stroke(color, style: .init(lineWidth: 5, lineCap: .round))
            if left > 3 {
                // 아직 멀면 가운데를 ⋯ 로 줄인다. 3정거장부터 역이 하나씩 보인다.
                Text(verbatim: "⋯")
                    .font(.system(size: 24, weight: .black))
                    .foregroundStyle(color)
                    .padding(.horizontal, 10)
                    .background(Theme.paper)
                    .position(x: (x0 + x1) / 2, y: y)
            } else {
                ForEach(1..<max(left, 1), id: \.self) { i in
                    Circle().fill(Theme.paper).strokeBorder(color, lineWidth: 3)
                        .frame(width: 13, height: 13)
                        .position(x: x0 + (x1 - x0) * CGFloat(i) / CGFloat(left), y: y)
                }
            }
            Image(systemName: "tram.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(color, in: Circle())
                .position(x: x0, y: y)
            Circle().fill(Theme.vermilionFill).frame(width: 22, height: 22).position(x: x1, y: y)
            Circle().fill(.white).frame(width: 7, height: 7).position(x: x1, y: y)
        }
        .frame(height: 28)
        .accessibilityHidden(true)
    }

    private func tag(_ text: String, color: Color, filled: Bool) -> some View {
        Text(text)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(filled ? .white : color)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(filled ? color : color.opacity(0.12), in: Capsule())
    }

    /// "⏱ 탑승 전 · 야마노테선": 지금 어느 단계인지 한 줄.
    private func statusPill(_ text: String, icon: String, line: RailLine) -> some View {
        Label("\(text) · \(line.name)", systemImage: icon)
            .font(.subheadline.weight(.heavy))
            // 새 짜임은 알약 바탕 없이 글자 한 줄
            .foregroundStyle(newDesign ? Theme.inkSoft : line.swiftColor)
            .padding(.horizontal, newDesign ? 0 : 12).padding(.vertical, newDesign ? 0 : 7)
            .background(line.swiftColor.opacity(newDesign ? 0 : 0.15), in: Capsule())
    }

    /// 탄 역부터 내릴 역까지 한 줄. 지금 역에 점, 누르면 거기로 맞춘다.
    private func stopList(_ leg: TripGuide.Leg, here: Int) -> some View {
        let runsOn = Set(leg.runsOn.map(\.station))
        // 지난 역은 바로 앞 하나만. 펼치면 모두 (지난 역으로 맞출 때).
        let from = showPast ? 0 : max(here - 1, 0)
        return VStack(alignment: .leading, spacing: 0) {
            if from > 0 {
                Button { showPast = true } label: {
                    Label("지난 역 \(from)곳", systemImage: "chevron.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.inkSoft)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 36)
                        .frame(minHeight: 36)
                }
                .buttonStyle(.plain)
            }
            ForEach(Array(leg.stops.enumerated()).filter { $0.offset >= from }, id: \.offset) { i, stop in
                Button { session.setHere(i); fixingHere = false } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Rectangle()
                                .fill(stop.line.swiftColor.opacity(i < here ? 0.35 : 1))
                                .frame(width: 5)
                                .padding(.top, i == from ? 22 : 0)
                                .padding(.bottom, i == leg.stops.count - 1 ? 22 : 0)
                            Circle()
                                .fill(i == here ? stop.line.swiftColor : Theme.card)
                                .overlay(Circle().strokeBorder(stop.line.swiftColor, lineWidth: 3))
                                .frame(width: i == here ? 20 : 13, height: i == here ? 20 : 13)
                        }
                        .frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(stop.station.ja)
                                    .font(i == here || i == leg.stops.count - 1 ? .headline.weight(.heavy) : .subheadline.weight(.semibold))
                                Text(stop.station.name)
                                    .font(.caption)
                                    .foregroundStyle(Theme.inkSoft)
                            }
                            if i == here {
                                Text(i == 0 ? "여기서 탔어요" : "지금 여기쯤")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(stop.line.swiftColor)
                            } else if runsOn.contains(stop.station), let next = leg.stops[safe: i + 1] {
                                Text("\(Josa.ro(next.line.name)) 그대로 이어 가요. 여기서 끝나는 열차면 갈아타요")
                                    .font(.caption)
                                    .foregroundStyle(Theme.inkSoft)
                            } else if i == leg.stops.count - 1 {
                                Text("내려요")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Theme.vermilion)
                            }
                        }
                        .foregroundStyle(i < here ? Theme.inkSoft : Theme.ink)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(i == here ? "\(stop.station.name), 지금 여기" : "\(stop.station.name)")
                .accessibilityHint("지금 이 역이면 눌러 맞춥니다")
            }
        }
        .card(padding: 14)
    }

    private func change(from: TripGuide.Leg, to: TripGuide.Leg) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            stepTitle(String(localized: "갈아타기"), String(localized: "\(to.first.line.name) 타는 곳으로"))
            TransferInstructions(from: from.last, to: to.first)
                .card()
        }
    }

    private func leave(_ leg: TripGuide.Leg) -> some View {
        let stop = leg.alighting.station
        let exits = RailNetwork.shared.exits(at: leg.last.line.placeID(stop), preferring: leg.last.line.id)
        return VStack(alignment: .leading, spacing: 20) {
            stepTitle(String(localized: "도착"), String(localized: "개찰구로 나가세요"))
            StationName(name: stop.name, ja: stop.ja, en: stop.en, large: true)
                .card()
            if !exits.isEmpty {
                ExitSigns(hints: exits, station: stop)
            }
        }
    }

    // MARK: Pieces

    private func stepTitle(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.heavy))
                .foregroundStyle(Theme.indigo)
            Text(detail)
                .font(.title2.weight(.heavy))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 다음 단계는 밀어서: 주머니 속에서 잘못 눌리지 않게 (한국길찾기와 같다).
    private func footer(_ step: TripGuide.Step) -> some View {
        let (title, action, icon): (String, String, String) = switch step {
        case .board: (String(localized: "밀어서 탔어요"), String(localized: "탔어요"), "tram.fill")
        case .ride: (String(localized: "밀어서 내렸어요"), String(localized: "내렸어요"), "figure.walk.departure")
        case .change: (String(localized: "밀어서 승강장 도착"), String(localized: "승강장 도착"), "arrow.right")
        case .leave: (String(localized: "밀어서 안내 끝내기"), String(localized: "안내 끝내기"), "checkmark")
        }
        let color: Color = switch step {
        case .board, .ride: session.leg?.first.line.swiftColor ?? Theme.indigo
        case .change, .leave: Theme.indigo
        }
        return HStack(spacing: 10) {
            if session.stepIndex > 0 {
                Button { session.back() } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.bold))
                        .frame(width: 44, height: 54)
                }
                .tint(Theme.inkSoft)
                .accessibilityLabel("이전 단계")
            }
            SlideToConfirm(title: title, accessibilityTitle: action, icon: icon, color: color) { session.next() }
                .id(session.stepIndex)   // 단계가 바뀌면 손잡이를 처음 자리로
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Theme.card.shadow(.drop(color: .black.opacity(0.06), radius: 8, y: -2)), ignoresSafeAreaEdges: .bottom)
    }
}

/// 밀어서 넘기기. 72% 넘게 밀면 실행, 미는 동안 톡톡 진동. VoiceOver 에서는 그냥 버튼.
struct SlideToConfirm: View {
    let title: String
    /// VoiceOver 는 밀지 않고 누르므로 "밀어서" 없는 말
    let accessibilityTitle: String
    let icon: String
    let color: Color
    let action: () -> Void

    @State private var offset: CGFloat = 0
    @State private var tick = 0
    private let knob: CGFloat = 46

    var body: some View {
        GeometryReader { geo in
            let track = max(geo.size.width - knob - 8, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.15))
                Capsule().fill(color.opacity(0.35)).frame(width: offset + knob + 8)
                Text(title)
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(color)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, knob)
                    .opacity(1 - offset / track)
                Image(systemName: icon)
                    .font(.body.weight(.heavy))
                    .foregroundStyle(.white)
                    .frame(width: knob, height: knob)
                    .background(color, in: Circle())
                    .shadow(color: color.opacity(0.4), radius: 6, y: 2)
                    .offset(x: 4 + offset)
                    .gesture(DragGesture()
                        .onChanged { g in
                            offset = min(max(g.translation.width, 0), track)
                            tick = Int(offset / track * 4)
                        }
                        .onEnded { _ in
                            if offset > track * 0.72 {
                                offset = track
                                action()
                            } else {
                                withAnimation(.spring(response: 0.3)) { offset = 0 }
                            }
                        })
            }
            .sensoryFeedback(.selection, trigger: tick)
        }
        .frame(height: 54)
        .accessibilityElement()
        .accessibilityLabel(accessibilityTitle)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
        // 음성 제어는 밀 수 없다: 화면의 말("탔어요") 이나 "다음" 으로 넘긴다
        .accessibilityInputLabels([Text(accessibilityTitle), Text("다음")])
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// 안내를 접어 둔 동안 길찾기 화면 맨 위에: 누르면 안내로 돌아간다.
struct TripResumeBar: View {
    @Bindable private var session = TripSession.shared

    var body: some View {
        if let guide = session.guide, !session.isShowing, let leg = session.leg {
            Button { session.isShowing = true } label: {
                HStack(spacing: 12) {
                    LineBadge(line: leg.first.line, size: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("길 안내 중").font(.caption.weight(.bold)).foregroundStyle(Theme.indigo)
                        Text("\(guide.route.segments.first?.boarding.name ?? "") → \(guide.route.segments.last?.alighting.name ?? "")")
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(Theme.ink)
                    }
                    Spacer()
                    Text("이어 보기").font(.subheadline.weight(.bold)).foregroundStyle(Theme.indigo)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.indigo)
                }
                .card(padding: 14)
            }
            .buttonStyle(.plain)
        }
    }
}
