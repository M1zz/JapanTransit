import Foundation
import OSLog
import TrainBoardKit

// MARK: - Route

/// One ride on one line, in travel order.
struct RouteSegment: Hashable, Identifiable {
    let line: RailLine
    /// Station indices on `line`, boarding first. On a circular line they wrap.
    let indices: [Int]
    /// +1 = station numbers go up (G09 → G10), -1 = down.
    let step: Int

    var id: String { "\(line.id):\(indices.map(String.init).joined(separator: ","))" }
    var stations: [RailStation] { indices.map { line.stations[$0] } }
    var boarding: RailStation { line.stations[indices[0]] }
    var alighting: RailStation { line.stations[indices[indices.count - 1]] }
    var stopCount: Int { indices.count - 1 }

    /// Riding time on the everyday train: the free service that stops at both
    /// ends and skips some stations in between (the most stopping of those, so
    /// a rare 特快 doesn't set the time). With none, every station counts.
    var rideMinutes: Double {
        let stations = self.stations
        let inside = Set(stations.map(\.ja))
        let stopping = (line.services ?? [])
            .filter { !$0.isPaid }
            .map { Set($0.stops(on: .now)).intersection(inside) }
            .filter { $0.contains(boarding.ja) && $0.contains(alighting.ja) && $0.count < stations.count }
            .max { $0.count < $1.count } ?? inside
        return rideMinutes(stoppingAt: stopping)
    }

    /// Riding time on a train that stops only at `stops` (station names); nil = every station.
    func rideMinutes(stoppingAt stops: Set<String>?) -> Double {
        let stations = self.stations
        var total = 0.0, run = 0.0
        for (a, b) in zip(stations, stations.dropFirst()) {
            run += RailNetwork.haversine(a.lat, a.lng, b.lat, b.lng)
            if stops?.contains(b.ja) ?? true {
                total += Self.minutes(run: run)
                run = 0
            }
        }
        return total
    }

    /// Which way a ride from station index `a` to `b` goes. The one rule for a ride
    /// just planned and one restored from a save: they must agree, or the restored
    /// ride points off the end of the line.
    /// Only a loop wraps round; on a two-station line (上飯田線) the wrap would
    /// read 平安通 → 上飯田 as going up.
    static func step(from a: Int, to b: Int, on line: RailLine) -> Int {
        let count = line.stations.count
        return line.circular ? ((b - a + count) % count == 1 ? 1 : -1) : (b > a ? 1 : -1)
    }

    static func minutes(_ a: RailStation, _ b: RailStation) -> Double {
        minutes(run: RailNetwork.haversine(a.lat, a.lng, b.lat, b.lng))
    }

    /// One run between two stops of `meters`: half a minute standing, ~36 km/h
    /// for the first 1.5 km while the train speeds up, ~90 km/h after that.
    static func minutes(run meters: Double) -> Double {
        0.5 + min(meters, 1500) / 600 + max(meters - 1500, 0) / 1500
    }
}

struct Route: Hashable, Identifiable {
    let segments: [RouteSegment]

    var id: String { segments.map(\.id).joined(separator: "|") }
    var stopCount: Int { segments.map(\.stopCount).reduce(0, +) }
    /// Real changes: getting off and onto another train. A through-service
    /// boundary (the same train carrying on into the next line) is not one.
    var transferCount: Int { max(segments.count - 1, 0) - throughCount }
    /// Boundaries where you stay seated as the train runs on into another line (직통).
    var throughCount: Int {
        zip(segments, segments.dropFirst()).filter { staysOnTrain(between: $0, and: $1) }.count
    }
    /// The company changes only across through-service: one ride, the fares of both added together.
    var faresAddedOnTrain: Bool {
        let changes = zip(segments, segments.dropFirst()).filter { $0.line.operator != $1.line.operator }
        return !changes.isEmpty && changes.allSatisfy { staysOnTrain(between: $0, and: $1) }
    }
    /// Rough minutes: riding time from distance, ~8 min a change (walk + wait).
    var estimatedMinutes: Int {
        Int((segments.map(\.rideMinutes).reduce(0, +) + Double(transferCount) * RoutePlanner.transferMinutes).rounded())
    }
    /// Transfers that change company (Metro ↔ Toei ↔ JR): a separate fare and
    /// often a second ticket gate.
    var operatorChanges: Int {
        zip(segments, segments.dropFirst()).filter { $0.line.operator != $1.line.operator }.count
    }
}

