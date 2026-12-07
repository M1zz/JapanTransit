import Foundation
import LeeoKit

/// 새 화면 짜임 스위치. 설정 ▸ 앞으로 만들 기능 ▸ 새 디자인 미리 써 보기 (기본 꺼짐).
/// 시험 · 스크린샷은 실행 인자 `-leeo.preview.design.new YES`.
/// 모두에게 낼 때 이 스위치와 꺼졌을 때의 가지(옛 짜임)를 지운다.
enum NewDesign {
    static let key = LeeoPreview.key("design.new")
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
}
