import Foundation
import TrainBoardKit

// MARK: - 역 이름 표지판: 여기서 내려도 되나

/// 타고 가는 동안 역 이름 표지판(駅名標)을 비추면 내릴지 말지를 답한다.
/// 표지판에는 이 역과 앞뒤 역 이름이 함께 적혀 있다: 이어진 세 역이 보이면 가운데가, 둘이면 크게 적힌 쪽이 이 역이다.
struct StationSignJudge {
    enum Verdict: Equatable {
        /// 내릴 역. `transfer`: 내려서 갈아탄다.
        case alight(station: String, transfer: Bool)
        /// 아직 아니다. `transferYen`: 갈아탈 수 있는 역일 때 갈아타면 더 드는 돈(모르면 0).
        case stay(station: String, left: Int, transferYen: Int?)
        /// 내릴 역을 지나왔다.
        case passed(station: String, back: Int)
        /// 탄 역보다 뒤다: 반대 방향 열차를 탔다.
        case wrongWay(station: String, back: Int)
        /// 이 역이 어디인지 가릴 수 없다 (표지판 한쪽만 보인다).
        case unclear
    }

    /// 열차가 가는 방향으로 늘어선 역 이름. 탄 역 앞과 내릴 역 뒤도 든다.
    let track: [String]
    let boarding: Int
    let alighting: Int
    let isLastLeg: Bool
    /// 지나가는 역에서 갈아탈 때 더 드는 돈. 갈아탈 수 있는 역만 든다.
    let transferYen: [String: Int]

    /// `alternatives`: 같은 출발 · 도착의 다른 길. 이 열차가 지나가는 역에서 갈아타는 길이 얼마나 더 드는지 본다.
    init(leg: TripGuide.Leg, route: Route, alternatives: [Route] = [], network: RailNetwork = .shared) {
        let riding = leg.stops.map(\.station.ja)
        var seen = Set(riding)
        func beyond(_ seg: RouteSegment, from index: Int, step: Int) -> [String] {
            let all = seg.line.stations
            var names: [String] = []
            var i = index + step
            // 순환선은 끝이 없다: 앞뒤 세 역까지만 본다
            while seg.line.circular ? names.count < 3 : all.indices.contains(i) {
                let name = all[(i % all.count + all.count) % all.count].ja
                guard seen.insert(name).inserted else { break }
                names.append(name)
                i += step
            }
            return names
        }
        let before = beyond(leg.first, from: leg.first.indices[0], step: -leg.first.step)
        let after = beyond(leg.last, from: leg.last.indices[leg.last.indices.count - 1], step: leg.last.step)
        track = before.reversed() + riding + after
        boarding = before.count
        alighting = before.count + riding.count - 1
        isLastLeg = route.segments.last == leg.last

        var yen: [String: Int] = [:]
        for stop in leg.stops.dropFirst().dropLast() {
            let place = stop.line.placeID(stop.station)
            guard Set(network.transferLines(at: place).map(\.id)).count > 1 else { continue }
            // 이 역에서 갈아타는 다른 길 가운데 가장 싼 것과 견준다. 요금을 모르면 금액 없이 말한다
            let extra = alternatives
                .filter { alt in zip(alt.segments, alt.segments.dropFirst()).contains { a, b in
                    a.line.placeID(a.alighting) == place && !alt.staysOnTrain(between: a, and: b) } }
                .compactMap { alt in alt.fare.flatMap { f in route.fare.map { f.yen - $0.yen } } }
                .min()
            yen[stop.station.ja] = max(extra ?? 0, 0)
        }
        transferYen = yen
    }

    /// 한 화면에서 읽은 줄들로 판정한다. 이 노선의 역 이름이 없으면 nil.
    func judge(rows: [String]) -> Verdict? {
        judge(texts: rows.map { ($0, 0) })
    }

