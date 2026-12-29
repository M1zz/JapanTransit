import Foundation
import OSLog
import SwiftUI

// MARK: - Line data (data/lines/*.json)
//
// One JSON file per line, collected from Japanese/Korean Wikipedia with the
// sources listed in each file. The app bundles the folder as-is ("lines/").
// Stations are identified across lines by region + Japanese name (what's on the
// sign): 新宿 on Marunouchi, Shinjuku and Oedo lines is one place to transfer at,
// while 本町 in Osaka never joins a station of the same name in another city.

struct RailStation: Codable, Hashable {
    let code: String
    let ja: String
    /// Sub-name on the sign: 押上〈スカイツリー前〉 → "スカイツリー前".
    let jaSub: String?
    let kana: String
    let ko: String
    let en: String
    let lat: Double
    let lng: Double
    /// The city this station is in, when the line runs on into another city
    /// (京阪本線: 淀屋橋 is Osaka, 祇園四条 is Kyoto). Nil: the line's region.
    var region: String? = nil
    /// Set when another company's station nearby has the same name but is a
    /// different station (阪急 嵐山 and 嵐電 嵐山 are 650 m apart): the name the
    /// app files this one under ("阪急嵐山"). `ja` stays what the sign says.
    var place: PlaceName? = nil

    struct PlaceName: Codable, Hashable {
        let ja: String
        let ko: String
        let en: String
    }

    /// The name in the app's language: 신주쿠 / Shinjuku.
    var name: String { AppLanguage.isKorean ? ko : en }
}

struct RailService: Codable, Hashable {
    let id: String
    let signWords: [String]
    let nameKo: String
    let nameEn: String?
    let stops: [String]
    let note: String?
    /// Reserved-seat trains (TH ライナー, ロマンスカー): a regular ticket isn't enough.
    let paid: Bool?
    /// Stops this type passes on Saturdays, Sundays and holidays (中央線快速: 高円寺 …).
    let holidaySkips: [String]?

    var isPaid: Bool { paid ?? false }

    /// The train type in the app's language: 급행 / Express.
    var name: String { AppLanguage.isKorean ? nameKo : nameEn ?? nameKo }

    /// Where it stops on `date` (Japan time). National holidays aren't known to
    /// the app, so they count as weekdays — the advice text says so.
    func stops(on date: Date = .now) -> [String] {
        guard let skips = holidaySkips, !skips.isEmpty, Self.isWeekendInJapan(date) else { return stops }
        return stops.filter { !skips.contains($0) }
    }

    static func isWeekendInJapan(_ date: Date) -> Bool {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        return c.isDateInWeekend(date)
    }
}

struct RailLine: Codable, Identifiable, Hashable {
    struct Termini: Codable, Hashable {
        let start: [String]
        let end: [String]
    }

    /// A junction where some trains leave this line (泉岳寺 → Keikyu, 京急蒲田 → airport).
    struct Junction: Codable, Hashable {
        let atStation: String
        let towardStart: [String]?
        let towardEnd: [String]?
    }

    let id: String
    /// City network (tokyo, osaka …). Routes never cross regions. Old Tokyo files omit it.
    let region: String?
    let `operator`: String
    let operatorKo: String
    let operatorEn: String?
    let nameJa: String
    let nameKo: String
    let nameEn: String
    let color: String
    let circular: Bool
    let stations: [RailStation]
    let throughTermini: Termini?
    let services: [RailService]?
    let junctionTermini: Junction?
    /// Circular lines: sign words for the two loop directions (外回り / 内回り).
    let circularForwardSign: String?
    let circularBackwardSign: String?
    /// Circular lines: the major stations platform signs name ("上野・池袋方面").
    let directionLandmarks: Landmarks?
    /// A loop station trains don't run through (大江戸線 都庁前): riding past it
    /// means changing trains there.
    let loopBreak: String?
    /// Where a train on this line runs on into another line without a change
    /// (大江戸線 新宿 → 都庁前 → 光が丘).
    let continuations: [Continuation]?
    /// Trains that split partway: only some cars go on along this line
    /// (関空快速 · 紀州路快速 part at 日根野).
    let splits: [Split]?