/// 가장 싼 길보다 돈을 더 내고 얻는 것.
struct Tradeoff: Hashable {
    enum Gain: Hashable { case faster(minutes: Int), fewerTransfers(Int), sameTime, slower }
    let baseYen: Int
    let extraYen: Int
    let gain: Gain

    /// 더 내는 만큼 얻는 것이 있는지
    var isWorthConsidering: Bool {
        switch gain {
        case .faster, .fewerTransfers: true
        case .sameTime, .slower: false
        }
    }

    var text: String {
        switch gain {
        case .faster(let minutes): String(localized: "\(baseYen)엔 길보다 \(extraYen)엔 더 들지만 약 \(minutes)분 빨라요")
        case .fewerTransfers(let count): String(localized: "\(baseYen)엔 길보다 \(extraYen)엔 더 들지만 \(count)번 덜 갈아타요")
        case .sameTime: String(localized: "\(baseYen)엔 길과 시간은 비슷한데 \(extraYen)엔 더 들어요")
        case .slower: String(localized: "\(baseYen)엔 길보다 느린데 \(extraYen)엔 더 들어요")
        }
    }
}

// MARK: - Planner

struct RoutePlanner {
    let network: RailNetwork

    private struct Node: Hashable {
        let line: Int
        let index: Int
    }

    /// A change of trains: walking to the other platform and waiting.
    static let transferMinutes: Double = 8
    /// 직통으로 다른 노선에 들어갈 때: 내리지 않으니 갈아타는 값은 없고, 같은 값이면 한 노선으로 가는 길을 먼저 고르게 조금만 둔다.
    static let throughCost: Double = 1

    /// Fastest route, then the ones that differ from it: fewest transfers, fewest
    /// company changes (each company charges its own fare), and a way that does
    /// not use the fastest route's main line.
    /// `from` and `to` are place ids. Cities connect only where a line runs between them.
    /// `avoiding` leaves lines out (line ids): the way round a line that has stopped running.
    func routes(from: String, to: String, avoiding: Set<String> = []) -> [Route] {
        guard let a = network.place(from), let b = network.place(to), a.id != b.id else { return [] }
        // 길을 네 번까지 찾는다(가장 빠른 길 · 덜 갈아타는 길 · 회사를 덜 바꾸는 길 · 다른 길)
        let state = Log.signposter.beginInterval("Find routes")
        defer { Log.signposter.endInterval("Find routes", state) }
        let from = a.id, to = b.id
        var result: [Route] = []
        func add(_ r: Route?) {
            if let r, !result.contains(r) { result.append(r) }
        }
        add(shortest(from: from, to: to, transferCost: Self.transferMinutes, avoiding: avoiding))
        guard let fastest = result.first else { return [] }
        // 가장 덜 갈아타는 길: 안 갈아타고 갈 수 있으면 반드시 보인다. 너무 돌아가면 조금 덜 갈아타는 길로 물러선다.
        if let r = shortest(from: from, to: to, transferCost: 1000, avoiding: avoiding),
           r.estimatedMinutes <= fastest.estimatedMinutes + Self.savingMinutes {
            add(r)
        } else {
            add(shortest(from: from, to: to, transferCost: 30, avoiding: avoiding))
        }
        // 회사를 덜 바꾸는 길: 회사마다 요금을 따로 내므로 대개 더 싸다. 실제로 덜 바꿀 때만.
        if fastest.operatorChanges > 0,
           let r = shortest(from: from, to: to, transferCost: Self.transferMinutes, operatorCost: 40, avoiding: avoiding),
           r.operatorChanges < fastest.operatorChanges {
            add(r)
        }
        // 다른 길: 가장 오래 타는 노선을 빼고. 너무 돌아가면 내놓지 않는다.
        if let main = fastest.segments.max(by: { $0.rideMinutes < $1.rideMinutes }),
           let r = shortest(from: from, to: to, transferCost: Self.transferMinutes, avoiding: avoiding.union([main.line.id])),
           r.estimatedMinutes <= fastest.estimatedMinutes + Self.detourMinutes {
            add(r)
        }
        // 가장 싼 길: 요금을 아는 회사만으로 가는 길을 따로 찾아, 지금까지 나온 길보다 쌀 때만.
        if fastest.segments.contains(where: { FareTable.shared.knows($0.line.operator) }) {
            let known = result.compactMap(\.fare?.yen).min() ?? .max
            let cheapest = FareTable.companySets
                .compactMap { companies in
                    let others = Set(network.lines.filter { !companies.contains($0.operator) }.map(\.id))
                    return shortest(from: from, to: to, transferCost: Self.transferMinutes, avoiding: avoiding.union(others))
                }
                .filter { $0.estimatedMinutes <= fastest.estimatedMinutes + Self.savingMinutes }
                .compactMap { r in r.fare.map { (route: r, yen: $0.yen) } }
                .min { ($0.yen, $0.route.estimatedMinutes) < ($1.yen, $1.route.estimatedMinutes) }
            if let cheapest, cheapest.yen < known { add(cheapest.route) }
        }
        return Self.pickFirst(result.sorted { ($0.estimatedMinutes, $0.transferCount) < ($1.estimatedMinutes, $1.transferCount) })
    }