    /// 카메라가 읽은 글자 조각으로 판정한다. 글자 크기를 알아 줄만 볼 때보다 더 가린다.
    func judge(boxes: [TrainBoardJudge.TextBox]) -> Verdict? {
        judge(texts: boxes.map { ($0.text, $0.maxY - $0.minY) })
    }

    /// `height`: 글자 높이(모르면 0). 벽 표지판은 이 역을 가장 크게, 다음 역을 작게 적는다.
    private func judge(texts: [(text: String, height: Double)]) -> Verdict? {
        var found: [Int: Double] = [:]
        // 긴 이름부터 찾아 지운다: 上野広小路 를 읽고 그 안의 上野 를 또 세지 않게
        let byLength = track.indices.sorted { track[$0].count > track[$1].count }
        for (text, height) in texts {
            var row = TrainBoardJudge.normalize(text)
            // "田原町 浅草方面" 은 열차가 가는 쪽을 적은 줄이다. 이 역 이름이 아니다
            guard !row.contains("方面") else { continue }
            for i in byLength {
                let name = TrainBoardJudge.normalize(track[i])
                // "銀座線案内" 의 銀座 는 노선 이름이다
                row = row.replacingOccurrences(of: name + "線", with: " ")
                guard row.contains(name) else { continue }
                found[i] = max(found[i] ?? 0, height)
                row = row.replacingOccurrences(of: name, with: " ")
            }
        }
        let seen = found.keys.sorted()
        switch seen.count {
        case 0: return nil
        case 1: return verdict(at: seen[0])
        case 3 where seen[2] - seen[0] == 2: return verdict(at: seen[1])
        default:
            // 이 역과 다음 역만 적힌 표지판: 눈에 띄게 큰 쪽이 이 역이다
            let bySize = found.sorted { $0.value > $1.value }
            return bySize[0].value > bySize[1].value * 1.3 ? verdict(at: bySize[0].key) : .unclear
        }
    }

    func verdict(at i: Int) -> Verdict {
        let name = track[i]
        if i == alighting { return .alight(station: name, transfer: !isLastLeg) }
        if i > alighting { return .passed(station: name, back: i - alighting) }
        if i < boarding { return .wrongWay(station: name, back: alighting - i) }
        return .stay(station: name, left: alighting - i, transferYen: transferYen[name])
    }

    /// 타고 가는 역 목록(`leg.stops`)에서 이 역의 자리. 탄 역 앞이나 내릴 역 뒤면 nil.
    func stopIndex(of verdict: Verdict) -> Int? {
        switch verdict {
        case .alight: alighting - boarding
        case .stay(let station, _, _): track.firstIndex(of: station).map { $0 - boarding }
        case .passed, .wrongWay, .unclear: nil
        }
    }
}

extension StationSignJudge.Verdict {
    /// 답 한 마디.
    var title: String {
        switch self {
        case .alight(_, let transfer): transfer ? String(localized: "여기서 내려 갈아타세요") : String(localized: "여기서 내리세요")
        case .stay(_, _, let yen): yen == nil ? String(localized: "내리지 마세요") : String(localized: "그대로 앉아 계세요")
        case .passed: String(localized: "지나왔어요")
        case .wrongWay: String(localized: "반대 방향으로 왔어요")
        case .unclear: String(localized: "표지판 전체를 비춰 주세요")
        }
    }

    /// 까닭 한 줄.
    var detail: String? {
        switch self {
        case .alight, .unclear: nil
        case .stay(_, let left, let yen):
            if let yen, yen > 0 { String(localized: "갈아타면 \(yen)엔 더 들어요. \(left)정거장 더 가요") }
            else if yen != nil { String(localized: "갈아타지 않아도 돼요. \(left)정거장 더 가요") }
            else { String(localized: "\(left)정거장 더 가요") }
        case .passed(_, let back), .wrongWay(_, let back): String(localized: "반대편 열차로 \(back)정거장")
        }
    }

    var station: String? {
        switch self {
        case .alight(let s, _), .stay(let s, _, _), .passed(let s, _), .wrongWay(let s, _): s
        case .unclear: nil
        }
    }
}