    struct Split: Codable, Hashable {
        /// Where the train splits, and the travel direction it splits in.
        let atStation: String
        let step: Int
        /// The cars that carry on along this line, and those that leave it.
        let stayOn: Cars
        let leave: Cars

        struct Cars: Codable, Hashable {
            /// As platform signs put it: "1〜4号車".
            let cars: String
            /// The train's name on the board: "関空快速".
            let name: String
            /// Where the leaving part goes ("和歌山").
            let toward: String?
        }
    }

    struct Continuation: Codable, Hashable {
        let step: Int
        let atStation: String
        let intoLine: String
        let intoStep: Int
    }

    struct Landmarks: Codable, Hashable {
        let majorStations: [String]?
    }

    /// Train types that skip stations — the ones a rider has to look out for.
    var skippingServices: [RailService] {
        (services ?? []).filter {
            !$0.signWords.isEmpty && (Set($0.stops(on: .now)).count < stations.count || !($0.holidaySkips ?? []).isEmpty)
        }
    }

    var swiftColor: Color { Color(hex: color) }
    /// 노선 색 위에 쓰는 글자 색: 흰 글자가 4.5:1 에 못 미치는 밝은 노선색(긴자 주황 · 히비야 은색)에는 검은 글자.
    var onColor: Color { Color.whiteContrast(hex: color) >= 4.5 ? .white : .black }

    /// Line and operator in the app's language: 긴자선 / Ginza Line.
    var name: String { AppLanguage.isKorean ? nameKo : nameEn }
    var operatorName: String { AppLanguage.isKorean ? operatorKo : operatorEn ?? `operator` }

    var regionID: String { region ?? Region.tokyo.id }

    /// The place a station of this line belongs to.
    func placeID(_ station: RailStation) -> String { RailNetwork.key(station.place?.ja ?? station.ja, region: station.region ?? regionID) }

    /// The place of a station name seen on this line — a stop of the line, or
    /// a destination beyond it (looked up in the line's own city).
    func placeID(named ja: String) -> String {
        stations.first { $0.ja == ja }.map(placeID) ?? RailNetwork.key(ja, region: regionID)
    }

    /// Every city the line has a station in.
    var regionIDs: Set<String> { Set(stations.map { $0.region ?? regionID }) }

    /// Badge letter(s) — the station-code prefix (G, M, JY…).
    var badge: String {
        // "JR-O01" → O: JR 서일본은 노선 글자 하나로 부른다
        let code = stations.first?.code ?? id
        var letters = String(code.dropLast(code.reversed().prefix { $0.isNumber }.count)).trimmingCharacters(in: ["-"])
        if letters.hasPrefix("JR-") { letters.removeFirst(3) }
        return letters
    }
}

// MARK: - Places (a station name across lines)

/// One station name as the rider thinks of it — "신주쿠" — with every line
/// that stops there.
struct Place: Identifiable, Hashable {
    struct Stop: Hashable {
        let lineID: String
        let index: Int
        let code: String
    }

    var id: String { RailNetwork.key(ja, region: region) }
    let region: String
    let ja: String
    let ko: String
    let en: String
    let kana: String
    let stops: [Stop]
    let lat: Double
    let lng: Double

    var codes: [String] { stops.map(\.code) }

    /// The name in the app's language: 신주쿠 / Shinjuku.
    var name: String { AppLanguage.isKorean ? ko : en }
}

// MARK: - Network

final class RailNetwork {
    static let shared = RailNetwork()

    let lines: [RailLine]
    let linesByID: [String: RailLine]
    let places: [Place]
    let placesByJa: [String: Place]
    /// Stations with different names you can walk between inside the station
    /// (浜松町 ↔ 大門, 原宿 ↔ 明治神宮前). From data/transfers.json.
    let walkLinks: [String: [String]]
    /// Transfers that leave the ticket gates and use the street ("a|b", sorted),
    /// and same-name stations that are really two separate stations (蔵前).
    private let outsidePairs: Set<String>
    private let separateSameName: Set<String>

