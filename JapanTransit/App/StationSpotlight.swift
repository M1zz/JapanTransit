import AppIntents
import CoreSpotlight

/// 아이폰 검색에 역을 싣는다(iOS 18+). "신주쿠" · "新宿" · "Shinjuku" · "M08" 로 찾아 누르면 그 역까지 길찾기가 열린다.
@available(iOS 18, *)
extension StationEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        guard let place = RailNetwork.shared.place(id) else { return set }
        set.keywords = [place.ko, place.ja, place.en, place.kana] + place.codes
        return set
    }
}

@available(iOS 18, *)
struct OpenStationIntent: OpenIntent {
    static let title: LocalizedStringResource = "역까지 길찾기"
    static let isDiscoverable = false

    @Parameter(title: "도착역")
    var target: StationEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        let route = RouteToStationIntent()
        route.station = target
        _ = try await route.perform()
        return .result()
    }
}

enum StationSpotlight {
    private static let key = "spotlight.stations"

    /// 역 목록이나 앱 언어가 바뀌었을 때만 다시 싣는다.
    static func refresh(defaults: UserDefaults = .standard) async {
        guard #available(iOS 18, *) else { return }
        let places = RailNetwork.shared.places
        let stamp = "\(Bundle.main.infoDictionary?["CFBundleVersion"] ?? "")-\(places.count)-\(AppLanguage.isKorean)"
        guard defaults.string(forKey: key) != stamp else { return }
        do {
            try await CSSearchableIndex.default().indexAppEntities(places.map(StationEntity.init))
            defaults.set(stamp, forKey: key)
        } catch {}   // 다음에 열 때 다시 싣는다
    }
}
