import Foundation
import OSLog

// MARK: - Fares (data/fares.json)
//
// 요금은 어림하지 않는다. 회사가 공표한 거리별 요금표와 요금 계산용 킬로로 셈하고,
// 표가 없는 회사가 끼거나 규칙이 갈리는 길이면 nil: 틀린 금액보다 없는 편이 낫다.
// 표는 scripts/make_fares.py 가 만들고 도에이 공개 요금 · JR동일본 공표 구간 요금과 대조한다.

/// 어른 한 사람의 편도 요금(엔).
struct Fare: Hashable {
    let ic: Int
    let ticket: Int

    static func + (a: Fare, b: Fare) -> Fare { Fare(ic: a.ic + b.ic, ticket: a.ticket + b.ticket) }
    func discounted(by yen: Int) -> Fare { Fare(ic: ic - yen, ticket: ticket - yen) }

    /// 크게 보이고, 길끼리 견주는 금액.
    var yen: Int { yen(FareBasis.current) }
    func yen(_ basis: FareBasis) -> Int { basis == .ticket ? ticket : ic }
}

/// 어느 금액을 기본으로 볼지 (설정 ▸ 기본 요금). 1엔 단위가 낯선 사람이 많아 표가 기본이다.
enum FareBasis: String, CaseIterable {
    case ticket, card

    static let key = "fare.basis"
    static var current: FareBasis { UserDefaults.standard.string(forKey: key).flatMap(FareBasis.init) ?? .ticket }

    var other: FareBasis { self == .ticket ? .card : .ticket }
    var symbol: String { self == .ticket ? "ticket.fill" : "creditcard.fill" }
}

final class FareTable {
    static let shared = FareTable()

