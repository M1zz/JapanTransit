//
//  JapanTransitTests.swift
//  핵심 로직 시험: 노선 데이터가 온전한지, 길을 제대로 찾는지, 카메라 판정이 맞는지.
//

import SwiftUI
import XCTest
import TrainBoardKit
@testable import JapanTransit

final class RailDataTests: XCTestCase {
    private let network = RailNetwork.shared

    func testEveryBundledLineDecodes() {
        let files = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "lines") ?? []
        XCTAssertFalse(files.isEmpty)
        XCTAssertEqual(network.lines.count, files.count, "디코딩에 실패한 노선 파일이 있다")
    }

    /// 노선 마크의 글자는 어느 노선색 위에서도 4.5:1 이상이다.
    func testLineBadgeTextIsReadableOnEveryLineColor() {
        for line in network.lines {
            let white = Color.whiteContrast(hex: line.color)
            let contrast = line.onColor == .white ? white : 21 / white
            XCTAssertGreaterThanOrEqual(contrast, 4.5, "\(line.id) \(line.color)")
        }
    }

    func testStationsAreSaneOnEveryLine() {
        for line in network.lines {
            XCTAssertGreaterThanOrEqual(line.stations.count, 2, line.id)
            XCTAssertEqual(Set(line.stations.map(\.code)).count, line.stations.count, "\(line.id) 역 번호 중복")
            XCTAssertEqual(Set(line.stations.map(\.ja)).count, line.stations.count, "\(line.id) 역 이름 중복")
            for s in line.stations {
                XCTAssertFalse(s.ko.isEmpty, "\(line.id) \(s.ja) 한국어 이름 없음")
                // 일본 안
                XCTAssertTrue((24.0...46.0).contains(s.lat) && (122.0...146.0).contains(s.lng),
                              "\(line.id) \(s.ja) 좌표 이상: \(s.lat), \(s.lng)")
            }
            for service in line.services ?? [] {
                let names = Set(line.stations.map(\.ja))
                for stop in service.stops {
                    XCTAssertTrue(names.contains(stop), "\(line.id) \(service.id) 정차역 \(stop) 이 노선에 없음")
                }
            }
        }
    }

    func testOutsideTransfers() {
        let n = network
        let t = { (ja: String) in RailNetwork.key(ja, region: "tokyo") }
        XCTAssertTrue(n.isOutsideTransfer(from: t("蔵前"), to: t("蔵前")), "蔵前 는 두 역이 떨어져 있다")
        XCTAssertFalse(n.isOutsideTransfer(from: t("新宿"), to: t("新宿")))
        XCTAssertEqual(t("市ヶ谷"), t("市ケ谷"))
    }

    func testCitiesDoNotMerge() {
        // 다른 도시의 같은 이름 역은 다른 장소다.
        for p in network.places {
            // 도시를 넘는 노선(게이한 본선)은 역마다 도시가 다르다.
            let regions = Set(p.stops.compactMap { s in network.line(s.lineID).map { $0.stations[s.index].region ?? $0.regionID } })
            XCTAssertEqual(regions.count, 1, "\(p.ja) 가 여러 도시에 걸쳐 있다")
        }
    }

    func testWalkLinksNameRealStations() {
        for (name, others) in network.walkLinks {
            XCTAssertNotNil(network.place(name), "transfers.json: \(name) 없는 역")
            for o in others { XCTAssertNotNil(network.place(o), "transfers.json: \(o) 없는 역") }
        }
    }
}

final class HolidaySkipTests: XCTestCase {
    func testChuoRapidSkipsOnWeekends() throws {
        let line = try XCTUnwrap(RailNetwork.shared.line("JC"))
        let rapid = try XCTUnwrap(line.services?.first { $0.id == "rapid" })
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let saturday = c.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 12))!
        let monday = c.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: 12))!
        XCTAssertFalse(rapid.stops(on: saturday).contains("高円寺"))
        XCTAssertTrue(rapid.stops(on: monday).contains("高円寺"))
    }
}

final class SpotTests: XCTestCase {
    private let network = RailNetwork.shared

    func testEverySpotStationExists() {
        XCTAssertFalse(network.spots.isEmpty)
        for spot in network.spots {
            XCTAssertNotNil(Region.named(spot.region), "\(spot.id) 도시 이름")
            XCTAssertFalse(spot.stations.isEmpty, "\(spot.id) 역 없음")
            for a in spot.stations {
                let line = network.line(a.line)
                XCTAssertNotNil(line, "\(spot.id): 노선 \(a.line) 없음")
                XCTAssertNotNil(network.place(for: a, in: spot), "\(spot.id): \(a.ja) 가 \(a.line) 에 없음")
                // 도시를 넘는 노선(JR 고베선 · 요코스카선)도 있으니 노선이 아니라 그 역의 도시를 본다
                XCTAssertEqual(network.place(for: a, in: spot)?.region, spot.region, "\(spot.id): 다른 도시 역")
            }
        }
    }

    func testFindAStationFromAPlace() {
        // 빅사이트를 찾으면 국제전시장(린카이선)으로 간다.
        let spot = network.searchSpots("빅사이트").first
        XCTAssertEqual(spot?.id.hasPrefix("tokyo."), true)
        XCTAssertTrue(spot?.stations.contains { $0.ja == "国際展示場" } ?? false)
    }

    /// 관광지 · 도시에 적은 사진 이름은 모두 에셋에 있다 — 틀리면 카드 머리가 빈칸이 된다.
    func testEveryPhotoExists() {
        let spotPhotos = network.spots.compactMap(\.photo)
        XCTAssertGreaterThanOrEqual(spotPhotos.count, 15)
        for name in spotPhotos + Region.all.compactMap(\.photo) {
            XCTAssertNotNil(UIImage(named: name), name)
        }
    }
}

final class DictionaryOrderTests: XCTestCase {
    private let network = RailNetwork.shared

    /// 역 고르기는 노선 순서가 아니라 이름순: 한국어는 ㄱ–ㅎ, 영어는 A–Z.
    func testStationsOfALineComeInDictionaryOrder() throws {
        let line = try XCTUnwrap(network.line("G"))
        let places = line.stations.compactMap { network.place(line.placeID($0)) }

        let ko = places.dictionarySections(korean: true)
        XCTAssertEqual(ko.flatMap(\.places).count, places.count, "빠진 역이 있다")
        let order = Array("ㄱㄴㄷㄹㅁㅂㅅㅇㅈㅊㅋㅌㅍㅎ").map(String.init)
        let initials = ko.map(\.initial)
        XCTAssertEqual(initials, order.filter(initials.contains), "ㄱ–ㅎ 차례가 아니다")
        // 긴자(ㄱ) · 시부야(ㅅ) · 아사쿠사(ㅇ)
        XCTAssertEqual(ko.first { $0.places.contains { $0.ja == "渋谷" } }?.initial, "ㅅ")
        XCTAssertEqual(ko.first { $0.places.contains { $0.ja == "浅草" } }?.initial, "ㅇ")

        let en = places.dictionarySections(korean: false)
        XCTAssertEqual(en.map(\.initial), en.map(\.initial).sorted(), "A–Z 차례가 아니다")
        XCTAssertEqual(en.first?.places.first?.en, places.map(\.en).min())
    }
}

final class SearchTests: XCTestCase {
    private let network = RailNetwork.shared

