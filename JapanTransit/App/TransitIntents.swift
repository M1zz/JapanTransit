//
//  TransitIntents.swift
//  JapanTransit
//
//  Siri · 단축어로 길찾기를 시작한다.
//
//  - "일본길찾기로 시부야 가는 법": 지금 있는 곳에서 가장 가까운 역을 출발지로, 말한 역을 도착지로
//    길찾기 화면을 연다. 위치를 모르면 도착지만 채운다.
//  - "일본길찾기 가까운 역": 가장 가까운 역과 거리를 알려 준다.
//  - "일본길찾기 시부야까지 몇 분": 앱을 열지 않고 가까운 역에서 걸리는 시간 · 갈아타기를 말한다.
//    이 앱에는 열차 시간표 · 실시간 도착이 없어 "다음 열차 몇 분 뒤" 는 지어내지 않는다.
//  - "일본길찾기 시부야에서 내릴 때 알려 줘": 열차 안에서 말하면 앱을 열지 않고 안내를 시작한다
//    — 앱의 [안내 시작] 후 [탔어요] 와 같다(내리기 전 알림 · 잠금 화면 카드 · 워치).
//
//  역은 한국어 · 일본어 · 영어 · 역 번호(M08) 어느 것으로 말해도 찾는다(`RailNetwork.search`).
//

import AppIntents
import CoreLocation
import Foundation
import UserNotifications

// MARK: - 앱 화면으로 넘기는 요청

@MainActor @Observable
final class TransitRouter {
    static let shared = TransitRouter()
    /// 늘어날 때마다 첫 화면이 길찾기 탭으로 간다.
    var showPlannerRequest = 0
    /// 첫 실행 안내 끝의 "도착역 고르기": 길찾기 화면이 뜨면 도착역 고르기를 연다.
    var pendingArrivalPick = false
}

// MARK: - 역

struct StationEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "역")
    static let defaultQuery = StationQuery()

    /// `RailNetwork.key` (지역/일본어 이름). 길찾기 화면이 저장하는 값과 같다.
    let id: String
    let name: String
    let ja: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(ja)")
    }

    init(_ place: Place) {
        id = place.id
        name = place.name
        ja = place.ja
    }
}

struct StationQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        identifiers.compactMap { RailNetwork.shared.place($0) }.map(StationEntity.init)
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        RailNetwork.shared.search(string).prefix(20).map(StationEntity.init)
    }

    /// 마지막으로 길을 찾은 두 역.
    func suggestedEntities() async throws -> [StationEntity] {
        ["planner.to", "planner.from"]
            .compactMap { UserDefaults.standard.string(forKey: $0) }
            .compactMap { RailNetwork.shared.place($0) }
            .map(StationEntity.init)
    }
}

// MARK: - 인텐트

/// 그 역까지 가는 길을 연다.
struct RouteToStationIntent: AppIntent {
    static let title: LocalizedStringResource = "역까지 길찾기"
    static let description = IntentDescription("지금 있는 곳에서 가장 가까운 역부터 고른 역까지 가는 길을 엽니다.")
    static let openAppWhenRun = true

    @Parameter(title: "도착역", description: "가려는 역. 한국어 · 일본어 · 영어 이름이나 역 번호(M08)로 찾아요.", requestValueDialog: "어느 역으로 갈까요?")
    var station: StationEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults.standard
        defaults.set(station.id, forKey: "planner.to")
        // 위치 권한은 앱의 "가까운 역" 단추가 받아 둔다. 마지막으로 안 위치를 쓰고 새로 묻지 않는다.
        if let here = CLLocationManager().location,
           let nearest = RailNetwork.shared.nearest(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude).first,
           nearest.place.id != station.id {
            defaults.set(nearest.place.id, forKey: "planner.from")
        }
        TransitRouter.shared.showPlannerRequest &+= 1
        return .result()
    }
}

/// 가장 가까운 역과 거리.
struct NearestStationIntent: AppIntent {
    static let title: LocalizedStringResource = "가까운 역"
    static let description = IntentDescription("지금 있는 곳에서 가장 가까운 역을 알려 줍니다.")

    func perform() async throws -> some IntentResult & ReturnsValue<StationEntity?> & ProvidesDialog {
        guard let here = CLLocationManager().location else {
            return .result(value: nil, dialog: "지금 위치를 몰라요. 앱에서 ‘가까운 역’을 한 번 눌러 위치를 허용해 주세요.")
        }
        guard let nearest = RailNetwork.shared.nearest(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude).first else {
            return .result(value: nil, dialog: "1.5km 안에 아는 역이 없어요.")
        }
        let meters = Int(nearest.meters.rounded())
        return .result(
            value: StationEntity(nearest.place),
            dialog: "가장 가까운 역은 \(nearest.place.name)(\(nearest.place.ja))역이에요. \(meters)m 떨어져 있어요."
        )
    }
}

// MARK: - 걸리는 시간 · 내릴 때 알림

/// Siri 가 읽어 주는 실패 이유
enum TransitIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noOrigin, sameStation, noRoute

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noOrigin: return "지금 위치를 몰라요. 앱에서 ‘가까운 역’을 한 번 눌러 위치를 허용해 주세요."
        case .sameStation: return "이미 그 역에 있어요."
        case .noRoute: return "그 역까지 가는 열차 길을 찾지 못했어요."
        }
    }
}