    /// 맨 앞은 추천이다. 가장 빠른 길이 더 비싸기만 하고 얻는 것이 없으면 가장 싼 길을 앞에 둔다.
    private static func pickFirst(_ routes: [Route]) -> [Route] {
        guard let first = routes.first, let trade = tradeoff(for: first, in: routes), !trade.isWorthConsidering,
              let i = routes.firstIndex(where: { $0.fare?.yen == trade.baseYen }) else { return routes }
        var picked = routes
        picked.insert(picked.remove(at: i), at: 0)
        return picked
    }

    /// A different way is worth showing only when it costs at most this much more time.
    static let detourMinutes = 15
    /// 덜 갈아타거나 돈을 아끼려고 이만큼까지는 더 걸려도 보여 준다.
    static let savingMinutes = 30

    /// 목록에서 가장 싼 길. 요금을 모르는 길이 섞이면 가장 싸다고 말하지 않는다.
    static func isCheapest(_ route: Route, in routes: [Route]) -> Bool {
        let fares = routes.compactMap(\.fare?.yen)
        guard let mine = route.fare?.yen, fares.count == routes.count, let low = fares.min(), let high = fares.max() else { return false }
        return mine == low && low < high
    }

    /// 돈을 더 낼 만한 길인지: 목록에서 가장 싼 길과 견준다. 요금을 모르거나 더 비싸지 않으면 nil.
    static func tradeoff(for route: Route, in routes: [Route]) -> Tradeoff? {
        let priced = routes.compactMap { r in r.fare.map { (route: r, yen: $0.yen) } }
        guard let yen = route.fare?.yen,
              let base = priced.min(by: { ($0.yen, $0.route.estimatedMinutes) < ($1.yen, $1.route.estimatedMinutes) }),
              yen > base.yen else { return nil }
        // 시간은 어림이다. 5분이나 두 길의 20% 안쪽 차이는 빠르다 · 느리다고 말하지 않는다.
        let slack = max(5, Int((Double(max(route.estimatedMinutes, base.route.estimatedMinutes)) * 0.2).rounded(.up)))
        let saved = base.route.estimatedMinutes - route.estimatedMinutes
        let fewer = base.route.transferCount - route.transferCount
        let gain: Tradeoff.Gain
        if saved > slack { gain = .faster(minutes: saved) }
        else if saved < -slack { gain = .slower }
        else { gain = fewer > 0 ? .fewerTransfers(fewer) : .sameTime }
        return Tradeoff(baseYen: base.yen, extraYen: yen - base.yen, gain: gain)
    }

