import Foundation

/// 아이폰과 워치가 함께 쓰는 '지금 타고 있는 열차' 한 장.
///
/// 아이폰은 탈 때, 역이 바로잡힐 때, 내릴 때 이 한 장을 보낸다.
/// 역마다 닿는 시각(`arrivals`)이 들어 있어서, 아이폰이 주머니에서 잠들어도
/// 워치가 혼자 남은 역을 세고 내리기 한 역 전에 손목을 울린다.
struct RideSnapshot: Codable, Equatable {
    /// 이번 열차 한 번의 이름. 같은 열차에서 두 번 울리지 않게 쓴다.
    var id: String
    var line: String            // "긴자선"
    var lineColorHex: String    // "#F39700"
    /// 탄 역 → 내릴 역, 한국어 읽기
    var stations: [String]
    /// 같은 역의 일본어 이름 (역 안내판과 맞춰 보게)
    var stationsJa: [String]
    /// 역마다 열차가 닿는 시각 (아이폰이 마지막으로 바로잡은 대로)
    var arrivals: [Date]
    /// 내릴 역에서 갈아타는가 (아니면 목적지)
    var transfers: Bool

    var lastIndex: Int { max(stations.count - 1, 0) }
    var alightStation: String { stations.last ?? "" }
    var alightStationJa: String { stationsJa.last ?? "" }

    /// 그 시각에 열차가 닿아 있는 역
    func index(at date: Date) -> Int {
        min(arrivals.lastIndex { $0 <= date } ?? 0, lastIndex)
    }

    func stopsLeft(at date: Date) -> Int { lastIndex - index(at: date) }

    func nextStation(at date: Date) -> String? {
        let i = index(at: date) + 1
        return i <= lastIndex ? stations[i] : nil
    }

    /// 한 역 남는 순간: 손목을 울릴 때
    var alertDate: Date? { arrivals.count >= 2 ? arrivals[arrivals.count - 2] : nil }

    /// 내릴 역에 닿고 한참 지나면 끝난 장으로 본다 (아이폰이 '내림'을 못 보낸 채 멀어진 경우)
    var expiresAt: Date { (arrivals.last ?? .distantPast).addingTimeInterval(15 * 60) }
}

enum RideLink {
    /// 아이폰 → 워치: 지금 열차 (JSON). 내리면 빈 Data.
    static let snapshotKey = "ride"

    static func encode(_ ride: RideSnapshot?) -> Data {
        guard let ride else { return Data() }
        return (try? JSONEncoder().encode(ride)) ?? Data()
    }

    static func decode(_ data: Data?) -> RideSnapshot? {
        guard let data, !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(RideSnapshot.self, from: data)
    }
}