    struct WalkGroup {
        let region: String
        let stations: [String]
        let outside: Bool
    }

    init(lines: [RailLine], walkGroups: [WalkGroup] = [], separateSameName: [String] = []) {
        self.lines = lines
        var links: [String: [String]] = [:]
        var outside = Set<String>()
        for group in walkGroups {
            let names = group.stations.map { Self.key($0, region: group.region) }
            for name in names {
                links[name, default: []].append(contentsOf: names.filter { $0 != name })
                if group.outside {
                    for other in names where other != name { outside.insert(Self.pair(name, other)) }
                }
            }
        }
        walkLinks = links
        outsidePairs = outside
        self.separateSameName = Set(separateSameName)
        linesByID = Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        var stops: [String: [Place.Stop]] = [:]
        var first: [String: (RailStation, String)] = [:]
        var coords: [String: [(Double, Double)]] = [:]
        for line in lines {
            for (i, s) in line.stations.enumerated() {
                let k = line.placeID(s)
                stops[k, default: []].append(.init(lineID: line.id, index: i, code: s.code))
                if first[k] == nil { first[k] = (s, s.region ?? line.regionID) }
                coords[k, default: []].append((s.lat, s.lng))
            }
        }
        places = first.map { k, entry in
            let (s, region) = entry
            let c = coords[k] ?? [(s.lat, s.lng)]
            return Place(region: region, ja: s.place?.ja ?? s.ja, ko: s.place?.ko ?? s.ko, en: s.place?.en ?? s.en, kana: s.kana, stops: stops[k] ?? [],
                         lat: c.map(\.0).reduce(0, +) / Double(c.count),
                         lng: c.map(\.1).reduce(0, +) / Double(c.count))
        }
        .sorted { $0.ko < $1.ko }
        placesByJa = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// A place id: region + one spelling per name ("tokyo/市ケ谷" for 市ヶ谷 and 市ケ谷).
    static func key(_ ja: String, region: String) -> String {
        region + "/" + ja.replacingOccurrences(of: "ヶ", with: "ケ").replacingOccurrences(of: "ヵ", with: "カ")
    }

    private convenience init() {
        // 앱을 열고 처음 길을 찾을 때 한 번: 노선 59개와 환승 정보를 읽어 망을 짓는다
        let state = Log.signposter.beginInterval("Load network")
        let transfers = Self.loadBundledTransfers()
        self.init(lines: Self.loadBundledLines(), walkGroups: transfers.groups,
                  separateSameName: transfers.separateSameName)
        Log.signposter.endInterval("Load network", state)
    }

    /// data/transfers.json: {"groups": [{"region": "tokyo", "stations": [...], "outside": bool, "source": "..."}],
    ///                       "separateSameName": [{"region": "tokyo", "station": "蔵前"}]}
    /// `region` defaults to tokyo. Returns separate-same-name stations as place ids.
    static func loadBundledTransfers(bundle: Bundle = .main) -> (groups: [WalkGroup], separateSameName: [String]) {
        struct File: Decodable {
            struct Group: Decodable { let region: String?; let stations: [String]; let outside: Bool? }
            struct Separate: Decodable { let region: String?; let station: String }
            let groups: [Group]
            let separateSameName: [Separate]?
        }
        let file: File
        do {
            guard let url = bundle.url(forResource: "transfers", withExtension: "json") else {
                Log.data.error("transfers.json is missing from the bundle")
                return ([], [])
            }
            file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        } catch {
            Log.data.error("transfers.json could not be read: \(error, privacy: .public)")
            return ([], [])
        }
        return (file.groups.map { WalkGroup(region: $0.region ?? Region.tokyo.id, stations: $0.stations, outside: $0.outside ?? false) },
                (file.separateSameName ?? []).map { key($0.station, region: $0.region ?? Region.tokyo.id) })
    }

    private static func pair(_ a: String, _ b: String) -> String {
        a < b ? "\(a)|\(b)" : "\(b)|\(a)"
    }

    /// Changing from place `a` to place `b` means leaving the gates and walking on the street.
    func isOutsideTransfer(from a: String, to b: String) -> Bool {
        a == b ? separateSameName.contains(a) : outsidePairs.contains(Self.pair(a, b))
    }

    /// Lines in the order riders expect: Tokyo Metro, Toei, JR, others.
    static func loadBundledLines(bundle: Bundle = .main) -> [RailLine] {
        let urls = bundle.urls(forResourcesWithExtension: "json", subdirectory: "lines") ?? []
        let decoder = JSONDecoder()
        let lines = urls.compactMap { url -> RailLine? in
            do {
                return try decoder.decode(RailLine.self, from: Data(contentsOf: url))
            } catch {
                // 노선 하나가 길찾기에서 조용히 사라지는 일: 어느 파일인지 남긴다
                Log.data.error("Line \(url.lastPathComponent, privacy: .public) could not be read: \(error, privacy: .public)")
                return nil
            }
        }
        let operatorOrder = ["東京メトロ", "都営地下鉄", "JR東日本", "Osaka Metro", "JR西日本"]
        return lines.sorted { a, b in
            let oa = operatorOrder.firstIndex(of: a.operator) ?? operatorOrder.count
            let ob = operatorOrder.firstIndex(of: b.operator) ?? operatorOrder.count
            return oa != ob ? oa < ob : a.id < b.id
        }
    }

    func line(_ id: String) -> RailLine? { linesByID[id] }

    /// A place by id ("tokyo/新宿"). A bare name is read as Tokyo — what earlier
    /// versions saved before there were other cities.
    func place(_ id: String) -> Place? {
        if let p = placesByJa[id] { return p }
        return id.contains("/") ? nil : placesByJa[Self.key(id, region: Region.tokyo.id)]
    }

    func place(ja: String, region: String) -> Place? { placesByJa[Self.key(ja, region: region)] }

    /// Places you can transfer to from `id` without leaving: itself plus walk links.
    func transferNames(at id: String) -> [String] {
        [id] + (walkLinks[id] ?? [])
    }

    /// Every line you can change to at place `id`, walk links included.
    func transferLines(at id: String) -> [RailLine] {
        transferNames(at: id)
            .flatMap { place($0)?.stops ?? [] }
            .compactMap { line($0.lineID) }
            .uniqued()
    }

    /// Regions that have lines, in display order.
    var regions: [Region] {
        let present = Set(places.map(\.region))
        return Region.all.filter { present.contains($0.id) }
    }

    /// 지방별로 묶은 도시, 북에서 남으로: 홋카이도(삿포로 · 하코다테) → … → 규슈 · 오키나와.
    var regionsByArea: [(area: Region.Area, regions: [Region])] {
        let all = regions
        return Region.Area.allCases.compactMap { area in
            let inArea = all.filter { $0.area == area }
            return inArea.isEmpty ? nil : (area, inArea)
        }
    }
}

// MARK: - Regions

/// A city. Station names are unique within one; a few lines run from one city
/// into the next (Osaka ↔ Kyoto ↔ Nara).
struct Region: Identifiable, Hashable {
    /// 도시보다 큰 묶음(지방): 삿포로 · 하코다테는 홋카이도. 북에서 남으로.
    enum Area: Int, CaseIterable, Identifiable {
        case hokkaido, tohoku, kanto, chubu, kansai, chugoku, shikoku, kyushu