    /// Label for a route in a list sorted by `routes(from:to:)`: the first is the
    /// pick; a later one says what it really does better.
    static func label(for route: Route, in routes: [Route]) -> String {
        if isCheapest(route, in: routes) { return String(localized: "가장 싼 길") }
        guard let first = routes.first, route != first else { return String(localized: "추천") }
        if route.transferCount < first.transferCount { return String(localized: "환승 적게") }
        // 금액이 보이는 두 길이면 요금은 숫자가 말한다. 모를 때만 회사 수로 어림한다
        if (route.fare == nil || first.fare == nil), route.operatorChanges < first.operatorChanges {
            return route.operatorChanges == 0 ? String(localized: "요금 한 번") : String(localized: "요금 덜 나뉨")
        }
        return String(localized: "다른 길")
    }

    private func shortest(from: String, to: String, transferCost: Double, operatorCost: Double = 0, avoiding: Set<String>) -> Route? {
        let lines = network.lines
        guard network.place(from) != nil, network.place(to) != nil else { return nil }
        let lineIndex = Dictionary(lines.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        // A station joined by an indoor passage counts as the same place to start
        // from or arrive at: reaching モノレール 羽田空港第1ターミナル is reaching
        // 京急 羽田空港第1・第2ターミナル. Street walks (outside) don't.
        func nodes(around id: String) -> [Node] {
            network.transferNames(at: id)
                .filter { $0 == id || !network.isOutsideTransfer(from: id, to: $0) }
                .flatMap { network.place($0)?.stops ?? [] }
                .filter { !avoiding.contains($0.lineID) }
                .compactMap { s in lineIndex[s.lineID].map { Node(line: $0, index: s.index) } }
        }
        let starts = nodes(around: from)
        let goals = Set(nodes(around: to))

        var dist: [Node: Double] = [:]
        var prev: [Node: Node] = [:]
        var queue = MinHeap<Node>()
        for s in starts {
            dist[s] = 0
            queue.push(s, 0)
        }

        func neighbours(_ n: Node) -> [(Node, Double)] {
            let line = lines[n.line]
            let count = line.stations.count
            var out: [(Node, Double)] = []
            for d in [-1, 1] {
                var j = n.index + d
                if line.circular { j = (j + count) % count }
                if j >= 0, j < count, j != n.index {
                    out.append((Node(line: n.line, index: j), RouteSegment.minutes(line.stations[n.index], line.stations[j])))
                }
            }
            // Transfers: the same station name on another line, or a station
            // you walk to inside (浜松町 → 大門) for a little more.
            let name = line.placeID(line.stations[n.index])
            // 여기까지 타고 온 방향. 이 방향으로 다른 노선에 그대로 들어가는 열차(직통)는 갈아타는 것이 아니다.
            let arrivingStep = prev[n].flatMap { p in p.line == n.line ? (line.circular ? ((n.index - p.index + count) % count == 1 ? 1 : -1) : (n.index > p.index ? 1 : -1)) : nil }
            let through = Set((line.continuations ?? [])
                .filter { $0.atStation == line.stations[n.index].ja && $0.step == arrivingStep }
                .map(\.intoLine))
            for other in network.transferNames(at: name) {
                // Walking to a differently named station, or out on the street, costs more.
                let walk = (other == name ? 0 : 2.0) + (network.isOutsideTransfer(from: name, to: other) ? 4 : 0)
                for s in network.place(other)?.stops ?? [] {
                    guard !avoiding.contains(s.lineID), let li = lineIndex[s.lineID], li != n.line || other != name else { continue }
                    // 직통: 앉은 채로 넘어간다. 두 노선이 여러 역을 함께 쓸 때(札幌 · 苗穂 · 白石) 직통역에서 넘어가게 한다.
                    if other == name, through.contains(lines[li].id) {
                        out.append((Node(line: li, index: s.index), Self.throughCost))
                        continue
                    }
                    let fare = lines[li].operator == line.operator ? 0 : operatorCost
                    out.append((Node(line: li, index: s.index), transferCost + walk + fare))
                }
            }
            return out
        }

        var done = Set<Node>()
        var reached: Node?
        while let (d, n) = queue.pop() {
            if done.contains(n) { continue }
            done.insert(n)
            if goals.contains(n) { reached = n; break }
            for (m, w) in neighbours(n) where !done.contains(m) {
                let nd = d + w
                if nd < dist[m, default: .infinity] {
                    dist[m] = nd
                    prev[m] = n
                    queue.push(m, nd)
                }
            }
        }
        guard var cur = reached else { return nil }
        var path = [cur]
        while let p = prev[cur] {
            path.append(p)
            cur = p
        }
        path.reverse()
        let segs = segments(of: path)
        return segs.isEmpty ? nil : Route(segments: segs)
    }

    /// Splits a node path into rides: a run of nodes on one line is one segment;
    /// a hop to another line is a transfer (and leaves no ride of its own).
    private func segments(of path: [Node]) -> [RouteSegment] {
        let lines = network.lines
        var segs: [RouteSegment] = []
        var run: [Node] = []
        func flush() {
            defer { run = [] }
            guard run.count >= 2 else { return }
            let line = lines[run[0].line]
            segs.append(RouteSegment(line: line, indices: run.map(\.index),
                                     step: RouteSegment.step(from: run[0].index, to: run[1].index, on: line)))
        }
        for n in path {
            if let last = run.last, last.line != n.line { flush() }
            // Riding through a loop break (都庁前) means changing trains there:
            // end this ride at the break and start a new one from it.
            if run.count >= 2, let brk = lines[n.line].loopBreak,
               let last = run.last, lines[last.line].stations[last.index].ja == brk {
                flush()
                run.append(last)
            }
            run.append(n)
        }
        flush()
        return segs
    }
}

// MARK: - Changing trains

extension Route {
    /// True when the train you're on simply carries on into the next ride
    /// (大江戸線 都庁前): no change needed, just stay on.
    func staysOnTrain(between a: RouteSegment, and b: RouteSegment) -> Bool {
        (a.line.continuations ?? []).contains {
            $0.step == a.step && $0.atStation == a.alighting.ja && $0.intoLine == b.line.id && $0.intoStep == b.step
        }
    }
}

// MARK: - Which way to go

extension RouteSegment {
    /// What the platform sign says this way goes to — "○○方面".
    /// Non-circular: the line's end. Circular: the next two major stations
    /// the line's signs use (山手線: 上野・池袋), or the next two stops.
    var headingStations: [RailStation] {
        let all = line.stations
        guard line.circular else { return [step > 0 ? all[all.count - 1] : all[0]] }
        let count = all.count
        let ahead = (1..<count).map { all[(indices[0] + step * $0 + count * count) % count] }
        if let majors = line.directionLandmarks?.majorStations, !majors.isEmpty {
            let picked = ahead.filter { majors.contains($0.ja) }.prefix(2)
            if !picked.isEmpty { return Array(picked) }
        }
        return Array(ahead.prefix(2))
    }

