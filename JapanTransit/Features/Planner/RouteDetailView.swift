import SwiftUI
import LeeoKit

/// 경로 안내: 노선도처럼 위에서 아래로. 노선색 선이 탄 역과 내릴 역을 잇고,
/// 갈아타는 곳은 걷는 점선으로 잇는다. 탈 때마다 찾을 표지판을 그 자리에 보여 준다.
struct RouteDetailView: View {
    let route: Route
    @State private var scanning: RouteSegment?
    @AppStorage(JapanTransitTipMoments.boardedKey) private var boardedCount = 0
    @AppStorage(NewDesign.key) private var newDesign = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                summary
                    .padding(.bottom, 16)
                if LastTrain.isNear() || ProcessInfo.processInfo.arguments.contains("-lateNight") {
                    LastTrainNotice()
                        .padding(.bottom, 16)
                }
                // 카메라로 확인하고 탄 열차가 쌓였을 때만, 드물게 응원을 부탁한다. 카메라를 닫고 돌아온 자리다 (모달 아님)
                LeeoTipAskSlot<JapanTransitSpec>(tipJar: JapanTransitSpec.tipJar,
                                                 reached: JapanTransitTipMoments.reached(boardedCount: boardedCount))
                    .padding(.bottom, 16)
                // 여기부터는 가는 길 전체를 미리 보는 자리라는 것을 말해 준다. 새 짜임에서는 설명 글을 뺀다.
                if !newDesign {
                VStack(alignment: .leading, spacing: 2) {
                    Text("가는 길 미리 보기")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Theme.ink)
                    Text("타는 곳부터 내리는 곳까지 순서대로예요")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkSoft)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 10)
                }
                ForEach(Array(route.segments.enumerated()), id: \.element.id) { i, seg in
                    if i > 0 {
                        let prev = route.segments[i - 1]
                        TransferBlock(from: prev, to: seg,
                                      staysOnTrain: route.staysOnTrain(between: prev, and: seg))
                    } else {
                        StopNode(station: seg.boarding, line: seg.line, title: String(localized: "타는 곳"), kind: .start,
                                 below: (seg.line.swiftColor, .ride))
                    }
                    let next = i + 1 < route.segments.count ? route.segments[i + 1] : nil
                    RideBlock(segment: seg, through: next.flatMap { route.staysOnTrain(between: seg, and: $0) ? $0 : nil }) { scanning = seg }
                }
                if let last = route.segments.last {
                    StopNode(station: last.alighting, line: last.line, title: String(localized: "내리는 곳"), kind: .end,
                             above: (last.line.swiftColor, .ride))
                    let exits = RailNetwork.shared.exits(at: last.line.placeID(last.alighting), preferring: last.line.id)
                    if !exits.isEmpty {
                        ExitSigns(hints: exits, station: last.alighting)
                            .padding(.top, 16)
                    }
                }
                DisruptionCard(route: route)
                    .padding(.top, 16)
                if !LastTrain.isNear() {
                    LastTrainReminderRow(destination: route.segments.last?.alighting.name ?? "")
                        .padding(.top, 16)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        // 스크린샷용: -detailBottom 을 주면 맨 아래부터 보인다
        .defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-detailBottom") ? .bottom : .top)
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle("\(route.segments.first?.boarding.name ?? "") → \(route.segments.last?.alighting.name ?? "")")
        .navigationBarTitleDisplayMode(.inline)
        // 흔들면 첫 열차의 카메라. 길 안내가 떠 있으면 그쪽이 받는다.
        .onShake {
            if scanning == nil, !TripSession.shared.isShowing { scanning = route.segments.first }
        }
        .fullScreenCover(item: $scanning) { seg in
            BoardScannerView(segment: seg)
                // 아이폰 듀오를 펴면 카메라는 고르는 쪽 판에만 선다.
                .foldConfined()
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                stat("\(route.estimatedMinutes)", String(localized: "분"))
                Text(route.transferCount == 0 ? "갈아타지 않아요" : "환승 \(route.transferCount)번")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
                Spacer()
            }
            if let fare = route.fare {
                Text("교통카드 \(fare.ic)엔 · 표 \(fare.ticket)엔")
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
            }
            RouteStrip(route: route, height: 10)
            Button { TripSession.shared.start(route) } label: {
                Label("이 길로 안내 시작", systemImage: "location.north.line.fill")
                    .font(.headline.weight(.heavy))
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.indigoFill)
            .accessibilityInputLabels([Text("안내 시작"), Text("이 길로 안내 시작")])
        }
        .card()
    }

    private func stat(_ value: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(.system(.title, design: .rounded, weight: .heavy))
                .monospacedDigit()
            Text(unit).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.inkSoft)
        }
        .foregroundStyle(Theme.ink)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Rail column

/// The left column of the timeline: a vertical line in the line colour, solid
/// for a ride and dotted for a walk.
private struct Rail: View {
    enum Style { case ride, walk }
    let color: Color
    var style: Style = .ride
    /// 타고 지나는 역 수: 선 위에 작은 역 표시로 그린다. 세어 보면 몇 정거장인지 보인다.
    var passing = 0