        var id: Int { rawValue }
        var name: String {
            let korean = AppLanguage.isKorean
            switch self {
            case .hokkaido: return korean ? "홋카이도" : "Hokkaido"
            case .tohoku: return korean ? "도호쿠" : "Tohoku"
            case .kanto: return korean ? "간토" : "Kanto"
            case .chubu: return korean ? "주부" : "Chubu"
            case .kansai: return korean ? "간사이" : "Kansai"
            case .chugoku: return korean ? "주고쿠" : "Chugoku"
            case .shikoku: return korean ? "시코쿠" : "Shikoku"
            case .kyushu: return korean ? "규슈 · 오키나와" : "Kyushu & Okinawa"
            }
        }
    }

    let id: String
    let area: Area
    let ko: String
    let en: String
    let ja: String
    /// 노선 탭 머리에 까는 도시 사진(에셋 이름). 없으면 머리 없이 목록만.
    var photo: String? = nil

    /// The city in the app's language: 도쿄 / Tokyo.
    var name: String { AppLanguage.isKorean ? ko : en }

    static let tokyo = Region(id: "tokyo", area: .kanto, ko: "도쿄", en: "Tokyo", ja: "東京", photo: "RegionTokyo")
    /// 지금 있는 도시. 한 번 고르면 노선 목록 · 역 고르기가 함께 따른다 (도쿄에 있다가 오사카로 넘어갈 일은 드물다).
    static let homeKey = "home.region"
    static let all: [Region] = [
        tokyo,
        Region(id: "yokohama", area: .kanto, ko: "요코하마", en: "Yokohama", ja: "横浜", photo: "RegionYokohama"),
        Region(id: "kamakura", area: .kanto, ko: "가마쿠라 · 에노시마", en: "Kamakura & Enoshima", ja: "鎌倉・江ノ島", photo: "SpotKamakuraDaibutsu"),
        Region(id: "hakone", area: .kanto, ko: "하코네", en: "Hakone", ja: "箱根", photo: "RegionHakone"),
        Region(id: "osaka", area: .kansai, ko: "오사카", en: "Osaka", ja: "大阪", photo: "SpotOsakaCastle"),
        Region(id: "kyoto", area: .kansai, ko: "교토", en: "Kyoto", ja: "京都", photo: "SpotKiyomizudera"),
        Region(id: "kobe", area: .kansai, ko: "고베", en: "Kobe", ja: "神戸", photo: "RegionKobe"),
        Region(id: "nara", area: .kansai, ko: "나라", en: "Nara", ja: "奈良", photo: "RegionNara"),
        Region(id: "nagoya", area: .chubu, ko: "나고야", en: "Nagoya", ja: "名古屋", photo: "SpotNagoyaCastle"),
        Region(id: "okayama", area: .chugoku, ko: "오카야마", en: "Okayama", ja: "岡山", photo: "SpotKorakuen"),
        Region(id: "hiroshima", area: .chugoku, ko: "히로시마", en: "Hiroshima", ja: "広島", photo: "SpotMiyajima"),
        Region(id: "matsuyama", area: .shikoku, ko: "마쓰야마", en: "Matsuyama", ja: "松山", photo: "SpotDogoOnsen"),
        Region(id: "fukuoka", area: .kyushu, ko: "후쿠오카", en: "Fukuoka", ja: "福岡"),
        Region(id: "nagasaki", area: .kyushu, ko: "나가사키", en: "Nagasaki", ja: "長崎", photo: "RegionNagasaki"),
        Region(id: "kumamoto", area: .kyushu, ko: "구마모토", en: "Kumamoto", ja: "熊本", photo: "SpotKumamotoCastle"),
        Region(id: "kagoshima", area: .kyushu, ko: "가고시마", en: "Kagoshima", ja: "鹿児島", photo: "RegionKagoshima"),
        Region(id: "okinawa", area: .kyushu, ko: "오키나와", en: "Okinawa", ja: "沖縄", photo: "RegionOkinawa"),
        Region(id: "sapporo", area: .hokkaido, ko: "삿포로", en: "Sapporo", ja: "札幌", photo: "SpotOdoriPark"),
        Region(id: "hakodate", area: .hokkaido, ko: "하코다테", en: "Hakodate", ja: "函館"),
        Region(id: "sendai", area: .tohoku, ko: "센다이", en: "Sendai", ja: "仙台"),
    ]