    /// "上野・池袋方面" — the text to look for on the sign.
    var headingSign: String { headingStations.map(\.ja).joined(separator: "・") + "方面" }
    /// "우에노·이케부쿠로 방면" / "Toward Ueno·Ikebukuro"
    var heading: String { String(localized: "\(headingStations.map(\.name).joined(separator: "·")) 방면") }

    /// Loop direction word on the sign (外回り / 内回り), if the line has one.
    var loopSign: String? {
        guard line.circular else { return nil }
        return step > 0 ? line.circularForwardSign : line.circularBackwardSign
    }

    /// Destinations of trains that run on past the line's end in this direction,
    /// plus those that branch off after you've got off — both are fine to board.
    var throughTermini: [String] {
        let names = line.circular ? [] : ((step > 0 ? line.throughTermini?.end : line.throughTermini?.start) ?? [])
        return names + junctionTermini.ok
    }

    /// Trains that leave this line at a junction (泉岳寺 → 京急, 中洲川端 → 箱崎線,
    /// 環状線 天王寺 → 関西空港): wrong if they branch off before your stop — the
    /// junction lies on your ride short of where you get off — fine otherwise.
    var junctionTermini: (ok: [String], wrong: [String]) {
        guard let j = line.junctionTermini,
              let at = line.stations.firstIndex(where: { $0.ja == j.atStation }) else { return ([], []) }
        let names = (step > 0 ? j.towardEnd : j.towardStart) ?? []
        let branchesBeforeStop = indices.dropLast().contains(at)
        return branchesBeforeStop ? ([], names) : (names, [])
    }

