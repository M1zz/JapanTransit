//
//  PreflightTests.swift
//  출시 전 자동 점검: LeeoKit 계약(정책 주소 · 피드백 컨테이너 · 분석 · 번역 서식)이 내보낼 수 있는 상태인지.
//

import XCTest
import LeeoKit
@testable import JapanTransit

final class PreflightTests: XCTestCase {
    func testSpecIsReleasable() {
        let issues = LeeoPreflight.audit(JapanTransitSpec.self)
        XCTAssertTrue(issues.isReleasable,
                      issues.errors.map { "\($0.code): \($0.message)" }.joined(separator: "\n"))
    }
}
