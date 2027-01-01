import ActivityKit
import CoreLocation
import Foundation
import OSLog
import Observation
import UserNotifications

/// The trip being guided right now: which step, where the train is, the alert
/// before your stop and the lock-screen card. One at a time; it survives the app
/// being closed (the route is saved by id).
@MainActor @Observable
final class TripSession: NSObject {
    static let shared = TripSession()

    private(set) var guide: TripGuide?
    private(set) var stepIndex = 0
    /// Set while riding: where the train was last known to be.
    private(set) var clock: RideClock?
    /// The full-screen guide is up.
    var isShowing = false

    @ObservationIgnored private var activity: Activity<TripActivityAttributes>?
    @ObservationIgnored private let location = CLLocationManager()
    @ObservationIgnored private var started = Date.now
    /// 하루 일정의 한 구간이면 그 도착 줄 (→ DayPlan). 안내를 끝까지 마치면 일정이 다음 곳으로 넘어간다.
    @ObservationIgnored private var planStop: UUID?

    private struct Saved: Codable {
        let routeID: String
        let step: Int
        let clock: RideClock?
        let started: Date
        var planStop: UUID?
    }
    private static let savedKey = TripActivitySettings.savedKey
    private static let alertID = UNUserNotificationCenterBridge.alightID

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyHundredMeters
        location.distanceFilter = 50
        UNUserNotificationCenter.current().delegate = self
        restore()
        // 잠금화면 · 다이내믹 아일랜드에서 '끝내기'를 누르면 앱 안 안내도 끝난다.
        NotificationCenter.default.addObserver(forName: TripActivitySettings.endedNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { TripSession.shared.end() }
        }
    }

    var step: TripGuide.Step? { guide.map { $0.steps[min(stepIndex, $0.steps.count - 1)] } }

    /// The leg the current step is about.
    var leg: TripGuide.Leg? {
        guard let guide, let step else { return nil }
        switch step {
        case .board(let i), .ride(let i): return guide.legs[i]
        case .change(let i): return guide.legs[i + 1]
        case .leave: return guide.legs.last
        }
    }

    // MARK: Moving through the trip

    func start(_ route: Route, planStop: UUID? = nil) {
        end()
        self.planStop = planStop
        guide = TripGuide(route: route)
        stepIndex = 0
        started = .now
        isShowing = true
        enter()
        // 스크린샷용으로 띄운 안내(-openGuide)는 권한 창이 화면을 가리지 않게 묻지 않는다.
        if !ProcessInfo.processInfo.arguments.contains("-openGuide") {
            Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
        }
        if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
    }

    func next() {
        guard let guide else { return }
        if stepIndex + 1 >= guide.steps.count {
            if let planStop { DayPlanStore.shared.plan.arrive(at: planStop) }
            return end()
        }
        stepIndex += 1
        enter()
    }

    func back() {
        guard stepIndex > 0 else { return }
        stepIndex -= 1
        enter()
    }

    /// "지금 여기": the rider says which stop the train is at.
    func setHere(_ stop: Int) {
        guard case .ride = step else { return }
        clock = RideClock(index: stop, at: .now)
        rideChanged()
    }

    func end() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.alertID])
        location.stopUpdatingLocation()
        activity = nil
        Self.endAllActivities()
        guide = nil
        planStop = nil
        clock = nil
        isShowing = false
        UserDefaults.standard.removeObject(forKey: Self.savedKey)
        WatchLink.shared.publish(nil)
    }

    /// A step begins: start the clock when boarding is done, stop it after.
    private func enter() {
        if case .ride = step {
            clock = RideClock(index: 0, at: .now)
            if [.authorizedWhenInUse, .authorizedAlways].contains(location.authorizationStatus) {
                location.startUpdatingLocation()
            }
        } else {
            clock = nil
            location.stopUpdatingLocation()
        }
        rideChanged()
    }

    private func rideChanged() {
        scheduleAlert()
        updateActivity()
        WatchLink.shared.publish(watchRide())
        save()
    }

    // MARK: Apple Watch

    /// The ride the watch counts down on its own: every stop and when the train reaches it.
    private func watchRide() -> RideSnapshot? {
        guard let guide, case .ride(let i) = step, let leg, let clock else { return nil }
        let line = leg.first.line
        return RideSnapshot(
            id: "\(guide.route.id)#\(i)",
            line: line.name,
            lineColorHex: line.color,
            stations: leg.stops.map(\.station.name),
            stationsJa: leg.stops.map(\.station.ja),
            arrivals: leg.stops.indices.map { clock.arrival(at: $0, on: leg) },
            transfers: i < guide.legs.count - 1)
    }

    // MARK: The alert before your stop

    private func scheduleAlert() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.alertID])
        guard case .ride = step, let leg, let clock, let when = clock.warning(on: leg) else { return }
        let stop = leg.alighting.station
        let content = UNMutableNotificationContent()
        content.title = String(localized: "곧 \(stop.name)예요")
        content.body = String(localized: "다음 역 \(stop.ja)에서 내려요. 문 쪽으로 가 있으세요.")
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let seconds = max(when.timeIntervalSinceNow, 1)
        center.add(UNNotificationRequest(identifier: Self.alertID, content: content,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
    }

    // MARK: Lock screen

    /// 이 앱의 잠금화면 카드를 모두 내린다: 지난번에 남은 것까지.
    private static func endAllActivities() {
        let all = Activity<TripActivityAttributes>.activities
        guard !all.isEmpty else { return }
        Task { for a in all { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// 설정에서 잠금화면 · 다이내믹 아일랜드 스위치를 바꿨다.
    func liveActivitySettingChanged() {
        if TripActivitySettings.isEnabled {
            updateActivity()
        } else {
            activity = nil
            Self.endAllActivities()
        }
    }

    private func updateActivity() {
        guard TripActivitySettings.isEnabled else { return }
        guard let guide, let state = activityState() else { return }
        let content = ActivityContent(state: state, staleDate: state.arrival?.addingTimeInterval(15 * 60))
        if let activity {
            Task { await activity.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            let first = guide.route.segments.first?.boarding.name ?? "", last = guide.route.segments.last?.alighting.name ?? ""
            do {
                activity = try Activity.request(attributes: TripActivityAttributes(title: "\(first) → \(last)"), content: content)
            } catch {
                Log.trip.error("Lock screen card could not start: \(error, privacy: .public)")
            }
        }
    }

    /// What the lock screen shows for the current step.
    func activityState() -> TripActivityAttributes.ContentState? {
        guard let guide, let step, let leg else { return nil }
        let line = leg.first.line
        func state(_ stage: TripActivityAttributes.ContentState.Stage, _ title: String, _ sign: String,
                   detail: String? = nil, cars: String? = nil, start: Date? = nil, arrival: Date? = nil) -> TripActivityAttributes.ContentState {
            .init(stage: stage, badge: line.badge, color: line.color, title: title, sign: sign,
                  detail: detail, cars: cars, start: start, arrival: arrival)
        }
        switch step {
        case .board:
            return state(.board, String(localized: "\(line.name) 타는 곳으로"), leg.first.headingSign,
                         detail: String(localized: "\(leg.alighting.station.name)까지 \(leg.stops.count - 1)정거장"), cars: leg.cars?.stayOn.cars)
        case .ride:
            let clock = clock ?? RideClock(index: 0, at: .now)
            return state(.ride, String(localized: "\(leg.alighting.station.name)에서 내려요"), leg.alighting.station.ja,
                         detail: "\(line.name) · \(leg.first.headingSign)", cars: leg.cars?.stayOn.cars,
                         start: clock.at, arrival: clock.arrival(at: leg.stops.count - 1, on: leg))
        case .change(let i):
            let from = guide.legs[i].alighting.station
            return state(.change, String(localized: "\(from.name)에서 갈아타요"), "\(line.nameJa) のりかえ", detail: "\(line.name) · \(leg.first.headingSign)")
        case .leave:
            let station = leg.alighting.station
            return state(.leave, String(localized: "도착했어요"), station.ja, detail: String(localized: "\(station.name) · 출구를 확인하세요"))
        }
    }

    // MARK: Saving

    private func save() {
        guard let guide else { return }
        let saved = Saved(routeID: guide.route.id, step: stepIndex, clock: clock, started: started, planStop: planStop)
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: Self.savedKey)
    }

    /// Picks up a trip from the last few hours and shows it again.
    private func restore() {
        if AppLaunch.isSafeMode {
            // 이 안내를 되살리다 연달아 죽었다: 이번에는 버리고 빈 길찾기로 연다
            Log.trip.error("Safe mode: dropping the saved trip instead of restoring it")
            UserDefaults.standard.removeObject(forKey: Self.savedKey)
            Self.endAllActivities()
            return
        }
        guard let data = UserDefaults.standard.data(forKey: Self.savedKey),
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              Date.now.timeIntervalSince(saved.started) < 6 * 3600,
              let route = Route(id: saved.routeID) else {
            UserDefaults.standard.removeObject(forKey: Self.savedKey)
            // 이어 볼 안내가 없는데 카드만 남아 있으면 내린다 (끌 길이 없어진다).
            Self.endAllActivities()
            return
        }
        guide = TripGuide(route: route)
        stepIndex = max(0, min(saved.step, (guide?.steps.count ?? 1) - 1))
        // The clock indexes this leg's stops; a save from an older build may not fit (leg.stops[index] would trap).
        if case .ride = step, let leg, let savedClock = saved.clock, leg.stops.indices.contains(savedClock.index) {
            clock = savedClock
        }
        started = saved.started
        planStop = saved.planStop
        isShowing = true
        if TripActivitySettings.isEnabled {
            activity = Activity<TripActivityAttributes>.activities.first
        } else {
            Self.endAllActivities()
        }
        WatchLink.shared.publish(watchRide())
    }
}

// MARK: - Location: snap the clock to the station you're at

extension TripSession: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last, fix.horizontalAccuracy >= 0, fix.horizontalAccuracy < 200 else { return }
        Task { @MainActor in
            guard case .ride = self.step, let leg = self.leg, let clock = self.clock,
                  let better = clock.corrected(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude, on: leg)
            else { return }
            self.clock = better
            self.rideChanged()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: - Show the alert even with the app open

extension TripSession: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// `@MainActor` 가 없으면 끝났다는 답이 메인 밖에서 나가 UIKit 이 앱을 멈춘다(알림을 누르면 꺼짐).
    @MainActor
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { TripSession.shared.isShowing = TripSession.shared.guide != nil }
    }
}
