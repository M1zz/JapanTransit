import Foundation
import OSLog

// MARK: - Spots (data/spots/{region}.json)
//
// Places travellers know by name — 도쿄 빅사이트, 도톤보리, 후시미이나리 — and the
// stations that get you there. Someone who knows only the place can find the
// station: search "빅사이트" → 国際展示場 (린카이선, 도보 7분) or 東京ビッグサイト.

struct Spot: Codable, Identifiable, Hashable {
    struct Access: Codable, Hashable {
        /// Station name as on the sign, on line `line`.
        let ja: String
        let line: String
        let walkMinutes: Int?
        let exit: String?
        let note: String?
        let noteEn: String?

        /// The note in the app's language.
        var noteText: String? { AppLanguage.isKorean ? note : noteEn }
    }

    /// "tokyo.big-sight" — the region is the part before the dot.
    let id: String
    let ko: String
    let ja: String
    let en: String
    let aliases: [String]?
    let category: String
    let lat: Double
    let lng: Double
    let stations: [Access]
    let tip: String?
    let tipEn: String?
    /// 카드 머리에 까는 사진(에셋 이름). 이름난 곳만 있고, 없으면 아이콘 머리 그대로다.
    /// 사진은 모두 CC0 · 퍼블릭 도메인 — 출처는 docs/engineering/photo-credits.md.
    let photo: String?

    /// Name and tip in the app's language.
    var name: String { AppLanguage.isKorean ? ko : en }
    var tipText: String? { AppLanguage.isKorean ? tip : tipEn }

    /// The category as the reader says it ("신사·절" / "Shrines & Temples").
    var categoryName: String {
        switch category {
        case "쇼핑": String(localized: "쇼핑")
        case "먹거리": String(localized: "먹거리")
        case "신사·절": String(localized: "신사·절")
        case "공원·자연": String(localized: "공원·자연")
        case "전시·공연": String(localized: "전시·공연")
        case "테마파크": String(localized: "테마파크")
        case "전망대": String(localized: "전망대")
        case "박물관·미술관": String(localized: "박물관·미술관")
        case "명소": String(localized: "명소")
        default: category
        }
    }

    var region: String { String(id.prefix { $0 != "." }) }

    /// SF Symbol for the category.
    var symbol: String {
        switch category {
        case "쇼핑": return "bag.fill"
        case "먹거리": return "fork.knife"
        case "신사·절": return "building.columns.fill"
        case "공원·자연": return "leaf.fill"
        case "전시·공연": return "theatermasks.fill"
        case "테마파크": return "sparkles"
        case "전망대": return "binoculars.fill"
        case "박물관·미술관": return "paintpalette.fill"
        default: return "star.fill"
        }
    }
}

extension RailNetwork {
    /// Every bundled spot (lazily loaded once).
    var spots: [Spot] { SpotStore.all }

    /// Spots whose Korean, Japanese, English name or alias matches, prefix first.
    func searchSpots(_ query: String, region: String? = nil) -> [Spot] {
        let q = Self.searchKey(query)
        guard !q.isEmpty else { return [] }
        let pool = region.map { r in spots.filter { $0.region == r } } ?? spots
        var prefix: [Spot] = [], contains: [Spot] = []
        for s in pool {
            let keys = ([s.ko, s.ja, s.en] + (s.aliases ?? [])).map(Self.searchKey)
            if keys.contains(where: { $0.hasPrefix(q) }) { prefix.append(s) }
            else if keys.contains(where: { $0.contains(q) }) { contains.append(s) }
        }
        return prefix + contains
    }

    /// The place a spot's access station belongs to (nil if the data doesn't have it).
    func place(for access: Spot.Access, in spot: Spot) -> Place? {
        line(access.line).flatMap { place($0.placeID(named: access.ja)) } ?? place(ja: access.ja, region: spot.region)
    }
}

// MARK: - Tourist mode

/// 관광 모드: 관광지로 가는 역 옆에 그곳을 심볼과 이름으로 보인다 (설정에서 끈다).
enum TouristMode {
    static let key = "tourist.mode"
}

extension RailNetwork {
    /// 이 역에서 내려 가는 관광지. `data/spots` 에 출처와 함께 적힌 역만 센다.
    func spots(at placeID: String) -> [Spot] { SpotStore.byPlace[placeID] ?? [] }
}

private enum SpotStore {
    /// 역(place id) → 그 역에서 가는 관광지. 걸어서 가까운 곳이 먼저.
    static let byPlace: [String: [Spot]] = {
        let network = RailNetwork.shared
        var walk: [String: [(spot: Spot, minutes: Int)]] = [:]
        for spot in all {
            for access in spot.stations {
                guard let id = network.place(for: access, in: spot)?.id,
                      walk[id]?.contains(where: { $0.spot.id == spot.id }) != true else { continue }
                walk[id, default: []].append((spot, access.walkMinutes ?? .max))
            }
        }
        return walk.mapValues { list in list.sorted { $0.minutes < $1.minutes }.map(\.spot) }
    }()

    static let all: [Spot] = {
        struct File: Decodable { let spots: [Spot] }
        let urls = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "spots") ?? []
        return urls.flatMap { url -> [Spot] in
            do {
                return try JSONDecoder().decode(File.self, from: Data(contentsOf: url)).spots
            } catch {
                Log.data.error("Sights \(url.lastPathComponent, privacy: .public) could not be read: \(error, privacy: .public)")
                return []
            }
        }
    }()
}
