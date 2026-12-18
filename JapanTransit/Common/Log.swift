import OSLog

/// 콘솔 앱에서 `com.leeo.japantransit` 로 걸러 본다.
/// 조용히 버려지던 실패(노선 파일을 못 읽음, 잠금화면 카드를 못 띄움)를 남기고,
/// 무거운 구간(노선 59개 읽기, 길 찾기)은 Instruments 의 Points of Interest 에 구간으로 찍는다.
enum Log {
    private static let subsystem = "com.leeo.japantransit"

    static let data = Logger(subsystem: subsystem, category: "data")
    static let trip = Logger(subsystem: subsystem, category: "trip")
    static let watch = Logger(subsystem: subsystem, category: "watch")

    static let signposter = OSSignposter(subsystem: subsystem, category: .pointsOfInterest)
}