    func testKoreanJapaneseEnglishAndCode() {
        XCTAssertEqual(network.search("신주쿠").first?.ja, "新宿")
        XCTAssertEqual(network.search("新宿").first?.ja, "新宿")
        XCTAssertEqual(network.search("shinjuku").first?.ja, "新宿")
        XCTAssertEqual(network.search("シンジュク").first?.ja, "新宿")
        XCTAssertEqual(network.search("m8", preferring: "tokyo").first?.ja, "新宿")
        XCTAssertEqual(network.search("m8", preferring: "nagoya").first?.ja, "名城公園")
    }
}

final class RoutePlannerTests: XCTestCase {
    private let planner = RoutePlanner(network: RailNetwork.shared)
    private let network = RailNetwork.shared

    private func check(_ route: Route, from: String, to: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(route.segments.first?.boarding.ja, from, file: file, line: line)
        XCTAssertEqual(route.segments.last?.alighting.ja, to, file: file, line: line)
        for (a, b) in zip(route.segments, route.segments.dropFirst()) {
            let walk = RailNetwork.shared.transferNames(at: a.line.placeID(a.alighting))
            XCTAssertTrue(walk.contains(b.line.placeID(b.boarding)), "환승이 끊김: \(a.alighting.ja) → \(b.boarding.ja)", file: file, line: line)
        }
    }

    func testOneLineNoTransfer() throws {
        // 긴자선 한 줄: 시부야 → 아사쿠사
        let route = try XCTUnwrap(planner.routes(from: "渋谷", to: "浅草").first)
        check(route, from: "渋谷", to: "浅草")
        XCTAssertEqual(route.transferCount, 0)
        XCTAssertEqual(route.segments.first?.line.id, "G")
        XCTAssertEqual(route.segments.first?.headingSign, "浅草方面")
    }

    func testMinutesFollowTheEverydayTrain() throws {
        // 지하철은 역마다 서는 시간 그대로(긴자선 약 32분), 교외 노선은 급행 기준.
        // 모든 역에 서는 셈이면 나리타 공항이 2시간을 넘었다.
        let ginza = try XCTUnwrap(planner.routes(from: "渋谷", to: "浅草").first)
        XCTAssertEqual(ginza.estimatedMinutes, 32, accuracy: 3)
        let narita = try XCTUnwrap(planner.routes(from: "京成上野", to: "成田空港").first)
        XCTAssertLessThan(narita.estimatedMinutes, 90)
        XCTAssertGreaterThan(narita.estimatedMinutes, 45)
    }

    func testAlternativesAreRealAndLabelled() throws {
        // 도쿄 한복판은 길이 여럿이다: 추천 말고도 다른 길이 나온다.
        let routes = planner.routes(from: "新宿", to: "東京")
        XCTAssertGreaterThan(routes.count, 1)
        XCTAssertEqual(Set(routes).count, routes.count)
        for r in routes { check(r, from: r.segments.first!.boarding.ja, to: r.segments.last!.alighting.ja) }
        XCTAssertTrue([String(localized: "추천"), String(localized: "가장 싼 길")].contains(RoutePlanner.label(for: routes[0], in: routes)))
        for r in routes.dropFirst() {
            XCTAssertLessThanOrEqual(r.estimatedMinutes, routes[0].estimatedMinutes + RoutePlanner.detourMinutes + 1)
            let label = RoutePlanner.label(for: r, in: routes)
            if [String(localized: "요금 한 번"), String(localized: "요금 덜 나뉨")].contains(label) { XCTAssertLessThan(r.operatorChanges, routes[0].operatorChanges) }
            if label == String(localized: "환승 적게") { XCTAssertLessThan(r.transferCount, routes[0].transferCount) }
        }
    }

    /// 공표된 요금과 같은지. 메트로는 실제 탄 길이 아니라 가장 짧은 길로 셈한다.
    func testFaresMatchPublishedFares() throws {
        func fare(_ from: String, _ to: String, only operators: Set<String>) throws -> Fare? {
            let others = Set(RailNetwork.shared.lines.filter { !operators.contains($0.operator) }.map(\.id))
            return try XCTUnwrap(planner.routes(from: from, to: to, avoiding: others).first, "\(from) → \(to)").fare
        }
        let metro: Set = ["東京メトロ"], toei: Set = ["都営地下鉄"]
        // 新宿御苑前 → 東銀座: 타는 길은 6.2km 지만 가장 짧은 길 5.9km 로 셈해 178엔 (영업 규정 제82조의 예)
        XCTAssertEqual(try fare("新宿御苑前", "東銀座", only: metro), Fare(ic: 178, ticket: 180))
        XCTAssertEqual(try fare("渋谷", "浅草", only: metro), Fare(ic: 252, ticket: 260))
        XCTAssertEqual(try fare("綾瀬", "北千住", only: metro), Fare(ic: 155, ticket: 160))
        XCTAssertEqual(try fare("新宿", "本八幡", only: toei), Fare(ic: 377, ticket: 380))
        XCTAssertEqual(try fare("目黒", "白金高輪", only: toei), Fare(ic: 178, ticket: 180))
        // 갈아타는 할인 70엔: 渋谷 → 青山一丁目(메트로 178) + 青山一丁目 → 六本木(도에이 178)
        let shibuyaRoppongi = try XCTUnwrap(planner.routes(from: "渋谷", to: "六本木", avoiding: ["H"])
            .first { $0.segments.map(\.line.operator) == ["東京メトロ", "都営地下鉄"] })
        XCTAssertEqual(shibuyaRoppongi.fare, Fare(ic: 178 + 178 - 70, ticket: 180 + 180 - 70))
    }

    /// JR동일본: 2026-03-14 개정 뒤 공표된 구간 요금. 지하철로 갈아타면 할인 없이 더한다.
    func testJRFares() throws {
        func fare(_ from: String, _ to: String) throws -> Fare? {
            let others = Set(RailNetwork.shared.lines.filter { $0.operator != "JR東日本" }.map(\.id))
            return try XCTUnwrap(planner.routes(from: from, to: to, avoiding: others).first, "\(from) → \(to)").fare
        }
        XCTAssertEqual(try fare("東京", "神田"), Fare(ic: 155, ticket: 160))
        XCTAssertEqual(try fare("東京", "新宿"), Fare(ic: 253, ticket: 260))
        XCTAssertEqual(try fare("新宿", "大宮"), Fare(ic: 528, ticket: 530))
        // 따로 정한 구간: 보통 요금표보다 싸다
        XCTAssertEqual(try fare("渋谷", "吉祥寺"), Fare(ic: 281, ticket: 290))

        let mixed = try XCTUnwrap(planner.routes(from: "原宿", to: "六本木").first { r in
            r.segments.map(\.line.operator) == ["JR東日本", "東京メトロ"] && r.segments[0].alighting.ja == "恵比寿"
        })
        XCTAssertEqual(mixed.fare, Fare(ic: 155 + 178, ticket: 160 + 180))
    }

