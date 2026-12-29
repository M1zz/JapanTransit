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

/// 경로 한 줄: 왼쪽 끝에 탈 노선 색 띠(열차마다 한 토막), 환승과 요금, 탈 노선, 갈아타는 곳.
struct RouteBoardRow: View {
    let route: Route
    let label: String
    var tradeoff: Tradeoff? = nil

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 2) {
                ForEach(route.segments) { $0.line.swiftColor }
            }
            .frame(width: 8)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                RouteHeadline(route: route) {
                    Text(label)
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.inkSoft)
                }
                .foregroundStyle(Theme.ink)
                FlowRow(spacing: 10) {
                    ForEach(route.segments) { LineChip(line: $0.line) }
                }
                if let tradeoff { TradeoffNote(tradeoff: tradeoff) }
                RouteSteps(route: route)
            }
            .padding(.vertical, 12)
        }
        .accessibilityElement(children: .combine)
    }
}

/// 확실히 아는 것부터 크게: 갈아타는지, 얼마인지. 시간은 어림이라 아래에 작게 둔다.
struct RouteHeadline<Tag: View>: View {
    let route: Route
    @ViewBuilder let tag: Tag

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(route.transferCount == 0 ? "갈아타지 않아요" : "환승 \(route.transferCount)번")
                    .font(.title2.weight(.heavy))
                Spacer()
                tag
            }
            if let fare = route.fare { FareLine(fare: fare) }
        }
    }
}

/// 표와 교통카드 값을 심볼로 가른다. 큰 숫자는 설정에서 고른 기본 요금 하나뿐이고, 다른 값은 옆에서 조용히 거든다.
struct FareLine: View {
    let fare: Fare
    @AppStorage(FareBasis.key) private var basis = FareBasis.ticket

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            price(basis)
                .font(.title2.weight(.heavy))
                .foregroundStyle(Theme.ink)
            price(basis.other)
                .font(.body)
                .foregroundStyle(Theme.inkSoft)
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(basis == .ticket ? Text("표 \(fare.ticket)엔, 교통카드 \(fare.ic)엔") : Text("교통카드 \(fare.ic)엔, 표 \(fare.ticket)엔"))
    }

    private func price(_ basis: FareBasis) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: basis.symbol).imageScale(.small)
            Text("\(fare.yen(basis))엔")
        }
    }
}

/// 돈을 더 낼 만한지 한 줄. 얻는 것이 없으면 느낌표로 눈에 띄게.
struct TradeoffNote: View {
    let tradeoff: Tradeoff

    var body: some View {
        Label(tradeoff.text, systemImage: tradeoff.isWorthConsidering ? "arrow.left.arrow.right.circle" : "exclamationmark.circle.fill")
            .font(.body.weight(tradeoff.isWorthConsidering ? .regular : .bold))
            .foregroundStyle(Theme.ink)
    }
}

/// 어디서 무엇으로 갈아타는지 한 줄씩, 그 아래 요약.
struct RouteSteps: View {
    let route: Route

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(route.transferSteps, id: \.self) { step in
                Label(step, systemImage: "arrow.triangle.swap")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
            }
            Text(route.summaryLine)
                .font(.body)
                .foregroundStyle(Theme.inkSoft)
        }
    }
}

extension Route {
    /// "오테마치에서 한조몬선으로 갈아타요": 정말 내려서 갈아타는 곳만. 직통은 빼 둔다.
    var transferSteps: [String] {
        zip(segments, segments.dropFirst())
            .filter { !staysOnTrain(between: $0, and: $1) }
            .map { String(localized: "\($0.alighting.name)에서 \(Josa.ro($1.line.name)) 갈아타요") }
    }

    /// "약 32분 · 8정거장 · 직통으로 그대로 가요": 경로 목록의 요약 한 줄.
    var summaryLine: String {
        var parts = [String(localized: "약 \(estimatedMinutes)분"), String(localized: "\(stopCount)정거장")]
        if throughCount > 0 { parts.append(String(localized: "직통으로 그대로 가요")) }
        // 금액이 보이면 요금이 어떻게 붙는지는 말하지 않는다
        if fare != nil { return parts.joined(separator: " · ") }
        if faresAddedOnTrain { parts.append(String(localized: "요금은 두 회사 합산")) }
        else if operatorChanges > 0 { parts.append(String(localized: "회사가 바뀌어 요금이 따로")) }
        return parts.joined(separator: " · ")
    }
}
