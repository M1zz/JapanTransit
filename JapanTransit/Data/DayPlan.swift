import Foundation
import LeeoKit
import Observation

/// 하루 일정: 갈 곳을 차례로 적어 두면 한 구간씩 길 안내로 잇는다.
/// 미리 써 보기 동안은 누구나 쓴다(설정 ▸ 앞으로 만들 기능). 정식으로 낼 때 Pro 에 둔다.
struct DayPlan: Codable, Equatable {
    struct Stop: Codable, Equatable, Identifiable {
        let id: UUID
        /// `Place.id`. 숙소처럼 같은 곳을 두 번 넣을 수 있어 줄마다 `id` 를 따로 둔다.
        let place: String

        init(place: String) {
            id = UUID()
            self.place = place
        }
    }

    static let previewKey = LeeoPreview.key("dayplan")

    private(set) var stops: [Stop] = []
    /// 지금 있는 줄. 없으면(아직 안 떠났으면) 첫 줄이다.
    private(set) var here: UUID?

    var hereIndex: Int { stops.firstIndex { $0.id == here } ?? 0 }
    /// 다음에 갈 곳. 다 돌았거나 갈 곳이 아직 없으면 nil.
    var next: Stop? { stops.indices.contains(hereIndex + 1) ? stops[hereIndex + 1] : nil }
    /// 갈 곳을 다 돌았다.
    var isFinished: Bool { stops.count > 1 && next == nil }

    /// 같은 곳을 바로 이어 넣으면 갈 길이 없으므로 받지 않는다.
    mutating func add(_ place: String) {
        guard stops.last?.place != place else { return }
        stops.append(Stop(place: place))
    }

    mutating func remove(at offsets: IndexSet) {
        // 지금 있는 줄을 지우면 그 앞 줄에 있는 것으로 친다. 지나온 곳이 되살아나지 않게.
        if offsets.contains(hereIndex) {
            here = stops[..<hereIndex].enumerated().last { !offsets.contains($0.offset) }?.element.id
        }
        for i in offsets.sorted(by: >) { stops.remove(at: i) }
    }

    mutating func move(from source: IndexSet, to destination: Int) {
        // 떠나기 전이면 '지금 있는 곳' 은 줄이 아니라 맨 위 자리다
        if here == nil, hereIndex == 0 {
            reorder(from: source, to: destination)
        } else {
            let current = stops[hereIndex].id
            reorder(from: source, to: destination)
            here = current
        }
    }

    private mutating func reorder(from source: IndexSet, to destination: Int) {
        let moving = source.map { stops[$0] }
        let at = destination - source.count(in: 0..<destination)
        for i in source.sorted(by: >) { stops.remove(at: i) }
        stops.insert(contentsOf: moving, at: at)
    }

    /// 그 줄에 도착했다. 안내하는 사이 지운 줄이면 아무 일도 없다.
    mutating func arrive(at id: UUID) {
        guard stops.contains(where: { $0.id == id }) else { return }
        here = id
    }
}

/// 기기에 남는 하루 일정 하나.
@MainActor @Observable
final class DayPlanStore {
    static let shared = DayPlanStore()
    private static let key = "dayplan.v1"

    var plan: DayPlan {
        didSet {
            guard plan != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(plan), forKey: Self.key)
        }
    }
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        plan = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(DayPlan.self, from: $0) } ?? DayPlan()
    }
}