    static func named(_ id: String) -> Region? { all.first { $0.id == id } }
}

extension Region {
    /// 지금 있는 도시를 바꾼다. 찾아 둔 길이 그 도시와 상관없으면 비워, 옮긴 도시에서 새로 시작하게 한다.
    static func move(to id: String, defaults: UserDefaults = .standard) {
        defaults.set(id, forKey: homeKey)
        let ends = ["planner.from", "planner.to"]
        let touches = ends.compactMap { defaults.string(forKey: $0) }
            .compactMap { RailNetwork.shared.place($0) }
            .contains { $0.region == id }
        if !touches { ends.forEach { defaults.removeObject(forKey: $0) } }
    }
}

// MARK: - Search

extension RailNetwork {
    /// 역 고르기의 검색: 고른 도시에서만 찾고, 역도 관광지도 하나도 없을 때만 다른 도시까지 넓힌다.
    func find(_ query: String, in region: String) -> (spots: [Spot], places: [Place]) {
        guard !query.isEmpty else { return ([], []) }
        let here = (spots: searchSpots(query, region: region), places: search(query, region: region))
        return here.spots.isEmpty && here.places.isEmpty ? (searchSpots(query), search(query)) : here
    }

    /// Matches Korean (신주쿠), Japanese (新宿, しんじゅく, シンジュク), English
    /// (Shinjuku) and station codes (M08, m8). Prefix matches first.
    /// `region` limits the search to one city; `preferring` keeps every city but
    /// lists that one first (M08 is 新宿 in Tokyo and 名城公園 in Nagoya).
    func search(_ query: String, region: String? = nil, preferring: String? = nil) -> [Place] {
        let pool = region.map { r in places.filter { $0.region == r } } ?? places
        let q = Self.searchKey(query)
        guard !q.isEmpty else { return pool }
        let codeQuery = Self.codeKey(query)
        var prefix: [Place] = []
        var contains: [Place] = []
        for p in pool {
            let keys = [Self.searchKey(p.ko), Self.searchKey(p.ja), Self.searchKey(p.kana), Self.searchKey(p.en)]
            if keys.contains(where: { $0.hasPrefix(q) }) || p.codes.contains(where: { Self.codeKey($0) == codeQuery }) {
                prefix.append(p)
            } else if keys.contains(where: { $0.contains(q) }) {
                contains.append(p)
            }
        }
        guard let preferring else { return prefix + contains }
        func ordered(_ list: [Place]) -> [Place] {
            list.filter { $0.region == preferring } + list.filter { $0.region != preferring }
        }
        return ordered(prefix) + ordered(contains)
    }