    /// 실제 역 표지판 사진에서 읽은 글자로: 긴자선 渋谷 → 上野 를 타고 가며 上野広小路 와 上野 의 표지판을 비춘다.
    /// 벽 표지판에는 이 역, 다음 역, 가는 쪽(方面), 노선 안내까지 한꺼번에 적혀 있다.
    func testRealStationSignPhotos() throws {
        struct File: Decodable {
            struct Sign: Decodable { let source: String; let station: String; let boxes: [[Box]] }
            enum Box: Decodable {
                case text(String), number(Double)
                init(from decoder: Decoder) throws {
                    let c = try decoder.singleValueContainer()
                    if let text = try? c.decode(String.self) { self = .text(text) } else { self = .number(try c.decode(Double.self)) }
                }
                var number: Double { if case .number(let n) = self { n } else { 0 } }
                var text: String { if case .text(let t) = self { t } else { "" } }
            }
            let signs: [Sign]
        }
        let url = try XCTUnwrap(Bundle(for: RoutePlannerTests.self).url(forResource: "real-signs", withExtension: "json"))
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        let route = try XCTUnwrap(planner.routes(from: "渋谷", to: "上野").first { $0.segments.count == 1 })
        let judge = StationSignJudge(leg: TripGuide(route: route).legs[0], route: route)
        XCTAssertEqual(file.signs.count, 3)
        for sign in file.signs {
            let boxes = sign.boxes.map { b in
                TrainBoardJudge.TextBox(text: b[0].text, minY: b[3].number - b[1].number / 2, maxY: b[3].number + b[1].number / 2, minX: b[2].number)
            }
            XCTAssertEqual(judge.judge(boxes: boxes)?.station, sign.station, sign.source)
        }
        XCTAssertEqual(judge.verdict(at: judge.track.firstIndex(of: "上野")!), .alight(station: "上野", transfer: false))
    }

    /// 역 표지판을 비추면: 내릴 역, 아직, 지나옴, 반대 방향을 가려 말한다.
    func testStationSignSaysWhetherToGetOff() throws {
        // 긴자선 渋谷(G01) → 上野(G16): 表参道 · 赤坂見附 · 銀座 를 지나간다
        let route = try XCTUnwrap(planner.routes(from: "渋谷", to: "上野").first { $0.segments.count == 1 })
        let guide = TripGuide(route: route)
        let judge = StationSignJudge(leg: guide.legs[0], route: route, alternatives: planner.routes(from: "渋谷", to: "上野").filter { $0 != route })
        XCTAssertEqual(judge.judge(rows: ["上野", "うえの"]), .alight(station: "上野", transfer: false))
        // 표지판에는 앞뒤 역도 적혀 있다: 가운데가 이 역
        XCTAssertEqual(judge.judge(rows: ["稲荷町 上野 上野広小路"]), .alight(station: "上野", transfer: false))
        XCTAssertEqual(judge.judge(rows: ["上野", "稲荷町", "上野広小路"]), .alight(station: "上野", transfer: false))
        guard case .stay(_, let left, _)? = judge.judge(rows: ["外苑前"]) else { return XCTFail("外苑前 은 아직 내릴 역이 아니다") }
        XCTAssertEqual(left, route.segments[0].stations.count - 1 - (route.segments[0].stations.firstIndex { $0.ja == "外苑前" } ?? 0))
        XCTAssertEqual(judge.judge(rows: ["稲荷町"]), .passed(station: "稲荷町", back: 1))
        // 한쪽만 보이면 어느 역인지 모른다
        XCTAssertEqual(judge.judge(rows: ["上野", "稲荷町"]), .unclear)
        // 가는 쪽을 적은 줄(方面)은 이 역 이름이 아니다
        XCTAssertEqual(judge.judge(rows: ["上野", "田原町 浅草方面"]), .alight(station: "上野", transfer: false))
        // 노선 이름 속의 역 이름은 세지 않는다
        XCTAssertEqual(judge.judge(rows: ["上野", "銀座線案内"]), .alight(station: "上野", transfer: false))
        // 이 역과 다음 역만 적힌 표지판: 크게 적힌 쪽이 이 역
        let big = TrainBoardJudge.TextBox(text: "上野", minY: 0.8, maxY: 0.9, minX: 0.3)
        let small = TrainBoardJudge.TextBox(text: "稲荷町", minY: 0.82, maxY: 0.87, minX: 0.7)
        XCTAssertEqual(judge.judge(boxes: [big, small]), .alight(station: "上野", transfer: false))
        XCTAssertNil(judge.judge(rows: ["新宿", "出口"]))
        // 갈아탈 수 있는 역: 내리지 말라고만 하지 않고 그대로 가라고 말한다
        guard case .stay(_, _, let yen)? = judge.judge(rows: ["表参道"]) else { return XCTFail() }
        XCTAssertNotNil(yen)
        XCTAssertEqual(judge.judge(rows: ["表参道"])?.title, String(localized: "그대로 앉아 계세요"))
        // 지금 여기를 맞출 자리: 탄 역이 0
        XCTAssertEqual(judge.stopIndex(of: .alight(station: "上野", transfer: false)), guide.legs[0].stops.count - 1)

        // 반대 방향: 新橋 → 上野 인데 虎ノ門 표지판이 보인다
        let short = try XCTUnwrap(planner.routes(from: "新橋", to: "上野").first { $0.segments.count == 1 && $0.segments[0].line.id == "G" })
        let back = StationSignJudge(leg: TripGuide(route: short).legs[0], route: short)
        guard case .wrongWay(let station, let stops)? = back.judge(rows: ["虎ノ門"]) else { return XCTFail("반대 방향을 알아채지 못했다") }
        XCTAssertEqual(station, "虎ノ門")
        XCTAssertEqual(stops, short.segments[0].stopCount + 1)

        // 갈아타는 길: 첫 열차의 내릴 역에서는 내려 갈아타라고 한다
        let two = try XCTUnwrap(planner.routes(from: "池袋", to: "浅草").first { $0.transferCount == 1 })
        let legs = TripGuide(route: two).legs
        let first = StationSignJudge(leg: legs[0], route: two)
        XCTAssertEqual(first.judge(rows: [legs[0].alighting.station.ja]), .alight(station: legs[0].alighting.station.ja, transfer: true))
    }

    /// 오키나와를 고르면 오키나와만 나온다. 이 도시에 없는 이름을 찾아도 다른 도시는 나오지 않는다.
    func testPickerStaysInTheChosenCity() {
        for query in ["역", "공항", "나하", "s", "m"] {
            let here = network.find(query, in: "okinawa")
            guard !network.search(query, region: "okinawa").isEmpty else { continue }
            XCTAssertEqual(Set(here.places.map(\.region)).union(here.spots.map(\.region)), ["okinawa"], query)
        }
        XCTAssertFalse(network.search("나하", region: "okinawa").isEmpty)
        XCTAssertTrue(network.find("신주쿠", in: "okinawa").places.isEmpty)
        XCTAssertTrue(network.find("신주쿠", in: "okinawa").spots.isEmpty)
        XCTAssertTrue(network.find("도톤보리", in: "tokyo").spots.isEmpty)
        XCTAssertTrue(network.find("", in: "okinawa").places.isEmpty)
    }

