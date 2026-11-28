import SwiftUI
import WatchKit
import UserNotifications

/// 손목 위 한 화면: 내릴 역까지 남은 역 수 하나. 한 역 남으면 손목이 울린다.
/// 길 안내는 아이폰에서 시작하고, 타는 동안은 손목만 본다. 누를 것은 없다.
@main
struct JapanTransitWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate

    var body: some Scene {
        WindowGroup {
            WatchRideView(link: .shared)
        }
        .backgroundTask(.watchConnectivity) { await WatchRideLink.shared.drain() }
    }
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        // 화면 확인용 시험 열차(-demoRide)에서는 권한 창이 화면을 가리지 않게 묻지 않는다
        if UserDefaults.standard.string(forKey: "demoRide") == nil {
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        Task { @MainActor in WatchRideLink.shared.activate() }
    }

    /// 앱을 보고 있을 때도 알림과 진동은 그대로 온다
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }
}

struct WatchRideView: View {
    @ObservedObject var link: WatchRideLink

    var body: some View {
        NavigationStack {
            if let ride = link.ride {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    if ride.expiresAt > context.date {
                        RideBody(ride: ride, now: context.date)
                    } else {
                        waiting
                    }
                }
            } else {
                waiting
            }
        }
    }

    private var waiting: some View {
        VStack(spacing: 8) {
            Image(systemName: "tram.fill")
                .font(.title)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("아이폰에서 길 안내를 시작하면 남은 역이 여기 떠요")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .navigationTitle("일본길찾기")
    }
}

/// 타는 중: 남은 역 수를 크게, 그 아래 내릴 역과 다음 역.
/// 한 역 남으면 '다음 역에서 내려요' 만 남긴다.
struct RideBody: View {
    let ride: RideSnapshot
    let now: Date

    var body: some View {
        let left = ride.stopsLeft(at: now)
        let color = Color(rideHex: ride.lineColorHex)
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Label(ride.line, systemImage: "tram.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(color)
                if left <= 1 {
                    Text(left == 1 ? "다음 역에서 내려요" : "지금 내려요")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Color(red: 1, green: 0.78, blue: 0.25))
                        .accessibilityAddTraits(.isHeader)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: "\(left)")
                            .font(.system(size: 64, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(color)
                            .contentTransition(.numericText(countsDown: true))
                        Text("정거장")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                alight
                if left >= 2, let next = ride.nextStation(at: now) {
                    HStack(spacing: 4) {
                        Text("다음").foregroundStyle(.secondary)
                        Text(next).fontWeight(.semibold)
                    }
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.snappy, value: left)
        }
        .containerBackground(color.opacity(left <= 1 ? 0.45 : 0.22).gradient, for: .navigation)
    }

    /// 내릴 역: 한국어 읽기 크게, 역 안내판에 적힌 일본어를 아래에
    private var alight: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(ride.transfers ? "내려서 갈아타요" : "내릴 역")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(ride.alightStation)
                .font(.title3.weight(.bold))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text(ride.alightStationJa)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

extension Color {
    init(rideHex hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let v = UInt32(h, radix: 16) ?? 0x888888
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