    private struct File: Decodable {
        /// 메트로 ↔ 도에이 할인과, 할인이 되는 환승역 [메트로 역, 도에이 역]
        struct Discount: Decodable { let operators: [String]; let yen: Int; let stations: [[String]] }
        /// 두 회사 사이에 개찰구가 없는 역
        struct OpenGates: Decodable { let operators: [String]; let stations: [String] }
        struct Band: Decodable { let km: Double; let ic: Int; let ticket: Int }
        struct Fixed: Decodable { let stations: [String]; let ic: Int; let ticket: Int }
        struct Link: Decodable {
            let a: String, b: String, km: Double
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                a = try c.decode(String.self)
                b = try c.decode(String.self)
                km = try c.decode(Double.self)
            }
        }
        struct Network: Decodable { let `operator`: String; let bands: [Band]; let links: [Link]; let fixed: [Fixed] }
        let transferDiscount: Discount
        let openGates: OpenGates
        let networks: [Network]
    }

    /// 한 회사의 요금: 실제 탄 길과 상관없이 두 역 사이 가장 짧은 길로 셈한다.
    private struct Company {
        let bands: [File.Band]
        let fixed: [File.Fixed]
        /// 역 → 이웃 역과 거리(100m 단위. 소수로 더하면 6.0km 경계가 어긋난다)
        var near: [String: [(station: String, distance: Int)]] = [:]

        init(_ network: File.Network) {
            bands = network.bands
            fixed = network.fixed
            for l in network.links {
                let (a, b, d) = (FareTable.key(l.a), FareTable.key(l.b), Int((l.km * 10).rounded()))
                near[a, default: []].append((b, d))
                near[b, default: []].append((a, d))
            }
        }

        func fares(from start: String) -> [String: Fare] {
            guard near[start] != nil else { return [:] }
            var best = [start: 0]
            var queue = MinHeap<String>()
            queue.push(start, 0)
            while let (d, n) = queue.pop() {
                guard Int(d) == best[n] else { continue }
                for (m, step) in near[n] ?? [] where Int(d) + step < best[m, default: .max] {
                    best[m] = Int(d) + step
                    queue.push(m, d + Double(step))
                }
            }
            var result: [String: Fare] = [:]
            for (station, distance) in best {
                if let f = fixed.first(where: { $0.stations.contains(start) && $0.stations.contains(station) }) {
                    result[station] = Fare(ic: f.ic, ticket: f.ticket)
                } else if let band = bands.first(where: { distance <= Int($0.km * 10) }) {
                    result[station] = Fare(ic: band.ic, ticket: band.ticket)
                }
            }
            return result
        }
    }

    private let companies: [String: Company]
    private let discount: File.Discount?
    private let openGates: File.OpenGates?

    private init(bundle: Bundle = .main) {
        do {
            guard let url = bundle.url(forResource: "fares", withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
            let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
            companies = Dictionary(file.networks.map { ($0.operator, Company($0)) }, uniquingKeysWith: { a, _ in a })
            discount = file.transferDiscount
            openGates = file.openGates
        } catch {
            Log.data.error("fares.json could not be read: \(error, privacy: .public)")
            companies = [:]
            discount = nil
            openGates = nil
        }
    }

    /// 가장 싼 길을 찾을 때 함께 타 보는 회사. 회사를 섞으면 요금이 따로 붙어 대개 더 비싸다.
    static let companySets: [Set<String>] = [["東京メトロ"], ["都営地下鉄"], ["JR東日本"], ["東京メトロ", "都営地下鉄"]]

    func knows(_ company: String) -> Bool { companies[company] != nil }

    private static func key(_ ja: String) -> String { ja.replacingOccurrences(of: "ヶ", with: "ケ") }

    private struct Ride { let company: String; let from: String; var to: String }

    /// 이 길의 요금. 표가 없는 회사가 끼거나 규칙이 갈리면 nil.
    func fare(for route: Route) -> Fare? {
        // 이어진 구간을 회사별로 묶는다
        var rides: [Ride] = []
        for s in route.segments {
            if rides.last?.company == s.line.operator {
                rides[rides.count - 1].to = Self.key(s.alighting.ja)
            } else {
                rides.append(Ride(company: s.line.operator, from: Self.key(s.boarding.ja), to: Self.key(s.alighting.ja)))
            }
        }
        // 개찰구 없이 다른 회사로 넘어가면 어디까지가 어느 회사 요금인지 갈린다
        if let openGates {
            for (a, b) in zip(rides, rides.dropFirst())
            where Set([a.company, b.company]) == Set(openGates.operators) && openGates.stations.contains(a.to) { return nil }
        }
        // 할인으로 묶이는 두 지하철은 함께, 나머지 회사는 탄 만큼 따로 낸다
        let joint = Set(discount?.operators ?? [])
        var total = Fare(ic: 0, ticket: 0)
        var subwayTrips = 0
        for group in rides.chunked(by: { joint.contains($0.company) && joint.contains($1.company) }) {
            if joint.contains(group[0].company) { subwayTrips += 1 }
            guard subwayTrips <= 1, let fare = fare(of: group, on: route) else { return nil }
            total = total + fare
        }
        return total
    }

    private func fare(of group: [Ride], on route: Route) -> Fare? {
        guard let first = group.first, let last = group.last,
              let origin = companies[first.company]?.fares(from: first.from) else { return nil }
        let total: Fare?
        switch group.count {
        case 1: total = origin[last.to]
        case 2: total = connecting(origin, first, last)
        default: total = nil // 두 회사를 두 번 넘게 오가면 할인 규칙이 갈린다
        }
        guard let total else { return nil }
        // 개찰구를 나갔다 갈아탈 때, 거기까지의 요금이 전체보다 비싸면 비싼 쪽을 낸다. 돌아가는 길이라 금액을 말하지 않는다.
        for s in route.segments where s.line.operator == first.company {
            if let part = origin[Self.key(s.alighting.ja)], part.ic > total.ic { return nil }
        }
        return total
    }

    /// 메트로 ↔ 도에이: 어디서 갈아타든 가장 싼 환승역으로 셈하고 70엔을 뺀다.
    private func connecting(_ origin: [String: Fare], _ a: Ride, _ b: Ride) -> Fare? {
        guard let discount, let rest = companies[b.company]?.fares(from: b.to) else { return nil }
        let pairs: [[String]] = a.company == discount.operators[0] ? discount.stations : discount.stations.map { Array($0.reversed()) }
        // 지정된 환승역이 아니면(메트로 新宿 → 도에이 新宿) 할인되지 않는다
        guard pairs.contains([a.to, b.from]) else { return nil }
        let fares = pairs.compactMap { pair -> Fare? in
            guard let x = origin[pair[0]], let y = rest[pair[1]] else { return nil }
            return x + y
        }
        return fares.min { $0.ic < $1.ic }?.discounted(by: discount.yen)
    }
}

private extension Array {
    /// 이웃끼리 `belong` 이면 한 묶음으로.
    func chunked(by belong: (Element, Element) -> Bool) -> [[Element]] {
        reduce(into: []) { groups, item in
            if let last = groups.last?.last, belong(last, item) { groups[groups.count - 1].append(item) } else { groups.append([item]) }
        }
    }
}

extension Route {
    var fare: Fare? { FareTable.shared.fare(for: self) }
}