    /// 도시를 옮기면 상관없는 길은 비우고, 그 도시가 낀 길은 둔다.
    func testMovingCityClearsTheOldRoute() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "city-move-test"))
        defer { defaults.removePersistentDomain(forName: "city-move-test") }
        defaults.set("tokyo/新宿", forKey: "planner.from")
        defaults.set("tokyo/東京", forKey: "planner.to")
        Region.move(to: "tokyo", defaults: defaults)
        XCTAssertEqual(defaults.string(forKey: "planner.from"), "tokyo/新宿")
        Region.move(to: "okinawa", defaults: defaults)
        XCTAssertEqual(defaults.string(forKey: Region.homeKey), "okinawa")
        XCTAssertNil(defaults.string(forKey: "planner.from"))
        XCTAssertNil(defaults.string(forKey: "planner.to"))
    }

    /// 가장 싼 길은 빠른 길 후보에 없어도 따로 찾아 보이고, 요금을 모르는 길이 섞이면 싸다고 말하지 않는다.
    func testCheapestRouteIsOffered() throws {
        for basis in FareBasis.allCases {
            use(basis)
            // 新宿 → 東京: 메트로가 JR 보다 싸다. 표 210엔, 교통카드 209엔
            XCTAssertEqual(planner.routes(from: "新宿", to: "東京").compactMap(\.fare?.yen).min(), basis == .ticket ? 210 : 209)
            for (from, to) in [("新宿", "東京"), ("渋谷", "上野"), ("池袋", "浅草"), ("品川", "秋葉原")] {
                let routes = planner.routes(from: from, to: to)
                let fares = routes.compactMap(\.fare?.yen)
                for r in routes where RoutePlanner.isCheapest(r, in: routes) {
                    XCTAssertEqual(fares.count, routes.count, "\(from) → \(to)")
                    XCTAssertEqual(r.fare?.yen, fares.min(), "\(from) → \(to)")
                }
            }
        }
    }

    /// 설정에서 고르지 않았으면 표가 기본이고, 고르면 큰 금액이 따라 바뀐다.
    func testFareBasisDefaultsToTicket() {
        use(nil)
        let fare = Fare(ic: 209, ticket: 210)
        XCTAssertEqual(FareBasis.current, .ticket)
        XCTAssertEqual(fare.yen, 210)
        use(.card)
        XCTAssertEqual(fare.yen, 209)
    }

    /// 시험 동안만 기본 요금을 바꾼다. 끝나면 쓰던 값으로 돌린다.
    private func use(_ basis: FareBasis?) {
        let before = UserDefaults.standard.string(forKey: FareBasis.key)
        addTeardownBlock { UserDefaults.standard.set(before, forKey: FareBasis.key) }
        UserDefaults.standard.set(basis?.rawValue, forKey: FareBasis.key)
    }

    /// 더 비싼 길에는 더 내고 무엇을 얻는지 말한다. 시간은 어림이라 비슷하면 비슷하다고 한다.
    func testTradeoffSaysWhatTheExtraYenBuys() throws {
        for basis in FareBasis.allCases {
            use(basis)
            var seen = Set<Bool>()
            for (from, to) in [("新宿", "東京"), ("渋谷", "上野"), ("池袋", "浅草"), ("品川", "秋葉原"), ("新宿", "六本木"), ("上野", "六本木"), ("渋谷", "大手町")] {
                let routes = planner.routes(from: from, to: to)
                let low = routes.compactMap(\.fare?.yen).min()
                // 추천(맨 앞)은 더 비싸기만 한 길이 아니다
                if let first = routes.first { XCTAssertNotEqual(RoutePlanner.tradeoff(for: first, in: routes)?.isWorthConsidering, false, "\(from) → \(to)") }
                for r in routes {
                    let t = RoutePlanner.tradeoff(for: r, in: routes)
                    guard let yen = r.fare?.yen, let low, yen > low else { XCTAssertNil(t, "\(from) → \(to)"); continue }
                    let note = try XCTUnwrap(t, "\(from) → \(to)")
                    XCTAssertEqual(note.baseYen + note.extraYen, yen)
                    let base = try XCTUnwrap(routes.filter { $0.fare?.yen == low }.min { $0.estimatedMinutes < $1.estimatedMinutes })
                    let saved = base.estimatedMinutes - r.estimatedMinutes
                    switch note.gain {
                    case .faster(let minutes): XCTAssertEqual(minutes, saved); XCTAssertGreaterThan(saved, 5)
                    case .fewerTransfers(let n): XCTAssertEqual(n, base.transferCount - r.transferCount); XCTAssertGreaterThan(n, 0)
                    case .sameTime: XCTAssertGreaterThanOrEqual(r.transferCount, base.transferCount)
                    case .slower: XCTAssertLessThan(saved, -5)
                    }
                    seen.insert(note.isWorthConsidering)
                }
            }
            XCTAssertFalse(seen.isEmpty, "더 비싼 길이 하나도 없어 확인하지 못했다")
        }
    }

    /// 안 갈아타고 갈 수 있으면 그 길이 목록에 있고, 갈아타면 어디서 무엇으로인지 말한다.
    func testTransferNeedIsStated() throws {
        XCTAssertTrue(planner.routes(from: "新宿", to: "東京").contains { $0.transferCount == 0 })
        for r in planner.routes(from: "池袋", to: "浅草") { XCTAssertEqual(r.transferSteps.count, r.transferCount) }
    }

    /// 요금표가 없는 회사가 끼거나 규칙이 갈리면 금액을 말하지 않는다.
    func testFareIsUnknownOutsideTheTable() throws {
        XCTAssertNil(try XCTUnwrap(planner.routes(from: "osaka/梅田", to: "osaka/なんば").first).fare)
        // 나리타공항은 공항 추가 요금이 따로 붙는다
        let narita = try XCTUnwrap(planner.routes(from: "千葉", to: "成田空港").first { $0.segments.allSatisfy { $0.line.operator == "JR東日本" } })
        XCTAssertNil(narita.fare)
        // 할인 환승역으로 지정되지 않은 곳(메트로 新宿 → 도에이 新宿)에서 갈아타는 길
        let network = RailNetwork.shared
        func ride(_ line: String, _ from: String, _ to: String) throws -> RouteSegment {
            let l = try XCTUnwrap(network.line(line))
            let a = try XCTUnwrap(l.stations.firstIndex { $0.ja == from }), b = try XCTUnwrap(l.stations.firstIndex { $0.ja == to })
            return RouteSegment(line: l, indices: a < b ? Array(a...b) : Array((b...a).reversed()), step: a < b ? 1 : -1)
        }
        XCTAssertNil(Route(segments: [try ride("M", "西新宿", "新宿"), try ride("S", "新宿", "曙橋")]).fare)
        XCTAssertNotNil(Route(segments: [try ride("M", "西新宿", "新宿三丁目"), try ride("S", "新宿三丁目", "曙橋")]).fare)
        // JR 와 메트로 사이에 개찰구가 없는 역
        XCTAssertNil(Route(segments: [try ride("JC", "高円寺", "中野"), try ride("T", "中野", "落合")]).fare)
    }

    func testRouteWithTransfer() throws {
        let routes = planner.routes(from: "池袋", to: "銀座")
        XCTAssertFalse(routes.isEmpty)
        for r in routes { check(r, from: "池袋", to: "銀座") }
    }

    func testYamanoteLoopDirection() throws {
        // 시나가와 → 다마치: 야마노테선만 다니는 구간, 번호가 커지는 쪽(内回り).
        let r = try XCTUnwrap(planner.routes(from: "品川", to: "田町").first)
        let seg = try XCTUnwrap(r.segments.first)
        XCTAssertEqual(seg.line.id, "JY")
        XCTAssertEqual(seg.loopSign, "内回り")
        // 표지판은 주요 역 둘: 東京・上野方面
        XCTAssertEqual(seg.headingSign, "東京・上野方面")
    }

    func testOedoChangesTrainsWhenPassingTochomae() throws {
        // 新宿(E27) → 新宿西口(E01) 를 오에도선으로 가면 都庁前 을 지나므로 거기서 열차를 바꾼다.
        let r = try XCTUnwrap(planner.routes(from: "東新宿", to: "西新宿五丁目").first)
        for seg in r.segments where seg.line.loopBreak != nil {
            let inner = seg.stations.dropFirst().dropLast().map(\.ja)
            XCTAssertFalse(inner.contains("都庁前"), "都庁前 을 지나치는 한 구간이 있다: \(seg.stations.map(\.ja))")
        }
    }

    func testFewerTransfersLabelIsTrue() {
        // "환승 적게" 는 정말 환승이 적을 때만 붙는다.
        for (a, b) in [("池袋", "浅草"), ("渋谷", "押上"), ("新宿", "東京"), ("中野", "大門")] {
            let routes = planner.routes(from: a, to: b)
            guard let first = routes.first else { continue }
            for r in routes where RoutePlanner.label(for: r, in: routes) == String(localized: "환승 적게") {
                XCTAssertLessThan(r.transferCount, first.transferCount, "\(a)→\(b)")
            }
        }
    }

    func testArrivingAtAPassageLinkedStationIsArriving() throws {
        // 모노레일로 하네다 제1·제2터미널에 닿으면 게이큐 하네다역까지 한 번 더 타지 않는다.
        let r = try XCTUnwrap(planner.routes(from: "新宿", to: "羽田空港第1・第2ターミナル").first)
        let names = RailNetwork.shared.transferNames(at: RailNetwork.key("羽田空港第1・第2ターミナル", region: "tokyo"))
        let last = try XCTUnwrap(r.segments.last)
        XCTAssertTrue(names.contains(last.line.placeID(last.alighting)))
        XCTAssertLessThanOrEqual(r.transferCount, 1)
    }

    func testShinjukuToKokusaiTenjijo() throws {
        // 신주쿠 → 국제전시장(도쿄 빅사이트): 사이쿄선이 린카이선으로 그대로 이어 간다.
        let r = try XCTUnwrap(planner.routes(from: "新宿", to: "国際展示場").first)
        XCTAssertEqual(r.segments.first?.boarding.ja, "新宿")
        XCTAssertEqual(r.segments.last?.alighting.ja, "国際展示場")
        if r.segments.count == 2 {
            XCTAssertTrue(r.staysOnTrain(between: r.segments[0], and: r.segments[1]))
        }
    }

    func testOtherCitiesRoute() throws {
        // 오사카 우메다 → 난바(미도스지선 한 줄), 교토역 → 가라스마오이케.
        let osaka = try XCTUnwrap(planner.routes(from: "osaka/梅田", to: "osaka/なんば").first)
        XCTAssertEqual(osaka.transferCount, 0)
        XCTAssertFalse(planner.routes(from: "kyoto/京都", to: "kyoto/烏丸御池").isEmpty)
        // 도시가 다르면 경로가 없다.
        XCTAssertTrue(planner.routes(from: "新宿", to: "osaka/梅田").isEmpty)
    }

    /// 공항과 유명 관광지로 가는 길: 여행자가 가장 아쉬워할 곳은 빠지면 안 된다.
    func testAirportsAndFamousSights() throws {
        // (출발, 도착, 타는 노선 차례)
        let trips: [(String, String, [String])] = [
            ("sapporo/札幌", "sapporo/新千歳空港", ["sapporo.JR-H"]),                 // 신치토세 공항
            ("sapporo/小樽", "sapporo/新千歳空港", ["sapporo.JR-S", "sapporo.JR-H"]),
            ("nagoya/名鉄名古屋", "nagoya/中部国際空港", ["nagoya.NH", "nagoya.TA"]),   // 주부 공항
            ("fukuoka/西鉄福岡", "fukuoka/太宰府", ["fukuoka.T", "fukuoka.D"]),          // 다자이후
            ("hiroshima/原爆ドーム前", "hiroshima/広電宮島口", ["hiroshima.M2"]),       // 미야지마
            ("東京", "kamakura/鎌倉", ["JO"]),                                          // 가마쿠라
            ("下北沢", "hakone/箱根湯本", ["OH", "hakone.OH"]),                            // 하코네
            ("東京", "成田空港", ["JO", "JO-n"]),
            ("sendai/仙台", "sendai/仙台空港", ["sendai.SAT"]),
            ("kobe/三宮", "kobe/神戸空港", ["kobe.P"]),
            ("新宿", "高尾山口", ["KO", "KO-t"]),
            ("kyoto/京都", "kobe/姫路", ["osaka.JR-A"]),
            ("kyoto/京都", "nara/近鉄奈良", ["kyoto.KN-B", "osaka.KN"]),
        ]
        for (from, to, lines) in trips {
            let routes = planner.routes(from: from, to: to)
            XCTAssertTrue(routes.contains { $0.segments.map(\.line.id) == lines },
                          "\(from)→\(to): \(routes.map { $0.segments.map(\.line.id) })")
        }
        // 그대로 타고 간다: 메이테쓰 나고야 → 주부 공항, 삿포로 쪽 오타루 → 공항
        for (from, to) in [("nagoya/名鉄名古屋", "nagoya/中部国際空港"), ("sapporo/小樽", "sapporo/新千歳空港")] {
            let r = try XCTUnwrap(planner.routes(from: from, to: to).first { $0.segments.count == 2 }, "\(from)→\(to)")
            XCTAssertTrue(r.staysOnTrain(between: r.segments[0], and: r.segments[1]), "\(from)→\(to)")
        }
        // 이름이 다른 역을 걸어서 잇는다: 지하철 하카타 → 덴진 ↔ 니시테쓰 후쿠오카 → 다자이후
        XCTAssertFalse(planner.routes(from: "fukuoka/博多", to: "fukuoka/太宰府").isEmpty)
        XCTAssertFalse(planner.routes(from: "浅草", to: "東武日光").isEmpty)
        // 신주쿠에서는 JR(쇼난신주쿠라인 → 도카이도선)로도 오다큐로도 간다. 어느 쪽이든 마지막은 하코네 등산철도.
        XCTAssertEqual(planner.routes(from: "新宿", to: "hakone/箱根湯本").first?.segments.last?.line.id, "hakone.OH")
        XCTAssertEqual(planner.routes(from: "新宿", to: "hakone/強羅").first?.segments.last?.line.id, "hakone.OH-t")
        XCTAssertFalse(planner.routes(from: "nagasaki/長崎駅前", to: "nagasaki/大浦天主堂").isEmpty)
    }

    /// 지방으로 묶은 도시는 빠짐없이, 북에서 남으로.
    func testRegionsAreGroupedByArea() {
        let network = RailNetwork.shared
        let groups = network.regionsByArea
        XCTAssertEqual(groups.flatMap(\.regions).count, network.regions.count)
        XCTAssertEqual(groups.first?.area, .hokkaido)
        XCTAssertEqual(groups.first?.regions.map(\.id), ["sapporo", "hakodate"])
        XCTAssertEqual(Set(network.places.map(\.region)).subtracting(Region.all.map(\.id)), [], "이름 없는 도시가 있다")
    }

    func testSubwayRunsThroughOntoPartnerLines() throws {
        // 지하철이 다른 회사 구간으로 이어 달린다: 갈아타지 않고 그대로 타고 간다.
        for (from, to, first, second) in [("飯田橋", "浦和美園", "N", "SR"), ("東葉勝田台", "大手町", "TR", "T"),
                                          ("osaka/梅田", "osaka/箕面萱野", "osaka.M", "osaka.KQ"),
                                          ("osaka/生駒", "osaka/本町", "osaka.KH", "osaka.C")] {
            let r = try XCTUnwrap(planner.routes(from: from, to: to).first, "\(from)→\(to)")
            XCTAssertEqual(r.segments.map(\.line.id), [first, second], "\(from)→\(to)")
            XCTAssertTrue(r.staysOnTrain(between: r.segments[0], and: r.segments[1]), "\(from)→\(to)")
        }
        // 역 번호를 함께 쓰는 역(江坂 M11)은 한 역으로 묶인다.
        XCTAssertEqual(Set(try XCTUnwrap(RailNetwork.shared.place("osaka/江坂")).stops.map(\.lineID)), ["osaka.M", "osaka.KQ"])
    }

    func testTouristAndAirportLines() throws {
        // 갈아타지 않고 한 줄로 가는 길: 공항 · 테마파크 · 나라 · 아라시야마.
        for (from, to, line) in [("osaka/なんば", "osaka/関西空港", "osaka.NK"), ("osaka/天王寺", "osaka/関西空港", "osaka.JR-R"),
                                 ("東京", "舞浜", "JE"), ("osaka/大阪難波", "nara/近鉄奈良", "osaka.KN"),
                                 ("kyoto/京都", "nara/奈良", "kyoto.JR-D"), ("kyoto/京都", "kyoto/嵯峨嵐山", "kyoto.JR-E"),
                                 ("osaka/淀屋橋", "kyoto/祇園四条", "kyoto.KH"), ("osaka/大阪梅田", "kyoto/京都河原町", "kyoto.HK"),
                                 ("秋葉原", "つくば", "TX"), ("hiroshima/本通", "hiroshima/広域公園前", "hiroshima.A"),
                                 ("okinawa/那覇空港", "okinawa/首里", "okinawa.Y")] {
            let r = try XCTUnwrap(planner.routes(from: from, to: to).first, "\(from)→\(to)")
            XCTAssertEqual(r.segments.map(\.line.id), [line], "\(from)→\(to)")
        }
        // 도시를 넘는 길: 오사카 지하철에서 게이한으로 갈아타 교토로.
        let cross = try XCTUnwrap(planner.routes(from: "osaka/なんば", to: "kyoto/祇園四条").first)
        XCTAssertEqual(cross.segments.last?.line.id, "kyoto.KH")
        // 순환선에서 그대로 타고 USJ · 공항으로.
        for (to, line) in [("osaka/ユニバーサルシティ", "osaka.JR-P"), ("osaka/関西空港", "osaka.JR-R")] {
            let r = try XCTUnwrap(planner.routes(from: "osaka/大阪", to: to, avoiding: ["osaka.NK", "osaka.M", "osaka.Y", "osaka.T"])
                .first { $0.segments.last?.line.id == line }, to)
            let n = r.segments.count
            XCTAssertTrue(r.staysOnTrain(between: r.segments[n - 2], and: r.segments[n - 1]), to)
        }
    }

    func testSameNameButDifferentStationsStayApart() throws {
        let n = RailNetwork.shared
        // 이름만 같은 다른 역은 한 역으로 합쳐지지 않는다. 표지판 글자는 그대로다.
        for (apart, shared, line) in [("kyoto/阪急嵐山", "kyoto/嵐山", "kyoto.HK-A"), ("TX浅草", "浅草", "TX"),
                                      ("osaka/近鉄今里", "osaka/今里", "osaka.KN"), ("kobe/阪神尼崎", "kobe/尼崎", "osaka.HS-N")] {
            // 그 역에 서는 노선이 늘 수 있다(近鉄今里 는 나라선 · 오사카선이 함께 선다)
            XCTAssertTrue(try XCTUnwrap(n.place(apart), apart).stops.contains { $0.lineID == line }, apart)
            XCTAssertFalse(try XCTUnwrap(n.place(shared), shared).stops.contains { $0.lineID == line }, shared)
        }
        let hankyu = try XCTUnwrap(n.line("kyoto.HK-A"))
        XCTAssertEqual(hankyu.stations.last?.ja, "嵐山")
    }

    func testSameStationHasNoRoute() {
        XCTAssertTrue(planner.routes(from: "新宿", to: "新宿").isEmpty)
    }
}