    var body: some View {
        GeometryReader { geo in
            Path { p in
                p.move(to: CGPoint(x: geo.size.width / 2, y: 0))
                p.addLine(to: CGPoint(x: geo.size.width / 2, y: geo.size.height))
            }
            .stroke(color, style: style == .ride
                    ? StrokeStyle(lineWidth: 6, lineCap: .round)
                    : StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 7]))
            ForEach(0..<passing, id: \.self) { i in
                Circle()
                    .fill(Theme.card)
                    .strokeBorder(color, lineWidth: 3)
                    .frame(width: 14, height: 14)
                    .position(x: geo.size.width / 2,
                              y: geo.size.height * CGFloat(i + 1) / CGFloat(passing + 1))
            }
        }
        .frame(width: railWidth)
        .accessibilityHidden(true)
    }
}

private let railWidth: CGFloat = 40

// MARK: - Station node

/// A station on the timeline: a round node on the rail and the station name
/// as it appears on the sign. Start and end are a bit bolder.
private struct StopNode: View {
    enum Kind { case start, end, transfer }
    let station: RailStation
    let line: RailLine
    let title: String
    let kind: Kind
    /// The rail coming in from above and going out below the node.
    var above: (Color, Rail.Style)?
    var below: (Color, Rail.Style)?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Color.clear.frame(width: railWidth)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(kind == .end ? Theme.vermilion : Theme.inkSoft)
                HStack(spacing: 8) {
                    Text(station.ja)
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(Theme.ink)
                    StationMark(code: station.code, color: line.swiftColor, size: 28)
                    Text(station.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.inkSoft)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .allowsTightening(true)
                }
            }
            .padding(.vertical, 8)
            Spacer(minLength: 0)
        }
        // The rail runs the full height of the row, behind the node.
        .background(alignment: .leading) {
            VStack(spacing: 0) {
                railPiece(above)
                railPiece(below)
            }
            .frame(width: railWidth)
        }
        .overlay(alignment: .leading) {
            node.frame(width: railWidth)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(station.name), \(station.ja), 역 번호 \(station.code)")
    }

    @ViewBuilder private func railPiece(_ piece: (Color, Rail.Style)?) -> some View {
        if let piece { Rail(color: piece.0, style: piece.1) } else { Color.clear }
    }

    private var node: some View {
        ZStack {
            Circle()
                .fill(kind == .end ? Theme.vermilionFill : Theme.card)
            Circle()
                .strokeBorder(kind == .end ? Theme.vermilionFill : line.swiftColor, lineWidth: 6)
            if kind == .end {
                Circle().fill(.white).frame(width: 8, height: 8)
            }
        }
        .frame(width: 26, height: 26)
    }
}

// MARK: - Ride

private struct RideBlock: View {
    let segment: RouteSegment
    /// 이 열차가 그대로 이어 달리는 다음 구간 (직통)
    var through: RouteSegment?
    let onScan: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Rail(color: segment.line.swiftColor, passing: max(segment.stopCount - 1, 0))
            VStack(alignment: .leading, spacing: 12) {
                // 새 짜임에서는 표지판이 노선 이름까지 말한다
                if !NewDesign.isOn { LineChip(line: segment.line) }

                DirectionSign(segment: segment)

                // 카메라는 표지판 바로 아래: 승강장에서 가장 먼저 찾는 것. 폰을 흔들어도 열린다.
                Button(action: onScan) {
                    VStack(spacing: 2) {
                        Label("카메라로 열차 확인", systemImage: "camera.viewfinder")
                            .font(.headline.weight(.heavy))
                        if !NewDesign.isOn {
                            Text("폰을 흔들어도 열려요")
                                .font(.caption.weight(.semibold))
                                .opacity(0.8)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.indigoFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityInputLabels([Text("카메라"), Text("카메라로 열차 확인")])

                if let split = TripGuide.Leg(segments: [segment] + (through.map { [$0] } ?? [])).cars {
                    CarAdvice(split: split)
                }

                DestinationMap(segment: segment, through: through)

                ServiceChart(segment: segment)

            }
            .card()
            .padding(.vertical, 6)
        }
    }
}

// MARK: - Transfer

private struct TransferBlock: View {
    let from: RouteSegment
    let to: RouteSegment
    let staysOnTrain: Bool

    var body: some View {
        if staysOnTrain {
            HStack(spacing: 12) {
                Rail(color: from.line.swiftColor)
                VStack(alignment: .leading, spacing: 4) {
                    Label("\(Josa.ro(to.line.name)) 이어 가는 열차면 그대로 타고 가요", systemImage: "arrow.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.ink)
                    Text("\(from.alighting.name)에서 끝나는 열차면 내려서 \(to.headingSign) 열차로 갈아타세요")
                        .font(.caption)
                        .foregroundStyle(Theme.inkSoft)
                    if from.line.operator != to.line.operator {
                        Text("요금은 두 회사 합산 · IC 카드면 저절로 계산돼요")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.inkSoft)
                    }
                }
                .padding(.vertical, 12)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                StopNode(station: from.alighting, line: from.line, title: String(localized: "갈아타는 곳"), kind: .transfer,
                         above: (from.line.swiftColor, .ride), below: (Theme.inkSoft, .walk))
                HStack(alignment: .top, spacing: 12) {
                    Rail(color: Theme.inkSoft, style: .walk)
                    walk
                        .padding(.vertical, 8)
                }
                StopNode(station: to.boarding, line: to.line, title: String(localized: "\(to.line.name) 타는 곳"), kind: .transfer,
                         above: (Theme.inkSoft, .walk), below: (to.line.swiftColor, .ride))
            }
        }
    }

    private var walk: some View { TransferInstructions(from: from, to: to) }
}
