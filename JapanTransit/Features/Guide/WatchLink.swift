import Foundation
import OSLog
import WatchConnectivity

/// 애플 워치로 '지금 타고 있는 열차' 한 장을 보낸다.
/// 탈 때, 역이 바로잡힐 때, 내릴 때 보낸다. 워치는 받은 장으로 혼자 세고 혼자 울린다.
@MainActor
final class WatchLink: NSObject {
    static let shared = WatchLink()

    /// 바깥 nil = 아직 안 보냄, 안쪽 nil = '안 타는 중'을 보냄
    private var lastSent: RideSnapshot??
    /// 보내려던 마지막 장. 연결이 늦게 열리거나 워치가 바뀌면 다시 보낸다.
    private var latest: RideSnapshot?

    func activate() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func publish(_ ride: RideSnapshot?) {
        latest = ride
        if let last = lastSent, last == ride { return }
        guard WCSession.isSupported() else { return }
        let wc = WCSession.default
        guard wc.activationState == .activated, wc.isPaired, wc.isWatchAppInstalled else { return }
        lastSent = .some(ride)
        do {
            try wc.updateApplicationContext([RideLink.snapshotKey: RideLink.encode(ride)])
        } catch {
            Log.watch.error("Ride could not be sent to the watch: \(error, privacy: .public)")
        }
    }

    private func resend() {
        lastSent = nil
        publish(latest)
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.resend() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.resend() }
    }
}