    /// Lowercased, no spaces/hyphens/dots, katakana folded to hiragana.
    static func searchKey(_ s: String) -> String {
        let folded = s.applyingTransform(.hiraganaToKatakana, reverse: true) ?? s
        return folded.lowercased().filter { !" -・.·'’".contains($0) }
    }

    /// "M08", "m8", "M-8" → "m8".
    static func codeKey(_ s: String) -> String {
        let t = s.lowercased().filter { $0.isLetter || $0.isNumber }
        let letters = t.prefix { $0.isLetter }
        let digits = t.dropFirst(letters.count)
        guard !letters.isEmpty, !digits.isEmpty, digits.allSatisfy(\.isNumber),
              let n = Int(digits) else { return t }
        return "\(letters)\(n)"
    }
}

// MARK: - Dictionary order

extension Array where Element == Place {
    /// 사전에서 찾듯 이름순으로, 첫 글자마다 묶는다: 한국어 화면은 ㄱ–ㅎ, 그 밖은 A–Z.
    /// 노선 순서를 모르는 사람도 아는 이름의 첫 글자로 역을 찾는다.
    func dictionarySections(korean: Bool = AppLanguage.isKorean) -> [(initial: String, places: [Place])] {
        let locale = Locale(identifier: korean ? "ko" : "en")
        let name = { (p: Place) in korean ? p.ko : p.en }
        let sorted = sorted { name($0).compare(name($1), options: [.caseInsensitive, .diacriticInsensitive], locale: locale) == .orderedAscending }
        var sections: [(initial: String, places: [Place])] = []
        for place in sorted {
            let initial = Self.initial(of: name(place), korean: korean)
            if sections.last?.initial == initial {
                sections[sections.count - 1].places.append(place)
            } else {
                sections.append((initial, [place]))
            }
        }
        return sections
    }

