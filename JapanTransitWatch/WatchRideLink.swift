import Foundation
import WatchConnectivity
import UserNotifications

/// 아이폰과 잇는다. '지금 열차'를 받아 두고, 한 역 남는 시각에 손목 알림을 건다.
/// 알림은 워치가 스스로 건다: 아이폰이 잠들어도, 아이폰 화면을 보고 있어도 손목이 울린다.
@MainActor
final class WatchRideLink: NSObject, ObservableObject {
    static let shared = WatchRideLink()

    private static let savedKey = "ride"
    private static let alertID = "trip.alight"

    @Published private(set) var ride: RideSnapshot? = {
        RideLink.decode(UserDefaults.standard.data(forKey: savedKey)).flatMap { $0.expiresAt > .now ? $0 : nil }
    }()

    func activate() {
        #if DEBUG
        // 화면 확인용: -demoRide 3 이면 내릴 역까지 3역 남은 열차
        if let i = UserDefaults.standard.string(forKey: "demoRide").flatMap(Int.init) {
            let korean = Bundle.main.preferredLocalizations.first?.hasPrefix("ko") ?? false
            let names = korean
                ? [("신주쿠", "新宿"), ("요요기", "代々木"), ("하라주쿠", "原宿"), ("시부야", "渋谷"), ("에비스", "恵比寿")]
                : [("Shinjuku", "新宿"), ("Yoyogi", "代々木"), ("Harajuku", "原宿"), ("Shibuya", "渋谷"), ("Ebisu", "恵比寿")]
            let now = Date.now
            ride = RideSnapshot(id: "demo", line: korean ? "야마노테선" : "Yamanote Line", lineColorHex: "#9ACD32",
                                stations: names.map(\.0), stationsJa: names.map(\.1),
                                arrivals: names.indices.map { now.addingTimeInterval(Double($0 - (names.count - 1 - i)) * 120) },
                                transfers: false)
            return
        }
        #endif
        guard WCSession.isSupported(), WCSession.default.activationState != .activated else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// 백그라운드로 깨어났을 때 받을 것이 다 들어올 때까지 잠깐 기다린다
    func drain() async {
        activate()
        for _ in 0..<25 where WCSession.default.hasContentPending {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    fileprivate func receive(_ info: [String: Any]) {
        guard let data = info[RideLink.snapshotKey] as? Data else { return }
        // 끝난 열차가 뒤늦게 올 수 있다. 그건 없는 것으로 본다.
        let new = RideLink.decode(data).flatMap { $0.expiresAt > .now ? $0 : nil }
        UserDefaults.standard.set(RideLink.encode(new), forKey: Self.savedKey)
        scheduleAlert(new)
        if new != ride { ride = new }
    }

    /// 한 역 남는 시각에 알림 한 통. 새 장이 오면 시각을 다시 맞추고, 이미 울린 열차는 다시 울리지 않는다.
    private func scheduleAlert(_ ride: RideSnapshot?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.alertID])
        guard let ride, let alertDate = ride.alertDate else { return }
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "alertRide") == ride.id,
           defaults.double(forKey: "alertAt") <= Date.now.timeIntervalSince1970 { return }

        let at = max(alertDate, .now.addingTimeInterval(1))
        defaults.set(ride.id, forKey: "alertRide")
        defaults.set(at.timeIntervalSince1970, forKey: "alertAt")

        let content = UNMutableNotificationContent()
        content.title = String(localized: "다음 역에서 내려요")
        content.body = "\(ride.alightStation) · \(ride.alightStationJa)"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: at.timeIntervalSinceNow, repeats: false)
        center.add(UNNotificationRequest(identifier: Self.alertID, content: content, trigger: trigger))
    }
}

extension WatchRideLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        Task { @MainActor in self.receive(context) }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Task { @MainActor in self.receive(context) }
    }
}
