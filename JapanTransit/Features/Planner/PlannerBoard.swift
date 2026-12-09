import SwiftUI

// 새 짜임(`NewDesign`)의 길찾기 첫 화면 조각. 역의 발차 안내판처럼:
// 줄마다 노선 색 띠가 왼쪽 끝에 서고, 큰 숫자(분) 하나와 탈 노선만 남긴다.

/// 출발 · 도착 한 줄. 누르면 역을 고른다. 경로가 서면 탈(내릴) 노선 이름이 머리에 붙는다.
struct PlannerStationRow: View {
    let eyebrow: String
    let placeholder: String
    let place: Place?
    /// 이 역에서 탈(내릴) 노선
    let line: RailLine?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(line.map { "\(eyebrow) · \($0.name)" } ?? eyebrow)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.inkSoft)
                    .lineLimit(1)
                if let place {
                    StationName(name: place.name, ja: place.ja, en: place.en, marks: place.marks, large: true, highlight: line?.id)
                } else {
                    // 남색 = 누를 수 있는 것
                    Text(placeholder)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.indigo)
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(place.map { "\(eyebrow): \($0.name)" } ?? placeholder)
    }
}

/// 경로 한 줄: 왼쪽 끝에 탈 노선 색 띠(열차마다 한 토막), 큰 시간, 탈 노선, 요약 한 줄.
struct RouteBoardRow: View {
    let route: Route
    let label: String

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 2) {
                ForEach(route.segments) { $0.line.swiftColor }
            }
            .frame(width: 8)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(route.estimatedMinutes)")
                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .monospacedDigit()
                    Text("분").font(.headline)
                    Spacer()
                    Text(label)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.inkSoft)
                }
                .foregroundStyle(Theme.ink)
                FlowRow(spacing: 10) {
                    ForEach(route.segments) { LineChip(line: $0.line) }
                }
                Text(route.summaryLine)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSoft)
            }
            .padding(.vertical, 12)
        }
        .accessibilityElement(children: .combine)
    }
}

extension Route {
    /// "8정거장 · 환승 1번 · 직통으로 그대로 가요": 경로 목록의 요약 한 줄.
    var summaryLine: String {
        var parts = [String(localized: "\(stopCount)정거장")]
        parts.append(transferCount == 0 ? String(localized: "갈아타지 않아요") : String(localized: "환승 \(transferCount)번"))
        if throughCount > 0 { parts.append(String(localized: "직통으로 그대로 가요")) }
        if faresAddedOnTrain { parts.append(String(localized: "요금은 두 회사 합산")) }
        else if operatorChanges > 0 { parts.append(String(localized: "회사가 바뀌어 요금이 따로")) }
        return parts.joined(separator: " · ")
    }
}