final class BoardJudgeOnRouteTests: XCTestCase {
    func testBranchingTrainBeforeYourStopIsWrong() throws {
        // 후쿠오카 공항선: 天神 → 博多. 貝塚行 은 中洲川端 에서 箱崎線 으로 빠져 博多 에 안 간다.
        let planner = RoutePlanner(network: RailNetwork.shared)
        let toHakata = try XCTUnwrap(planner.routes(from: "fukuoka/天神", to: "fukuoka/博多").first?.segments.first)
        XCTAssertEqual(toHakata.boardJudge().judge(row: "貝塚 行"), .wrongDirection(matched: "貝塚"))
        // 中洲川端 까지라면 貝塚行 을 타도 된다.
        let toNakasu = try XCTUnwrap(planner.routes(from: "fukuoka/天神", to: "fukuoka/中洲川端").first?.segments.first)
        XCTAssertEqual(toNakasu.boardJudge().judge(row: "貝塚 行"), .board(matched: "貝塚"))
    }

    func testGinzaLineTowardAsakusa() throws {
        let planner = RoutePlanner(network: RailNetwork.shared)
        // 긴자에서 우에노로: 아사쿠사행은 타고, 시부야행은 반대.
        let seg = try XCTUnwrap(planner.routes(from: "銀座", to: "上野").first?.segments.first)
        let judge = seg.boardJudge()
        XCTAssertEqual(judge.judge(row: "浅草 行"), .board(matched: "浅草"))
        XCTAssertEqual(judge.judge(row: "渋谷 行"), .wrongDirection(matched: "渋谷"))
        // 타는 역 이름(승강장 역 이름판)은 판정에 쓰지 않는다.
        XCTAssertNil(judge.judge(row: "銀座"))
    }
}