    /// "신주쿠" → ㅅ, "Shinjuku" → S. 된소리는 예사소리 칸에 넣는다(ㄲ → ㄱ): 사전 차례와 같다.
    private static func initial(of name: String, korean: Bool) -> String {
        guard let first = name.unicodeScalars.first else { return "#" }
        if korean, (0xAC00...0xD7A3).contains(first.value) {
            let leads = [Character]("ㄱㄱㄴㄷㄷㄹㅁㅂㅂㅅㅅㅇㅈㅈㅊㅋㅌㅍㅎ")
            return String(leads[Int(first.value - 0xAC00) / 588])
        }
        let letter = String(name.prefix(1)).folding(options: .diacriticInsensitive, locale: nil).uppercased()
        return letter.first?.isLetter == true ? letter : "#"
    }
}

// MARK: - Lookalike stations

extension RailNetwork {
    /// A bigger station whose name is inside this one's and that lies nearby:
    /// 新宿三丁目 → 新宿 (350 m). Riders pick one for the other.
    struct Lookalike: Hashable {
        let place: Place
        let meters: Int
        /// Joined by a passage inside the gates (新宿西口 ↔ 新宿).
        let linked: Bool
    }

    /// The lookalike of `place`, if any: same city, its name contained in this
    /// one's, within 1.5 km. The one with the most lines wins — the station
    /// people mean when they say the short name.
    func lookalike(of place: Place) -> Lookalike? {
        // A place id is "region/name" with one spelling of ヶ: compare the name part.
        func name(_ p: Place) -> Substring { p.id.drop { $0 != "/" }.dropFirst() }
        let near = places.compactMap { other -> Lookalike? in
            guard other.region == place.region, other.id != place.id, name(other).count >= 2,
                  name(place).contains(name(other)) else { return nil }
            let m = Self.haversine(place.lat, place.lng, other.lat, other.lng)
            guard m <= 1500 else { return nil }
            let linked = transferNames(at: place.id).contains(other.id) && !isOutsideTransfer(from: place.id, to: other.id)
            return Lookalike(place: other, meters: Int((m / 10).rounded()) * 10, linked: linked)
        }
        return near.max { a, b in
            (Set(a.place.stops.map(\.lineID)).count, -a.meters) < (Set(b.place.stops.map(\.lineID)).count, -b.meters)
        }
    }
}

// MARK: - Nearest station

extension RailNetwork {
    func nearest(latitude: Double, longitude: Double, maxMeters: Double = 1500) -> [(place: Place, meters: Double)] {
        places
            .map { ($0, Self.haversine(latitude, longitude, $0.lat, $0.lng)) }
            .filter { $0.1 <= maxMeters }
            .sorted { $0.1 < $1.1 }
    }

    static func haversine(_ lat1: Double, _ lng1: Double, _ lat2: Double, _ lng2: Double) -> Double {
        let r = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180
        let dLng = (lng2 - lng1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLng / 2) * sin(dLng / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }
}

// MARK: - Color

extension Color {
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }

    /// 흰 글자와 이 색 바탕의 대비 (WCAG 상대 휘도).
    static func whiteContrast(hex: String) -> Double {
        let h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        let lin = [v >> 16, v >> 8, v].map { c -> Double in
            let x = Double(c & 0xFF) / 255
            return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 1.05 / (0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2] + 0.05)
    }
}
