import Foundation
import Observation

/// 하루 일정: 갈 곳을 차례로 적어 두면 한 구간씩 길 안내로 잇는다.
/// 출발역과 갈 곳 하나까지는 무료, 그 뒤로 이어 넣는 것은 Pro 다 (→ Pro).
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

/// 기기에 남는 일정. 날마다 하나씩이고, 화면과 안내는 고른 날(`plan`)만 본다.
@MainActor @Observable
final class DayPlanStore {
    static let shared = DayPlanStore()
    /// 날을 나누기 전에 쓰던 자리. 그 일정은 첫째 날이 된다.
    private static let singleKey = "dayplan.v1"
    private static let key = "dayplan.days.v1"

    private struct Saved: Codable, Equatable {
        var days = [DayPlan()]
        var selected = 0
    }

    private var saved: Saved {
        didSet {
            guard saved != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(saved), forKey: Self.key)
        }
    }
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func read<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
        var start = read(Saved.self, Self.key) ?? Saved(days: [read(DayPlan.self, Self.singleKey) ?? DayPlan()])
        if !start.days.indices.contains(start.selected) { start = Saved(days: start.days.isEmpty ? [DayPlan()] : start.days) }
        saved = start
    }

    var plan: DayPlan {
        get { saved.days[saved.selected] }
        set { saved.days[saved.selected] = newValue }
    }

    var dayCount: Int { saved.days.count }
    /// 고른 날. 0 이 첫째 날이다.
    var day: Int {
        get { saved.selected }
        set { if saved.days.indices.contains(newValue) { saved.selected = newValue } }
    }

    /// 맨 뒤에 하루를 더하고 그날을 고른다.
    func addDay() {
        saved = Saved(days: saved.days + [DayPlan()], selected: saved.days.count)
    }

    /// 고른 날을 지우고 그 앞날을 고른다. 하루는 늘 남는다.
    func removeDay() {
        guard dayCount > 1 else { return }
        var next = saved
        next.days.remove(at: next.selected)
        next.selected = max(0, next.selected - 1)
        saved = next
    }

    /// 안내하는 사이 다른 날을 골라도 그 줄이 있는 날에 도착을 적는다.
    func arrive(at stop: UUID) {
        for i in saved.days.indices { saved.days[i].arrive(at: stop) }
    }
}