enum TransitSiri {
    /// 출발역: 말한 역 → 지금 위치에서 가장 가까운 역
    static func origin(_ spoken: StationEntity?) -> Place? {
        if let spoken { return RailNetwork.shared.place(spoken.id) }
        guard let here = CLLocationManager().location else { return nil }
        return RailNetwork.shared.nearest(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude).first?.place
    }

    /// 길찾기 화면이 맨 위에 두는 경로 (가장 빠른 것)
    static func route(from: StationEntity?, to station: StationEntity) throws -> (Place, Route) {
        guard let origin = origin(from) else { throw TransitIntentError.noOrigin }
        guard origin.id != station.id else { throw TransitIntentError.sameStation }
        guard let route = RoutePlanner(network: .shared).routes(from: origin.id, to: station.id).first else {
            throw TransitIntentError.noRoute
        }
        return (origin, route)
    }
}

/// "시부야까지 몇 분 걸려?" — 앱을 열지 않고 걸리는 시간(분)을 돌려준다.
struct TravelTimeIntent: AppIntent {
    static let title: LocalizedStringResource = "역까지 걸리는 시간"
    static let description = IntentDescription("가까운 역에서 고른 역까지 열차로 몇 분 걸리는지, 몇 번 갈아타는지 알려 줍니다. 열차 시간표는 보지 않는 대략의 시간이에요.")

    @Parameter(title: "도착역", description: "가려는 역. 한국어 · 일본어 · 영어 이름이나 역 번호(M08)로 찾아요.", requestValueDialog: "어느 역으로 갈까요?")
    var station: StationEntity

    @Parameter(title: "출발역", description: "비우면 지금 있는 곳에서 가장 가까운 역에서 출발해요.")
    var from: StationEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$station)까지 걸리는 시간") {
            \.$from
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let (origin, route) = try TransitSiri.route(from: from, to: station)
        let minutes = route.estimatedMinutes
        let dialog: IntentDialog = route.transferCount == 0
            ? "\(origin.name)역에서 \(station.name)까지 갈아타지 않고 약 \(minutes)분이에요."
            : "\(origin.name)역에서 \(station.name)까지 \(route.transferCount)번 갈아타고 약 \(minutes)분이에요."
        return .result(value: minutes, dialog: dialog)
    }
}

/// "시부야에서 내릴 때 알려 줘" — 열차 안에서 말한다. 가장 가까운 역에서 지금 막 탄 것으로 안내를 시작해
/// 내리기 전 알림 · 잠금 화면 카드를 켠다. 위치가 잡히면 안내가 스스로 바로잡는다.
struct AlightAlertIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "내릴 때 알려 줘"
    static let description = IntentDescription("열차에 탄 뒤 말하세요. 내릴 역 바로 전에 알려 주고, 잠금 화면에 남은 역을 보여 줘요.")

    @Parameter(title: "내릴 역", description: "가려는 역. 한국어 · 일본어 · 영어 이름이나 역 번호(M08)로 찾아요.", requestValueDialog: "어느 역에서 내리세요?")
    var station: StationEntity

    @Parameter(title: "탄 역", description: "비우면 지금 있는 곳에서 가장 가까운 역에서 탄 것으로 해요.")
    var from: StationEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$station)에서 내릴 때 알려 줘") {
            \.$from
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, route) = try TransitSiri.route(from: from, to: station)
        let trip = TripSession.shared
        trip.start(route)
        trip.next()   // 승강장 찾기 → 열차 안: 앱의 [탔어요] 와 같다
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else {
            return .result(dialog: "안내를 시작했어요. 알림이 꺼져 있어 잠금 화면에만 보여요. 설정에서 알림을 켜 주세요.")
        }
        return .result(dialog: "\(station.name) 전에 알려 드릴게요.")
    }
}

// MARK: - Siri 문구

struct JapanTransitShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RouteToStationIntent(),
            phrases: [
                "Get directions to \(\.$station) with \(.applicationName)",
                "Route to a station with \(.applicationName)"
            ],
            shortTitle: "Route to Station",
            systemImageName: "point.topleft.down.to.point.bottomright.curvepath"
        )
        AppShortcut(
            intent: TravelTimeIntent(),
            phrases: [
                "How long to \(\.$station) with \(.applicationName)",
                "Travel time with \(.applicationName)"
            ],
            shortTitle: "Travel Time",
            systemImageName: "clock"
        )
        AppShortcut(
            intent: AlightAlertIntent(),
            phrases: [
                "Alert me at \(\.$station) with \(.applicationName)",
                "Tell me when to get off with \(.applicationName)"
            ],
            shortTitle: "Alert Me to Get Off",
            systemImageName: "bell.badge"
        )
        AppShortcut(
            intent: NearestStationIntent(),
            phrases: [
                "Nearest station with \(.applicationName)",
                "\(.applicationName) nearest station"
            ],
            shortTitle: "Nearest Station",
            systemImageName: "location.circle"
        )
    }
}