/// 길찾기에서 틀리기 쉬운 곳: 행선지 · 열차 종류 · 환승 걷기 · 출구 · 멈춘 노선.
final class RouteGuideTests: XCTestCase {
    private let network = RailNetwork.shared
    private var planner: RoutePlanner { RoutePlanner(network: network) }

    private func segment(_ lineID: String, from: String, to: String) throws -> RouteSegment {
        let line = try XCTUnwrap(network.line(lineID))
        let a = try XCTUnwrap(line.stations.firstIndex { $0.ja == from })
        let b = try XCTUnwrap(line.stations.firstIndex { $0.ja == to })
        return RouteSegment(line: line, indices: Array(stride(from: a, through: b, by: a < b ? 1 : -1)), step: a < b ? 1 : -1)
    }

    func testDestinationsThatStopShortOfYours() throws {
        // 긴자선 시부야 → 긴자: 종점 浅草 는 타고, 그 앞 역에서 끝나는 열차는 닿지 않는다.
        let guide = try segment("G", from: "渋谷", to: "銀座").destinationGuide
        XCTAssertEqual(guide.ok, ["浅草"])
        XCTAssertTrue(guide.shortOfStop.map(\.ja).contains("表参道"))
        XCTAssertFalse(guide.shortOfStop.map(\.ja).contains("銀座"))
        XCTAssertNil(guide.junction)
    }

    func testBranchBeforeYourStopIsDrawnAsWrong() throws {
        // 주오선 신주쿠 → 하치오지: 青梅行 은 立川 에서 갈라진다.
        let past = try segment("JC", from: "新宿", to: "八王子").destinationGuide
        XCTAssertEqual(past.branchingOff, ["青梅"])
        XCTAssertEqual(past.junction?.ja, "立川")
        // 立川 까지만 가면 青梅行 도 탄다.
        let before = try segment("JC", from: "新宿", to: "立川").destinationGuide
        XCTAssertTrue(before.branchingOff.isEmpty)
        XCTAssertTrue(before.ok.contains("青梅"))
        // 반대쪽(도쿄 방면)으로 가면 갈라지는 곳은 뒤에 있어 그리지 않는다.
        XCTAssertNil(try segment("JC", from: "新宿", to: "東京").destinationGuide.junction)
    }