    /// The judge for the camera: which destinations on a board mean "board".
    func boardJudge() -> TrainBoardJudge {
        let all = line.stations
        let count = all.count
        let board = indices[0], dest = indices[indices.count - 1]
        var forward = Set<String>()
        var backward = Set<String>()
        var next = Set<String>()

        if line.circular {
            // Every station along the way is a fine thing to see on the front;
            // the loop word (外回り/内回り) settles it when shown.
            forward.formUnion(indices.dropFirst().map { all[$0].ja })
            if let s = loopSign { forward.insert(s) }
            let opposite = step > 0 ? line.circularBackwardSign : line.circularForwardSign
            if let s = opposite { backward.insert(s) }
            // Stations just behind the boarding point mean the other way round.
            for k in 1...3 { backward.insert(all[(board - step * k + count * 4) % count].ja) }
            forward.formUnion(junctionTermini.ok)
            backward.formUnion(junctionTermini.wrong)
            forward.subtract(junctionTermini.wrong)
            backward.subtract(forward)
        } else {
            if step > 0 {
                forward.formUnion(all[dest...].map(\.ja))
                backward.formUnion(all[..<dest].map(\.ja))
                forward.formUnion(throughTermini)
                backward.formUnion(line.throughTermini?.start ?? [])
            } else {
                forward.formUnion(all[...dest].map(\.ja))
                backward.formUnion(all[(dest + 1)...].map(\.ja))
                forward.formUnion(throughTermini)
                backward.formUnion(line.throughTermini?.end ?? [])
            }
            backward.formUnion(junctionTermini.wrong)
            forward.subtract(junctionTermini.wrong)
            backward.subtract(forward)
            backward.remove(all[board].ja)
            // 다음 역이 없으면(끝 역에서 밖으로 향하는 잘못된 구간) 죽지 말고 다음 역 힌트만 뺀다
            if all.indices.contains(board + step) {
                let n = all[board + step].ja
                if !forward.contains(n) {
                    next.insert(n)
                    backward.remove(n)
                }
            }
        }

        // A paid train never "stops" for a regular ticket: judge it as skipping.
        let services = line.skippingServices.map {
            TrainService(id: $0.id, signWords: $0.signWords, stops: $0.isPaid ? [] : Set($0.stops(on: .now)))
        }
        return TrainBoardJudge(forward: forward, backward: backward, nextStop: next,
                               boarding: boarding.ja, destination: alighting.ja, services: services)
    }
}

// MARK: - Which trains at this platform (行先)

/// What the destination on a train or board means for this ride. One platform
/// serves trains to many places: only some of them reach your stop.
struct DestinationGuide: Hashable {
    /// Destinations that reach your stop: the line's end, places beyond it on
    /// another company's line, branches that split off after you've got off.
    let ok: [String]
    /// Destinations that leave the line before your stop, and where they branch.
    let branchingOff: [String]
    let junction: RailStation?
    /// Stations short of yours: a train that ends at one of these doesn't get there.
    let shortOfStop: [RailStation]
    /// The loop word (内回り) on a circular line.
    let loopSign: String?
}

extension RouteSegment {
    var destinationGuide: DestinationGuide {
        let junctions = junctionTermini
        let end = line.circular ? [] : headingStations.map(\.ja)
        // A branch is worth drawing when it splits off before your stop, or
        // further along the way you're going (not behind where you boarded).
        let junction = line.stations.firstIndex { $0.ja == line.junctionTermini?.atStation }.flatMap { at -> RailStation? in
            let dest = indices[indices.count - 1]
            let ahead = line.circular || indices.contains(at) || (step > 0 ? at > dest : at < dest)
            return !junctions.wrong.isEmpty || (!junctions.ok.isEmpty && ahead) ? line.stations[at] : nil
        }
        return DestinationGuide(
            ok: (end + throughTermini).uniqued(),
            branchingOff: junctions.wrong,
            junction: junction,
            // Loop trains go all the way round: none ends short of your stop.
            shortOfStop: line.circular ? [] : Array(stations.dropFirst().dropLast()),
            loopSign: loopSign)
    }
}

extension RouteSegment {
    /// The camera read `name` as a wrong destination: is it a station on this
    /// ride short of yours (a train that ends early) rather than the other way?
    func endsShort(at name: String) -> Bool {
        destinationGuide.shortOfStop.contains { TrainBoardJudge.normalizeStation($0.ja) == name }
    }
}

// MARK: - Train types (各停 · 急行 · 快速)

/// One train type over this ride: where it stops, whether to board, how long.
struct ServiceOption: Hashable, Identifiable {
    enum Verdict: Hashable { case board, skipsYourStop, needsPaidSeat }
    let id: String
    /// The word on the train and board: 各停, 急行, 快速.
    let sign: String
    let name: String
    let verdict: Verdict
    /// One flag per station of the ride, boarding first: does it stop there?
    let stopsAt: [Bool]
    /// Riding minutes on this type; nil when you shouldn't board it.
    let minutes: Int?
    let holidaySkipNames: [String]
}

extension RouteSegment {
    /// Every train type on this line for this ride, the all-stations train first.
    /// Empty when the line has only all-stations trains: nothing to choose.
    var serviceOptions: [ServiceOption] {
        let skipping = line.skippingServices
        guard !skipping.isEmpty else { return [] }
        let stations = self.stations
        let all = Set(line.stations.map(\.ja))
        func option(_ s: RailService) -> ServiceOption {
            let stops = Set(s.stops(on: .now))
            let verdict: ServiceOption.Verdict = s.isPaid ? .needsPaidSeat
                : stops.contains(boarding.ja) && stops.contains(alighting.ja) ? .board : .skipsYourStop
            return ServiceOption(
                id: s.id, sign: s.signWords.first ?? "", name: s.name, verdict: verdict,
                stopsAt: stations.map { stops.contains($0.ja) },
                minutes: verdict == .board ? Int(rideMinutes(stoppingAt: stops).rounded()) : nil,
                holidaySkipNames: (s.holidaySkips ?? []).map { ja in line.stations.first { $0.ja == ja }?.name ?? ja })
        }
        // The all-stations train as the line names it (普通; 快速 on 中央線快速,
        // whose 快速 stops everywhere on weekdays), or 各停 when the data has none.
        let named = (line.services ?? []).first { Set($0.stops) == all && !$0.signWords.isEmpty }
        let local = named.map(option) ?? ServiceOption(
            id: "local", sign: "各停", name: String(localized: "각역정차"), verdict: .board, stopsAt: stations.map { _ in true },
            minutes: Int(rideMinutes(stoppingAt: nil).rounded()), holidaySkipNames: [])
        return [local] + skipping.filter { $0.id != named?.id }.map(option)
    }
}

// MARK: - Changing trains: the walk

/// The walk between two rides: same station or a differently named one, inside
/// the gates or out on the street, and how far when the stations lie apart.
struct TransferWalk: Hashable {
    let from: RailStation
    let to: RailStation
    /// The sign you follow shows another station name (原宿 → 明治神宮前).
    let renamed: Bool
    /// Leaves the ticket gates and walks on the street.
    let outside: Bool
    /// Another company: a second gate and a separate fare.
    let changesOperator: Bool
    /// Straight-line metres between the two stations, when they lie far enough
    /// apart for the number to mean something. Stations of one company share a
    /// coordinate, so short walks have no number.
    let meters: Int?

