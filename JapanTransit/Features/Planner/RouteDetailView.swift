import SwiftUI
import LeeoKit

/// 경로 안내: 노선도처럼 위에서 아래로. 노선색 선이 탄 역과 내릴 역을 잇고,
/// 갈아타는 곳은 걷는 점선으로 잇는다. 탈 때마다 찾을 표지판을 그 자리에 보여 준다.
struct RouteDetailView: View {
    let route: Route
    @State private var scanning: RouteSegment?
    @AppStorage(JapanTransitTipMoments.boardedKey) private var boardedCount = 0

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
                ForEach(Array(route.segments.enumerated()), id: \.element.id) { i, seg in
                    if i > 0 {
                        let prev = route.segments[i - 1]
                        TransferBlock(from: prev, to: seg,
                                      staysOnTrain: route.staysOnTrain(between: prev, and: seg))
                    } else {
                        StopNode(station: seg.boarding, line: seg.line, title: "\(seg.boarding.ko)에서 타요", kind: .start,
                                 below: (seg.line.swiftColor, .ride))
                    }
                    let next = i + 1 < route.segments.count ? route.segments[i + 1] : nil
                    RideBlock(segment: seg, through: next.flatMap { route.staysOnTrain(between: seg, and: $0) ? $0 : nil }) { scanning = seg }
                }
                if let last = route.segments.last {
                    StopNode(station: last.alighting, line: last.line, title: "\(last.alighting.ko)에서 내려요", kind: .end,
                             above: (last.line.swiftColor, .ride))
                    let exits = RailNetwork.shared.exits(at: last.line.placeID(last.alighting), preferring: last.line.id)
                    if !exits.isEmpty {
                        ExitSigns(hints: exits, station: last.alighting)
                            .padding(.top, 16)
                    }
                }
                DisruptionCard(route: route)
                    .padding(.top, 16)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle("\(route.segments.first?.boarding.ko ?? "") → \(route.segments.last?.alighting.ko ?? "")")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $scanning) { seg in
            BoardScannerView(segment: seg)
                // 아이폰 듀오를 펴면 카메라는 고르는 쪽 판에만 선다.
                .foldConfined()
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                stat("\(route.estimatedMinutes)", "분")
                stat("\(route.stopCount)", "정거장")
                stat("\(route.transferCount)", "번 환승")
                if route.throughCount > 0 { stat("\(route.throughCount)", "번 직통") }
                Spacer()
            }
            RouteStrip(route: route, height: 10)
            Button { TripSession.shared.start(route) } label: {
                Label("이 길로 안내 시작", systemImage: "location.north.line.fill")
                    .font(.headline.weight(.heavy))
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.indigo)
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

    var body: some View {
        GeometryReader { geo in
            Path { p in
                p.move(to: CGPoint(x: geo.size.width / 2, y: 0))
                p.addLine(to: CGPoint(x: geo.size.width / 2, y: geo.size.height))
            }
            .stroke(color, style: style == .ride
                    ? StrokeStyle(lineWidth: 6, lineCap: .round)
                    : StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 7]))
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
        .accessibilityLabel("\(title). \(station.ja), 역 번호 \(station.code)")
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
    @State private var showStops = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Rail(color: segment.line.swiftColor)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    LineChip(line: segment.line)
                    Spacer()
                    Text(segment.line.operatorKo)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.inkSoft)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("표지판에서 이 글자를 찾으세요")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.inkSoft)
                    DirectionSign(segment: segment)
                }

                if let split = TripGuide.Leg(segments: [segment] + (through.map { [$0] } ?? [])).cars {
                    CarAdvice(split: split)
                }

                DestinationMap(segment: segment, through: through)

                ServiceChart(segment: segment)

                stops

                Button(action: onScan) {
                    HStack(spacing: 8) {
                        Image(systemName: "camera.viewfinder")
                        Text("승강장에서 열차 비춰 보기")
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.indigoFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .card()
            .padding(.vertical, 6)
        }
    }

    private var stops: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy) { showStops.toggle() }
            } label: {
                HStack {
                    Text("\(segment.stopCount)정거장")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.ink)
                    Text("\(segment.alighting.ko)까지")
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkSoft)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .rotationEffect(.degrees(showStops ? 180 : 0))
                        .foregroundStyle(Theme.inkSoft)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showStops ? "펼침" : "접힘")

            if showStops {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(segment.stations.enumerated()), id: \.element.code) { i, s in
                        HStack(spacing: 10) {
                            StationMark(code: s.code, color: segment.line.swiftColor, size: 24)
                            Text(s.ja).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text(s.ko).font(.caption).foregroundStyle(Theme.inkSoft)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                        .opacity(i == 0 || i == segment.stations.count - 1 ? 1 : 0.85)
                    }
                }
                .transition(.opacity)
            }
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
                    Label("\(Josa.ro(to.line.nameKo)) 이어 가는 열차면 그대로 타고 가요", systemImage: "arrow.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.ink)
                    Text("\(from.alighting.ko)에서 끝나는 열차면 내려서 \(to.headingSign) 열차로 갈아타세요")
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
                StopNode(station: from.alighting, line: from.line, title: "\(from.alighting.ko)에서 내려 갈아타요", kind: .transfer,
                         above: (from.line.swiftColor, .ride), below: (Theme.inkSoft, .walk))
                HStack(alignment: .top, spacing: 12) {
                    Rail(color: Theme.inkSoft, style: .walk)
                    walk
                        .padding(.vertical, 8)
                }
                StopNode(station: to.boarding, line: to.line, title: "\(to.line.nameKo) 타는 곳", kind: .transfer,
                         above: (Theme.inkSoft, .walk), below: (to.line.swiftColor, .ride))
            }
        }
    }

    private var walk: some View { TransferInstructions(from: from, to: to) }
}
