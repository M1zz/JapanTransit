import Foundation
import OSLog

// MARK: - Fares (data/fares.json)
//
// 요금은 어림하지 않는다. 회사가 공표한 거리별 요금표와 요금 계산용 킬로로 셈하고,
// 표가 없는 회사가 끼거나 규칙이 갈리는 길이면 nil: 틀린 금액보다 없는 편이 낫다.
// 표는 scripts/make_fares.py 가 만들고 도에이 공개 요금과 전수 대조한다.

/// 어른 한 사람의 편도 요금(엔).
struct Fare: Hashable {
    let ic: Int
    let ticket: Int

    static func + (a: Fare, b: Fare) -> Fare { Fare(ic: a.ic + b.ic, ticket: a.ticket + b.ticket) }
    func discounted(by yen: Int) -> Fare { Fare(ic: ic - yen, ticket: ticket - yen) }
}

final class FareTable {
    static let shared = FareTable()

    private struct File: Decodable {
        struct Discount: Decodable { let operators: [String]; let yen: Int }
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

    private init(bundle: Bundle = .main) {
        do {
            guard let url = bundle.url(forResource: "fares", withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
            let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
            companies = Dictionary(file.networks.map { ($0.operator, Company($0)) }, uniquingKeysWith: { a, _ in a })
            discount = file.transferDiscount
        } catch {
            Log.data.error("fares.json could not be read: \(error, privacy: .public)")
            companies = [:]
            discount = nil
        }
    }

    private static func key(_ ja: String) -> String { ja.replacingOccurrences(of: "ヶ", with: "ケ") }

    /// 이 길의 요금. 표가 없는 회사가 끼면 nil.
    func fare(for route: Route) -> Fare? {
        guard let first = route.segments.first, let last = route.segments.last else { return nil }
        // 이어진 구간을 회사별로 묶는다
        var rides: [(company: String, from: String, to: String)] = []
        for s in route.segments {
            if rides.last?.company == s.line.operator {
                rides[rides.count - 1].to = Self.key(s.alighting.ja)
            } else {
                rides.append((s.line.operator, Self.key(s.boarding.ja), Self.key(s.alighting.ja)))
            }
        }
        let (start, end) = (Self.key(first.boarding.ja), Self.key(last.alighting.ja))
        guard let origin = companies[rides[0].company]?.fares(from: start) else { return nil }

        let total: Fare?
        switch rides.count {
        case 1:
            total = origin[end]
        case 2:
            total = connecting(origin, rides[0].company, to: end, rides[1].company)
        default:
            // 두 회사를 두 번 넘게 오가면 할인 규칙이 갈린다
            total = nil
        }
        guard let total else { return nil }
        // 개찰구를 나갔다 갈아탈 때, 거기까지의 요금이 전체보다 비싸면 비싼 쪽을 낸다. 돌아가는 길이라 금액을 말하지 않는다.
        for s in route.segments.dropLast() where s.line.operator == rides[0].company {
            if let part = origin[Self.key(s.alighting.ja)], part.ic > total.ic { return nil }
        }
        return total
    }

    /// 메트로 ↔ 도에이: 어디서 갈아타든 가장 싼 연락역으로 셈하고 70엔을 뺀다.
    private func connecting(_ origin: [String: Fare], _ a: String, to end: String, _ b: String) -> Fare? {
        guard let discount, discount.operators.contains(a), discount.operators.contains(b),
              let rest = companies[b]?.fares(from: end) else { return nil }
        let network = RailNetwork.shared
        return origin.flatMap { station, fare in
            network.transferNames(at: RailNetwork.key(station, region: Region.tokyo.id))
                .compactMap { id in rest[String(id.drop { $0 != "/" }.dropFirst())].map { fare + $0 } }
        }
        .min { $0.ic < $1.ic }?
        .discounted(by: discount.yen)
    }
}

extension Route {
    var fare: Fare? { FareTable.shared.fare(for: self) }
}