    func testExpressIsFasterAndSkipsSmallStations() throws {
        // 후쿠토신선 시부야 → 이케부쿠로: 급행이 각역정차보다 빠르다.
        let options = try segment("F", from: "渋谷", to: "池袋").serviceOptions
        let local = try XCTUnwrap(options.first)
        let express = try XCTUnwrap(options.first { $0.id == "express" })
        XCTAssertEqual(local.sign, "各停")
        XCTAssertTrue(local.stopsAt.allSatisfy { $0 })
        XCTAssertEqual(express.verdict, .board)
        XCTAssertLessThan(try XCTUnwrap(express.minutes), try XCTUnwrap(local.minutes))
        XCTAssertEqual(options.first { $0.id == "s-train" }?.verdict, .needsPaidSeat)
        // 기타산도에 내리려면 급행은 지나친다.
        let toKitasando = try segment("F", from: "渋谷", to: "北参道").serviceOptions
        let skipping = try XCTUnwrap(toKitasando.first { $0.id == "express" })
        XCTAssertEqual(skipping.verdict, .skipsYourStop)
        XCTAssertEqual(skipping.stopsAt.last, false)
        XCTAssertNil(skipping.minutes)
        // 각역정차만 다니는 노선에는 고를 것이 없다.
        XCTAssertTrue(try segment("G", from: "渋谷", to: "銀座").serviceOptions.isEmpty)
    }

    func testAllStationsTrainAppearsOnce() throws {
        // 주오선 쾌속은 快速 이 모든 역에 서는 열차다. 한 줄만 나온다.
        let options = try segment("JC", from: "新宿", to: "三鷹").serviceOptions
        XCTAssertEqual(options.first?.sign, "快速")
        XCTAssertEqual(options.filter { $0.sign == "快速" }.count, 1)
        XCTAssertEqual(Set(options.map(\.id)).count, options.count)
    }

    func testWalkBetweenDifferentlyNamedStations() throws {
        // 하라주쿠(JR) → 메이지진구마에(지요다선): 이름이 다르고 개찰구를 나간다.
        let walk = try segment("JY", from: "新宿", to: "原宿").walk(to: segment("C", from: "明治神宮前", to: "表参道"))
        XCTAssertTrue(walk.renamed)
        XCTAssertTrue(walk.outside)
        XCTAssertTrue(walk.changesOperator)
        // 같은 회사 같은 역: 이름도 같고 거리 숫자도 없다.
        let same = try segment("G", from: "渋谷", to: "表参道").walk(to: segment("C", from: "表参道", to: "乃木坂"))
        XCTAssertFalse(same.renamed)
        XCTAssertFalse(same.outside)
        XCTAssertNil(same.meters)
        // 구라마에는 이름이 같아도 떨어진 두 역이다.
        let kuramae = try segment("A", from: "浅草", to: "蔵前").walk(to: segment("E", from: "蔵前", to: "両国"))
        XCTAssertTrue(kuramae.outside)
        XCTAssertGreaterThan(try XCTUnwrap(kuramae.meters), 150)
        XCTAssertGreaterThan(try XCTUnwrap(kuramae.minutes), 3)
    }

    func testExitsAtArrival() {
        // 난바: 도톤보리는 14번 출구.
        let exits = network.exits(at: RailNetwork.key("なんば", region: "osaka"), preferring: "osaka.M")
        XCTAssertTrue(exits.contains { $0.spot.id == "osaka.dotonbori" && $0.exit == "14" })
        XCTAssertEqual(Set(exits.map(\.spot.id)).count, exits.count, "한 곳은 한 번만")
    }

    func testDetourLeavesTheStoppedLineOut() throws {
        // 긴자선이 멈추면 시부야 → 아사쿠사는 긴자선 없이 간다.
        let route = try XCTUnwrap(planner.routes(from: "渋谷", to: "浅草").first)
        let ginza = try XCTUnwrap(route.segments.first)
        let detour = try XCTUnwrap(planner.detours(around: ginza, of: route).first)
        XCTAssertFalse(detour.segments.contains { $0.line.id == "G" })
        XCTAssertEqual(detour.segments.first?.boarding.ja, "渋谷")
        // 오에도선은 파일 둘(E · Et)이 한 노선이다. 둘 다 뺀다.
        let oedo = try segment("E", from: "六本木", to: "大門")
        let around = planner.detours(around: oedo, of: Route(segments: [oedo]))
        XCTAssertFalse(around.isEmpty)
        XCTAssertFalse(around.contains { $0.segments.contains { ["E", "Et"].contains($0.line.id) } })
    }

    func testLastTrainHours() throws {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let at = { (h: Int) in c.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: h, minute: 30))! }
        XCTAssertTrue(LastTrain.isNear(at(23)))
        XCTAssertTrue(LastTrain.isNear(at(0)))
        XCTAssertFalse(LastTrain.isNear(at(12)))
        XCTAssertFalse(LastTrain.isNear(at(21)))
    }
}

/// 이름이 비슷한 역: 신주쿠에 역이 많아 출발역을 잘못 고른다.
final class LookalikeStationTests: XCTestCase {
    private let network = RailNetwork.shared
    private func place(_ ja: String, _ region: String = "tokyo") throws -> Place {
        try XCTUnwrap(network.place(ja: ja, region: region), ja)
    }

    func testShinjukuFamily() throws {
        let sanchome = try XCTUnwrap(network.lookalike(of: place("新宿三丁目")))
        XCTAssertEqual(sanchome.place.ja, "新宿")
        XCTAssertFalse(sanchome.linked)
        XCTAssertTrue((250...600).contains(sanchome.meters), "\(sanchome.meters)m")
        // 新宿西口 는 新宿 와 역 안으로 이어진다.
        XCTAssertEqual(try network.lookalike(of: place("新宿西口"))?.linked, true)
        // 西新宿五丁目 는 西新宿 보다 노선이 많은 新宿 를 가리킨다.
        XCTAssertEqual(try network.lookalike(of: place("西新宿五丁目"))?.place.ja, "新宿")
        // 큰 역 자신에는 표시가 없다.
        XCTAssertNil(try network.lookalike(of: place("新宿")))
    }

    func testOtherCitiesAndFarNames() throws {
        XCTAssertEqual(try network.lookalike(of: place("東梅田", "osaka"))?.place.ja, "梅田")
        // 이름만 같고 먼 역은 표시하지 않는다(1.5km 넘음).
        XCTAssertNil(try network.lookalike(of: place("新横浜", "yokohama")))
    }
}

final class TripGuideTests: XCTestCase {
    private let planner = RoutePlanner(network: RailNetwork.shared)

    func testStepsFollowTheRide() throws {
        // 한 줄: 타는 곳 → 타고 가기 → 나가기
        let one = TripGuide(route: try XCTUnwrap(planner.routes(from: "渋谷", to: "浅草").first))
        XCTAssertEqual(one.steps, [.board(0), .ride(0), .leave])
        // 갈아타기: 미도스지선 → 게이한
        let two = TripGuide(route: try XCTUnwrap(planner.routes(from: "osaka/梅田", to: "kyoto/祇園四条").first { $0.segments.count == 2 }))
        XCTAssertEqual(two.legs.count, 2)
        XCTAssertEqual(two.steps, [.board(0), .ride(0), .change(0), .board(1), .ride(1), .leave])
    }

