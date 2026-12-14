import XCTest
@testable import JapanTransit

/// 길찾기 결과 화면이 쓰는 값을 여러 출발 · 도착 쌍에 대해 모두 계산해 본다: 죽으면 여기서 잡힌다.
final class RouteStressTests: XCTestCase {
    private let network = RailNetwork.shared
    private lazy var planner = RoutePlanner(network: network)

    private func exercise(from: String, to: String) {
        let routes = planner.routes(from: from, to: to)
        for route in routes {
            _ = RoutePlanner.label(for: route, in: routes)
            _ = (route.estimatedMinutes, route.transferCount, route.faresAddedOnTrain)
            for (s, n) in zip(route.segments, route.segments.dropFirst()) { _ = s.walk(to: n) }
            for s in route.segments {
                _ = (s.headingSign, s.heading, s.loopSign, s.destinationGuide, s.serviceOptions)
                _ = s.boardJudge()
                _ = network.exits(at: s.line.placeID(s.alighting), preferring: s.line.id)
                _ = planner.detours(around: s, of: route)
            }
        }
    }

    /// 두 역짜리 노선(나고야 가미이이다선)을 거꾸로 타면 방향이 뒤집혀 앱이 죽었다.
    func testTwoStationLineBackwards() throws {
        let route = try XCTUnwrap(planner.routes(from: "nagoya/平安通", to: "nagoya/上飯田").first)
        let seg = try XCTUnwrap(route.segments.first)
        XCTAssertEqual(seg.step, -1)
        XCTAssertEqual(seg.headingSign, "上飯田方面")
        exercise(from: "nagoya/千種", to: "nagoya/田県神社前")
    }

    /// 모든 노선의 모든 역에서 그 노선의 양 끝으로: 한 줄 안의 모든 방향 · 끝 역을 지난다.
    func testEveryLineEndToEveryStation() {
        for line in network.lines {
            let ends = [line.stations.first, line.stations.last].compactMap { $0 }.map(line.placeID)
            for s in line.stations {
                for e in ends { exercise(from: line.placeID(s), to: e); exercise(from: e, to: line.placeID(s)) }
            }
        }
    }

    func testManyRandomPairs() {
        let places = network.places
        for _ in 0..<3000 {
            exercise(from: places.randomElement()!.id, to: places.randomElement()!.id)
        }
    }
}