    /// Walking minutes for `meters`: corridors and stairs make the way about
    /// 1.4× the straight line, at 75 m a minute.
    var minutes: Int? { meters.map { Int((Double($0) * 1.4 / 75).rounded(.up)) } }
}

extension RouteSegment {
    func walk(to next: RouteSegment, in network: RailNetwork = .shared) -> TransferWalk {
        let a = alighting, b = next.boarding
        let meters = RailNetwork.haversine(a.lat, a.lng, b.lat, b.lng)
        return TransferWalk(
            from: a, to: b,
            renamed: a.ja != b.ja,
            outside: network.isOutsideTransfer(from: line.placeID(a), to: next.line.placeID(b)),
            changesOperator: line.operator != next.line.operator,
            meters: meters >= 150 ? Int((meters / 10).rounded()) * 10 : nil)
    }
}

// MARK: - Which exit

/// An exit of the arrival station and the place it leads to.
struct ExitHint: Hashable, Identifiable {
    let spot: Spot
    let exit: String
    let walkMinutes: Int?
    var id: String { spot.id + exit }
}

extension RailNetwork {
    /// Exits worth knowing at place `id`: one per nearby spot that names its exit,
    /// nearest first. `preferring` puts spots reached by that line first.
    func exits(at id: String, preferring lineID: String? = nil) -> [ExitHint] {
        spots.flatMap { spot -> [(ExitHint, Bool)] in
            let hits = spot.stations.filter { place(for: $0, in: spot)?.id == id && !($0.exit ?? "").isEmpty }
            guard let a = hits.first(where: { $0.line == lineID }) ?? hits.first else { return [] }
            return [(ExitHint(spot: spot, exit: a.exit ?? "", walkMinutes: a.walkMinutes), a.line == lineID)]
        }
        .sorted { ($0.1 ? 0 : 1, $0.0.walkMinutes ?? 99, $0.0.spot.ko) < ($1.1 ? 0 : 1, $1.0.walkMinutes ?? 99, $1.0.spot.ko) }
        .map(\.0)
    }
}

// MARK: - When a line stops running

extension RoutePlanner {
    /// The way round `segment`'s line. A line split over several files
    /// (大江戸線 E · Et) is left out as a whole.
    func detours(around segment: RouteSegment, of route: Route) -> [Route] {
        guard let first = route.segments.first, let last = route.segments.last else { return [] }
        let stopped = Set(network.lines.filter {
            $0.operator == segment.line.operator && $0.nameJa == segment.line.nameJa
        }.map(\.id))
        return routes(from: first.line.placeID(first.boarding), to: last.line.placeID(last.alighting), avoiding: stopped)
    }
}

/// Last trains leave around midnight; the app has no timetable, so late at
/// night it says to check the board.
enum LastTrain {
    static func isNear(_ date: Date = .now) -> Bool {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        let hour = c.component(.hour, from: date)
        return hour >= 23 || hour < 5
    }
}

// MARK: - Min-heap

/// Binary min-heap keyed by cost — the Dijkstra frontier.
struct MinHeap<Element> {
    private var items: [(cost: Double, element: Element)] = []

    mutating func push(_ element: Element, _ cost: Double) {
        items.append((cost, element))
        var i = items.count - 1
        while i > 0 {
            let parent = (i - 1) / 2
            guard items[i].cost < items[parent].cost else { break }
            items.swapAt(i, parent)
            i = parent
        }
    }

    mutating func pop() -> (Double, Element)? {
        guard !items.isEmpty else { return nil }
        items.swapAt(0, items.count - 1)
        let top = items.removeLast()
        var i = 0
        while true {
            let l = 2 * i + 1, r = l + 1
            var m = i
            if l < items.count, items[l].cost < items[m].cost { m = l }
            if r < items.count, items[r].cost < items[m].cost { m = r }
            guard m != i else { break }
            items.swapAt(i, m)
            i = m
        }
        return (top.cost, top.element)
    }
}
