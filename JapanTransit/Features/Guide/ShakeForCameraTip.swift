import SwiftUI
import TipKit

/// 숨은 기능 하나를 알려 준다: 타기 전에 폰을 흔들면 카메라가 화면 가득 열린다(→ GuideView 의 onShake).
/// 한 번 흔들어 보면 다시 뜨지 않는다.
struct ShakeForCameraTip: Tip {
    var title: Text { Text("흔들면 카메라가 커져요") }
    var message: Text? { Text("타기 전에 폰을 흔들면 카메라가 화면 가득 열려요. 열차 앞을 더 크게 비출 수 있어요.") }
    var image: Image? { Image(systemName: "iphone.radiowaves.left.and.right") }
}

enum AppTips {
    /// 앱을 열 때 한 번. 스크린샷 · 시험 실행에는 팁이 화면을 가리지 않게 숨긴다.
    static func configure() {
        if Onboarding.isAutomatedRun { Tips.hideAllTipsForTesting() }
        do {
            try Tips.configure()
        } catch {
            Log.data.error("Tips could not be configured: \(error, privacy: .public)")
        }
    }
}
