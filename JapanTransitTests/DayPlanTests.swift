import XCTest
import LeeoKit
@testable import JapanTransit

/// 하루 일정: 한 구간을 마치면 다음 곳으로 넘어가고, 고치거나 지워도 지금 자리를 잃지 않는다.
@MainActor
final class DayPlanTests: XCTestCase {
    private let network = RailNetwork.shared

    private func plan(_ places: String...) -> DayPlan {
        var p = DayPlan()
        places.forEach { p.add($0) }
        return p
    }

    func testArrivingMovesToTheNextStop() throws {
        var p = plan("a", "b", "a")
        XCTAssertEqual(p.next?.place, "b")
        p.arrive(at: p.stops[1].id)
        XCTAssertEqual(p.next?.id, p.stops[2].id, "돌아갈 숙소처럼 같은 곳이 두 번 있어도 다음 줄로 간다")
        p.arrive(at: p.stops[2].id)
        XCTAssertNil(p.next)
        XCTAssertTrue(p.isFinished)
    }

    func testSamePlaceTwiceInARowIsIgnored() {
        XCTAssertEqual(plan("a", "a", "b").stops.map(\.place), ["a", "b"])
    }

    func testRemovingTheCurrentStopKeepsVisitedOnesVisited() {
        var p = plan("a", "b", "c", "d")
        p.arrive(at: p.stops[2].id)
        p.remove(at: [2])
        XCTAssertEqual(p.hereIndex, 1)
        XCTAssertEqual(p.next?.place, "d")
        p.remove(at: [0, 1, 2])
        XCTAssertTrue(p.stops.isEmpty)
        XCTAssertNil(p.next)
        XCTAssertFalse(p.isFinished)
    }

    func testReordering() {
        var p = plan("a", "b", "c")
        p.move(from: [2], to: 0)
        XCTAssertEqual(p.stops.map(\.place), ["c", "a", "b"])
        XCTAssertEqual(p.next?.place, "a", "떠나기 전에는 맨 위가 지금 있는 곳이다")
        p.arrive(at: p.stops[1].id)
        p.move(from: [1], to: 3)
        XCTAssertEqual(p.stops.map(\.place), ["c", "b", "a"])
        XCTAssertTrue(p.isFinished, "떠난 뒤에는 지금 있는 줄을 따라간다")
    }

    func testPlanSurvivesRelaunch() throws {
        let name = "dayplan.test"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = DayPlanStore(defaults: defaults)
        store.plan.add("a")
        store.plan.add("b")
        store.plan.arrive(at: store.plan.stops[1].id)
        XCTAssertEqual(DayPlanStore(defaults: defaults).plan, store.plan)
    }

    /// 안내를 끝까지 마쳐야 일정이 넘어간다. 도중에 끝내면 그대로다.
    func testFinishingTheGuideAdvancesThePlan() throws {
        let saved = DayPlanStore.shared.plan
        defer { TripSession.shared.end(); DayPlanStore.shared.plan = saved }
        let from = try XCTUnwrap(network.place(ja: "新宿", region: "tokyo")), to = try XCTUnwrap(network.place(ja: "渋谷", region: "tokyo"))
        DayPlanStore.shared.plan = plan(from.id, to.id)
        let stop = try XCTUnwrap(DayPlanStore.shared.plan.next)
        let route = try XCTUnwrap(RoutePlanner(network: network).routes(from: from.id, to: to.id).first)

        TripSession.shared.start(route, planStop: stop.id)
        TripSession.shared.end()
        XCTAssertEqual(DayPlanStore.shared.plan.next?.id, stop.id)

        TripSession.shared.start(route, planStop: stop.id)
        for _ in 0..<(TripSession.shared.guide?.steps.count ?? 0) { TripSession.shared.next() }
        XCTAssertNil(TripSession.shared.guide)
        XCTAssertTrue(DayPlanStore.shared.plan.isFinished)
    }

    /// 날을 나누기 전에 짜 둔 일정은 첫째 날로 남고, 날마다 따로 적힌다.
    func testEachDayKeepsItsOwnPlan() throws {
        let name = "dayplan.days.test"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let old = plan("a", "b")
        defaults.set(try JSONEncoder().encode(old), forKey: "dayplan.v1")

        let store = DayPlanStore(defaults: defaults)
        XCTAssertEqual(store.plan, old)
        store.addDay()
        XCTAssertEqual(store.day, 1)
        XCTAssertTrue(store.plan.stops.isEmpty)
        store.plan.add("c")
        store.arrive(at: old.stops[1].id)

        let again = DayPlanStore(defaults: defaults)
        XCTAssertEqual(again.plan.stops.map(\.place), ["c"])
        again.day = 0
        XCTAssertTrue(again.plan.isFinished, "다른 날을 보고 있어도 안내하던 날에 도착이 적힌다")
        again.removeDay()
        again.removeDay()
        XCTAssertEqual(again.dayCount, 1, "하루는 늘 남는다")
        XCTAssertEqual(again.plan.stops.map(\.place), ["c"])
    }

    /// 무료로는 출발역과 갈 곳 하나까지, Pro 면 끝없이. 팁은 아무것도 열지 않는다.
    @MainActor
    func testOnlyTheThirdStopNeedsPro() {
        let policy = JapanTransitSpec.paywall!.gate
        func allows(_ count: Int, pro: Bool) -> Bool {
            LeeoGate(policy: policy, hasPro: pro, isTrialActive: false)
                .evaluate(ProFeature.dayPlan.rawValue, current: count).isAllowed
        }
        XCTAssertTrue(allows(0, pro: false))
        XCTAssertTrue(allows(1, pro: false))
        XCTAssertFalse(allows(2, pro: false))
        XCTAssertTrue(allows(2, pro: true))
        XCTAssertTrue(allows(20, pro: true))
    }

    func testTipsNeverUnlockPro() {
        let config = JapanTransitSpec.paywall!
        XCTAssertEqual(config.entitlementIDs, Set(ProProduct.all))
        XCTAssertTrue(config.entitlementIDs.isDisjoint(with: config.tipJar?.productIDs ?? []))
    }
}
