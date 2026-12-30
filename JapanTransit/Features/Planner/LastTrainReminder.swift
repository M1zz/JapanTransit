import SwiftUI
import UserNotifications
import LeeoKit

/// 막차 전 알림: 일본 밤 10시 30분에 "돌아갈 열차를 확인하세요" 를 한 번 보낸다.
/// 앱은 막차 시각을 모르므로(→ LastTrain) 시각을 말하지 않고, 전광판을 볼 때라고만 알린다.
enum LastTrainReminder {
    static let id = "lasttrain"

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        return c
    }

    /// 다음 밤 10시 30분(일본). 이미 지났으면 내일.
    static func fireDate(after now: Date = .now) -> Date? {
        calendar.nextDate(after: now, matching: DateComponents(hour: 22, minute: 30), matchingPolicy: .nextTime)
    }

    /// 켜면 true. 알림이 꺼져 있으면 false.
    static func schedule(to destination: String) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true, let date = fireDate() else { return false }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "막차 시간이 가까워요")
        content.body = String(localized: "\(destination)(으)로 돌아가는 열차를 전광판에서 확인하세요. 最終이 붙은 열차가 마지막이에요.")
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        var when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        when.timeZone = calendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
        return (try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))) != nil
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }

    static func isScheduled() async -> Bool {
        await UNUserNotificationCenter.current().pendingNotificationRequests().contains { $0.identifier == id }
    }
}

/// 경로 화면의 한 줄. 밤 11시가 지나면 대신 `LastTrainNotice` 가 선다.
struct LastTrainReminderRow: View {
    let destination: String
    @State private var isOn = false
    @State private var isDenied = false
    /// 알림이 꺼져 있어 켜지 못한 횟수 — 그때마다 카드를 살짝 흔든다.
    @State private var denials = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { isOn }, set: change)) {
                Label("막차 전에 알림", systemImage: "moon.stars.fill")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Theme.ink)
            }
            .tint(Theme.indigo)
            Text(isDenied ? "알림이 꺼져 있어요. 설정에서 켜 주세요" : "밤 10시 30분에 한 번 알려 드려요")
                .font(.caption)
                .foregroundStyle(Theme.inkSoft)
        }
        .card(padding: 16)
        .leeoShake(trigger: denials)
        .task { isOn = await LastTrainReminder.isScheduled() }
    }

    private func change(_ on: Bool) {
        isOn = on
        guard on else { return LastTrainReminder.cancel() }
        Task {
            let scheduled = await LastTrainReminder.schedule(to: destination)
            isOn = scheduled
            isDenied = !scheduled
            if !scheduled { denials += 1 }
        }
    }
}
