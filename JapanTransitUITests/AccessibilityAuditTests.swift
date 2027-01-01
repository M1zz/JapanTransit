//
//  AccessibilityAuditTests.swift
//  접근성 자동 점검: 앱을 켜고(첫 실행 안내는 건너뛴다) 주 화면마다 시스템 점검을 돈다.
//  걸린 것은 앱을 고친다. 거르는 것은 시스템이 그린 요소뿐이다(아래 isSystemDrawn).
//

import XCTest

final class AccessibilityAuditTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        // 언어를 정해 둔다: 시뮬레이터에 남은 언어(스크린샷을 찍고 난 프랑스어 등)를 따르면 이름으로 찾는 단추가 없다
        app.launchArguments = ["-skipOnboarding", "-systemTextSize", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        XCUIDevice.shared.appearance = .light
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
    }

    /// 길찾기 첫 화면: 출발 · 도착 고르기, 바꾸기, 설정
    func testPlannerScreen() throws {
        app.launch()
        XCTAssertTrue(waitForTabBar())
        try app.performAccessibilityAudit(for: .all) { Self.isSystemDrawn($0) }
    }

    /// 노선 탭: 도시별 노선 목록. 반투명 탭 막대가 덮은 줄은 대비로 걸리므로, 막대를 숨기고 목록의 모든 줄을 점검한다.
    func testLinesScreen() throws {
        app.launchArguments += ["-linesTab", "-hideTabBar"]
        app.launch()
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 10))
        try app.performAccessibilityAudit(for: .all) { Self.isSystemDrawn($0) }
    }

    /// 역 고르기: 검색창과 노선 → 역 목록
    func testStationPicker() throws {
        app.launchArguments += ["-openPicker"]
        app.launch()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
        try app.performAccessibilityAudit(for: .all) { Self.isSystemDrawn($0) }
    }

    // 같은 화면을 다크 모드로
    func testPlannerScreenDark() throws {
        XCUIDevice.shared.appearance = .dark
        try testPlannerScreen()
    }

    // 노선 목록의 다크는 여기서 돌지 않는다: 어두운 유리 탭 막대가 덮은 줄이 대비로 걸린다.
    // 글자 색 자체는 ThemeContrastTests(단위 시험)가 라이트 · 다크 모두 본다.

    func testStationPickerDark() throws {
        XCUIDevice.shared.appearance = .dark
        try testStationPicker()
    }

    /// 탭 막대가 설 때까지 기다린다. 아이폰 듀오를 펴면 시스템 탭 막대 대신 앱의 막대(FoldTabBar)가 서므로,
    /// 막대의 종류가 아니라 칸 이름으로 찾는다.
    private func waitForTabBar() -> Bool {
        let names = ["길찾기", "노선", "Routes", "Lines"]
        return app.buttons.matching(NSPredicate(format: "label IN %@", names)).element(boundBy: 1)
            .waitForExistence(timeout: 10)
    }

    /// 시스템이 그린 것(탭 막대 · 검색창 · 세그먼트 같은 UIKit 표준 요소)은 앱이 고칠 수 없다.
    private static func isSystemDrawn(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        guard let element = issue.element else { return false }
        switch element.elementType {
        case .tabBar, .searchField, .segmentedControl, .navigationBar: return true
        default: return false
        }
    }
}