    func testTrainThatRunsOnIsOneLeg() throws {
        // 미도스지선 → 기타오사카 급행: 내리지 않으니 한 열차
        let route = try XCTUnwrap(planner.routes(from: "osaka/梅田", to: "osaka/箕面萱野").first)
        let guide = TripGuide(route: route)
        XCTAssertEqual(guide.legs.count, 1)
        XCTAssertEqual(guide.steps, [.board(0), .ride(0), .leave])
        let leg = guide.legs[0]
        XCTAssertEqual(leg.stops.count, route.stopCount + 1, "갈아타는 역(江坂)은 한 번만")
        XCTAssertEqual(leg.runsOn.map(\.station.ja), ["江坂"])
        XCTAssertEqual(leg.stops.map(\.minutes), leg.stops.map(\.minutes).sorted())
    }

    func testClockGuessesWhereTheTrainIs() throws {
        let leg = TripGuide(route: try XCTUnwrap(planner.routes(from: "渋谷", to: "浅草").first)).legs[0]
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let clock = RideClock(index: 0, at: t0)
        XCTAssertEqual(clock.stopIndex(on: leg, at: t0), 0)
        let total = leg.alighting.minutes * 60
        XCTAssertEqual(clock.stopIndex(on: leg, at: t0.addingTimeInterval(total)), leg.stops.count - 1)
        XCTAssertEqual(clock.stopsLeft(on: leg, at: t0.addingTimeInterval(total / 2)),
                       leg.stops.count - 1 - clock.stopIndex(on: leg, at: t0.addingTimeInterval(total / 2)))
        // 알림은 내릴 역 바로 앞 역에 닿을 때
        let warning = try XCTUnwrap(clock.warning(on: leg))
        XCTAssertEqual(clock.stopIndex(on: leg, at: warning), leg.stops.count - 2)
        XCTAssertLessThan(warning, clock.arrival(at: leg.stops.count - 1, on: leg))
        // 앞 역에 와 있으면 알릴 것이 없다
        XCTAssertNil(RideClock(index: leg.stops.count - 2, at: t0).warning(on: leg))

        // 위치가 잡히면 그 역으로 맞춘다. 멀거나 지난 역이면 그대로.
        let s5 = leg.stops[5].station
        let fixed = try XCTUnwrap(clock.corrected(latitude: s5.lat, longitude: s5.lng, on: leg, now: t0))
        XCTAssertEqual(fixed.index, 5)
        XCTAssertNil(clock.corrected(latitude: 35.0, longitude: 135.0, on: leg, now: t0))
        let s1 = leg.stops[1].station
        XCTAssertNil(RideClock(index: 5, at: t0).corrected(latitude: s1.lat, longitude: s1.lng, on: leg, now: t0))
    }

    func testSplittingTrainSaysWhichCars() throws {
        // 오사카 → 간사이 공항 (순환선에서 그대로 한와선): 1〜4号車
        let route = try XCTUnwrap(planner.routes(from: "osaka/大阪", to: "osaka/関西空港", avoiding: ["osaka.NK", "osaka.M", "osaka.Y", "osaka.T"])
            .first { $0.segments.last?.line.id == "osaka.JR-R" })
        let leg = try XCTUnwrap(TripGuide(route: route).legs.last)
        XCTAssertEqual(leg.cars?.stayOn.cars, "1〜4号車")
        // 나뉘는 역 앞에서 내리거나, 공항에서 나오는 쪽이면 아무 칸이나
        let short = try XCTUnwrap(planner.routes(from: "osaka/天王寺", to: "osaka/鳳").first)
        XCTAssertNil(TripGuide(route: short).legs[0].cars)
        let back = try XCTUnwrap(planner.routes(from: "osaka/関西空港", to: "osaka/天王寺", avoiding: ["osaka.NK"]).first)
        XCTAssertNil(TripGuide(route: back).legs[0].cars)
    }

    func testSavedRouteComesBack() throws {
        for (a, b) in [("渋谷", "浅草"), ("新宿", "原宿"), ("osaka/梅田", "kyoto/祇園四条"), ("osaka/梅田", "osaka/箕面萱野")] {
            let route = try XCTUnwrap(planner.routes(from: a, to: b).first)
            XCTAssertEqual(Route(id: route.id), route, "\(a)→\(b)")
        }
        XCTAssertNil(Route(id: "nope:1,2"))
    }

    /// 저장된 안내를 되살릴 때 방향을 길찾기와 같은 규칙으로 읽는다.
    /// 예전에는 역 번호가 건너뛰는 구간(갈래)을 거꾸로 읽어, 다이내믹 아일랜드를 눌러 앱이 다시 열릴 때
    /// 노선 끝 너머의 역을 찾다 죽었다.
    func testRestoredRideNeverPointsOffTheLine() throws {
        for line in RailNetwork.shared.lines where !line.circular && line.stations.count > 2 {
            let last = line.stations.count - 1
            // 번호가 건너뛰어도 올라가면 +1, 내려가면 -1
            for (a, b, step) in [(0, 2, 1), (0, last, 1), (last, 0, -1), (last, last - 2, -1)] {
                let route = try XCTUnwrap(Route(id: "\(line.id):\(a),\(b)"), line.id)
                XCTAssertEqual(route.segments[0].step, step, "\(line.id) \(a)→\(b)")
                _ = route.segments[0].boardJudge()   // 죽지 않아야 한다
            }
        }
    }
}

/// Siri "시부야까지 몇 분" · "시부야에서 내릴 때 알려 줘"
final class SiriTransitTests: XCTestCase {
    private func station(_ name: String) throws -> StationEntity {
        StationEntity(try XCTUnwrap(RailNetwork.shared.search(name).first, name))
    }

    func testTravelTimeUsesThePlannersFastestRoute() throws {
        let (origin, route) = try TransitSiri.route(from: station("신주쿠"), to: station("시부야"))
        XCTAssertEqual(origin.ko, "신주쿠")
        XCTAssertGreaterThan(route.estimatedMinutes, 0)
    }

    func testSameStationIsRefused() throws {
        let shinjuku = try station("신주쿠")
        XCTAssertThrowsError(try TransitSiri.route(from: shinjuku, to: shinjuku))
    }

    /// 내릴 때 알림은 안내를 시작하고 한 걸음(승강장 → 열차 안) 나아간다 — 그 순서가 바뀌면 알림이 안 걸린다.
    func testGuideStartsAtBoardingThenRide() throws {
        let (_, route) = try TransitSiri.route(from: station("신주쿠"), to: station("시부야"))
        XCTAssertEqual(Array(TripGuide(route: route).steps.prefix(2)), [.board(0), .ride(0)])
    }
}

/// 글자 색은 놓이는 바탕마다 라이트 · 다크 모두 4.5:1 이상이다.
final class ThemeContrastTests: XCTestCase {
    func testTextColorsAreReadableInLightAndDark() {
        let texts = ["ink": Theme.ink, "inkSoft": Theme.inkSoft, "indigo": Theme.indigo]
        let grounds = ["paper": Theme.paper, "card": Theme.card, "목록 줄": Color(.secondarySystemGroupedBackground)]
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            for (textName, text) in texts {
                for (groundName, ground) in grounds {
                    let a = luminance(text, traits), b = luminance(ground, traits)
                    let contrast = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                    XCTAssertGreaterThanOrEqual(contrast, 4.5, "\(textName) / \(groundName) \(style == .dark ? "다크" : "라이트")")
                }
            }
        }
    }

    /// WCAG 상대 휘도
    private func luminance(_ color: Color, _ traits: UITraitCollection) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
        let lin = [r, g, b].map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]
    }
}
