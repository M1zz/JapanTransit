import SwiftUI

// MARK: - Concept: 표지판 그대로
//
// 이 앱이 하는 일은 "역에서 볼 표지판을 미리 보여 주는 것"이다. 그래서 화면도 일본 역의
// 표지판 언어로 그린다: 역 번호 마크(노선색 테두리 사각형), 역명판(駅名標), 남색 방면 표지판,
// 노선도처럼 이어진 선. 화면에서 본 모양이 역에서 그대로 눈에 들어오게.
//
// 색은 아이콘에서 온다: 藍(남색) 바탕, 朱(빨강) 표시판. 바탕은 따뜻한 종이색(和紙).

enum Theme {
    // 글자 · 단추 색은 에셋(라이트 · 다크 · 고대비 4모양)에 있다. 바탕 대비 4.5:1, 고대비 7:1 이상.
    /// 藍 — brand, tint.
    static let indigo = Color("Ai")
    /// 藍 as a fill under white text — stays deep in dark mode so white reads.
    static let indigoFill = Color("AiFill")
    /// 朱 — the icon's destination plate. Used sparingly: arrival, warnings.
    static let vermilion = Color("Shu")
    /// 朱 as a fill under white text.
    static let vermilionFill = Color("ShuFill")
    /// 和紙 — page background.
    /// 새 짜임(`NewDesign`)에서는 시스템 묶음 바탕: 종이색 · 둥근 카드를 쓰지 않는다.
    static var paper: Color { NewDesign.isOn ? Color(.systemGroupedBackground) : Color(light: 0xF4_F1_EA, dark: 0x0E_13_1E) }
    /// Cards on the paper.
    static var card: Color { NewDesign.isOn ? Color(.secondarySystemGroupedBackground) : Color(light: 0xFF_FF_FF, dark: 0x18_20_30) }
    static let ink = Color(light: 0x1A_22_33, dark: 0xEC_EE_F3)
    static let inkSoft = Color("Sumi")
    static var hairline: Color { NewDesign.isOn ? Color(.separator) : Color(light: 0xE4_DF_D4, dark: 0x27_30_42) }
    /// Platform direction signs: white type on deep navy, like the real ones.
    static let signBoard = Color(light: 0x1B_27_44, dark: 0x22_2F_4F)
    /// 黄金 — 주의 · 막차 표시 글자 (시스템 주황 대신).
    static let caution = Color("Kogane")
    /// 発車 초록 — "지금 내려요", 맞는 열차 (시스템 초록 대신).
    static let go = Color("Midori")
    /// 発車 초록을 흰 글자 바탕으로 (카메라 판정 판). Midori 의 밝은 모양 값 그대로, 흰 글자 대비 5.6:1.
    static let goFill = Color(light: 0x23_76_31, dark: 0x23_76_31)

    /// 새 짜임에서는 표지판 철판처럼 모서리를 거의 세운다.
    static var corner: CGFloat { NewDesign.isOn ? 8 : 18 }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { trait in
            let v = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255,
                           green: CGFloat((v >> 8) & 0xFF) / 255,
                           blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
}

/// White card on paper with a soft edge.
struct CardStyle: ViewModifier {
    var padding: CGFloat = 14
    @AppStorage(NewDesign.key) private var newDesign = false

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            // 새 짜임은 테두리 없이 바탕 차이로만 나눈다 (시스템 묶음 목록과 같다)
            .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).stroke(newDesign ? .clear : Theme.hairline))
    }
}

extension View {
    func card(padding: CGFloat = 14) -> some View { modifier(CardStyle(padding: padding)) }
}

// MARK: - Scroll edge

extension View {
    /// 탭 막대 둘레로 지나가는 줄을 시스템이 뿌옇게 씻어 내지 않게 한다 — 막대에 가리지 않은 글자는 제 대비 그대로 읽힌다.
    func crispBottomEdge() -> some View {
        toolbarBackground(Theme.paper, for: .tabBar).toolbarBackground(.visible, for: .tabBar)
    }
}

// MARK: - Section header

/// 종이색 바탕 목록의 칸 제목 · 설명. 시스템 회색은 종이 위에서 3.3:1 이라 먹색(Sumi, 5.1:1)으로 쓴다.
struct PaperHeader: View {
    private let text: Text
    init(_ key: LocalizedStringKey) { text = Text(key) }
    @_disfavoredOverload init<S: StringProtocol>(_ content: S) { text = Text(content) }
    var body: some View { text.font(.body).foregroundStyle(Theme.inkSoft) }
}

// MARK: - Station number mark

/// Tokyo's station numbering mark: a rounded square with a thick line-colour
/// border, the line letter on top and the number below — "G / 09".
struct StationMark: View {
    let code: String
    let color: Color
    var size: CGFloat = 34
    /// 마크도 글자 크기를 따라 커진다
    @ScaledMetric private var scale: CGFloat = 1

    private var parts: (String, String) {
        // "M08" → M · 08, "HK-61" → HK · 61, "JR-O01" → O · 01 (JR 서일본 표지판은 노선 글자만 쓴다)
        let number = String(code.reversed().prefix { $0.isNumber }.reversed())
        var letters = String(code.dropLast(number.count)).trimmingCharacters(in: ["-"])
        if letters.hasPrefix("JR-") { letters.removeFirst(3) }
        return (letters, number)
    }

    var body: some View {
        let (letters, number) = parts
        let size = size * scale
        VStack(spacing: -size * 0.06) {
            Text(letters)
                .font(.system(size: size * (letters.count > 1 ? 0.26 : 0.3), weight: .heavy, design: .rounded))
            Text(number)
                .font(.system(size: size * 0.4, weight: .heavy, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(Color.black.opacity(0.85))
        .frame(width: size, height: size)
        .background(.white, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .strokeBorder(color, lineWidth: size * 0.13))
        .accessibilityLabel("역 번호 \(code)")
    }
}

// MARK: - Tourist marks

/// "⛩ 센소지  🛍 나카미세" — 이 역에서 내려 가는 관광지. 관광 모드가 꺼져 있거나 갈 곳이 없으면 아무것도 그리지 않는다.
struct TouristMarks: View {
    let placeID: String
    @AppStorage(TouristMode.key) private var touristMode = true

    var body: some View {
        if touristMode, let label {
            label
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.indigo)
                .lineLimit(2)
        }
    }

    private var label: Text? {
        let spots = RailNetwork.shared.spots(at: placeID).prefix(3)
        guard !spots.isEmpty else { return nil }
        var text = Text(verbatim: "")
        for (i, spot) in spots.enumerated() {
            text = text + Text(verbatim: i == 0 ? "" : "   ") + Text(Image(systemName: spot.symbol)) + Text(verbatim: "\u{00A0}" + spot.name)
        }
        return text
    }
}

// MARK: - Line badge

/// Line mark without a number — the line letter on its colour (G, M, JY…).
struct LineBadge: View {
    let line: RailLine
    var size: CGFloat = 28
    @ScaledMetric private var scale: CGFloat = 1

    var body: some View {
        let size = size * scale
        return Text(line.badge)
            .font(.system(size: size * (line.badge.count > 1 ? 0.4 : 0.52), weight: .heavy, design: .rounded))
            .foregroundStyle(line.onColor)
            .frame(width: size, height: size)
            .background(Circle().fill(line.swiftColor))
            .accessibilityLabel(line.name)
    }
}

/// "● 긴자선 銀座線" — a line chip.
struct LineChip: View {
    let line: RailLine

    var body: some View {
        HStack(spacing: 6) {
            LineBadge(line: line, size: 20)
            Text(line.name).font(.subheadline.weight(.semibold))
            Text(line.nameJa).font(.caption).foregroundStyle(Theme.inkSoft)
        }
        .foregroundStyle(Theme.ink)
    }
}

// MARK: - Station name

/// The sign's Japanese name big, the reader's name (Korean or English) above it, and every line's
/// number mark below — 新宿 has seven, so they wrap rather than get cut.
/// With `highlight` (the line you ride from here), only that line's mark stands,
/// left of the name like the sign: [JY17] 新宿. The line's name sits beside the field's eyebrow.
struct StationName: View {
    /// The name in the app's language: 신주쿠 / Shinjuku.
    let name: String
    let ja: String
    /// 역명판의 로마자 — 표지판에 한글이 없는 역이 많아 영어로 맞춰 본다
    let en: String
    var marks: [Place.Mark] = []
    var large = false
    var highlight: String?
    /// 역명판 글씨도 글자 크기 설정을 따라 커진다
    @ScaledMetric(relativeTo: .title2) private var jaSize: CGFloat = 21
    @ScaledMetric(relativeTo: .largeTitle) private var jaLargeSize: CGFloat = 30

    private var ordered: [Place.Mark] {
        // 탈 노선이 정해졌으면 그 마크 하나만: 다른 노선 마크는 눈만 어지럽힌다
        if highlightedLine != nil { return Array(marks.filter { $0.lineID == highlight }.prefix(1)) }
        // 직통 노선은 역 번호를 함께 쓴다 (江坂 M11): 같은 번호는 한 번만 그린다
        var seen = Set<String>()
        return marks.filter { seen.insert($0.code).inserted }
    }

    private var highlightedLine: RailLine? {
        highlight.flatMap { id in marks.contains { $0.lineID == id } ? RailNetwork.shared.line(id) : nil }
    }

    var body: some View {
        Group {
            if highlightedLine != nil, let mark = ordered.first {
                // 탈 노선 마크 하나면 역 표지판처럼 이름 왼쪽에 세운다: 마크만 쓰던 줄이 사라진다
                HStack(spacing: 10) {
                    StationMark(code: mark.code, color: mark.color, size: large ? 40 : 36)
                    names
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    names
                    if !marks.isEmpty {
                        FlowRow(spacing: 4) {
                            ForEach(ordered, id: \.code) { m in
                                StationMark(code: m.code, color: m.color, size: large ? 32 : 26)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    /// 한국어 읽기 위, 일본어 · 로마자 아래. 영어로 쓰면 위의 이름이 곧 로마자라 아래에 다시 쓰지 않는다.
    private var names: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name)
                .font(large ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
                .foregroundStyle(Theme.inkSoft)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .allowsTightening(true)
            // 일본어 옆에 로마자: 한 줄을 아낀다. 다 들어가지 않으면 로마자를 자르지 않고 아래 줄로
            if AppLanguage.isKorean {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { jaText; enText }
                    VStack(alignment: .leading, spacing: 0) { jaText; enText }
                }
            } else {
                jaText
            }
        }
    }

    private var jaText: some View {
        Text(ja)
            .font(.system(size: large ? jaLargeSize : jaSize, weight: .bold))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .allowsTightening(true)
    }

    private var enText: some View {
        Text(en)
            .font(large ? .subheadline.weight(.medium) : .caption.weight(.medium))
            .foregroundStyle(Theme.inkSoft)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .allowsTightening(true)
    }

    private var accessibilityText: String {
        let station = AppLanguage.isKorean ? String(localized: "\(name) 역, \(ja), \(en)") : String(localized: "\(name) 역, \(ja)")
        if let line = highlightedLine { return "\(station), \(line.name)" }
        return station
    }
}

extension Place {
    struct Mark: Hashable {
        let code: String
        let color: Color
        let lineID: String
    }

    /// Number marks for every line at this station, in line colour.
    var marks: [Mark] {
        stops.compactMap { s in RailNetwork.shared.line(s.lineID).map { Mark(code: s.code, color: $0.swiftColor, lineID: s.lineID) } }
    }
}

// MARK: - Direction sign

/// The text to find on the platform, drawn like the platform sign itself:
/// white type on deep navy, the line mark on the left, an arrow on the right.
struct DirectionSign: View {
    let segment: RouteSegment
    @ScaledMetric(relativeTo: .largeTitle) private var signSize: CGFloat = 30
    @ScaledMetric(relativeTo: .largeTitle) private var bigSignSize: CGFloat = 46
    @AppStorage(NewDesign.key) private var newDesign = false

    var body: some View {
        Group {
            if newDesign { platformSign } else { legacySign }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("표지판에서 \(segment.headingSign) 를 찾으세요. \(segment.heading)")
    }

    /// 새 짜임: 승강장 표지판 그대로. 맨 위에 노선 색 띠, 그 아래 방면 글자가 판 가득 선다.
    private var platformSign: some View {
        VStack(alignment: .leading, spacing: 0) {
            segment.line.swiftColor.frame(height: 12)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    StationMark(code: segment.stations.count > 1 ? segment.stations[1].code : segment.boarding.code,
                                color: segment.line.swiftColor, size: 34)
                    // 표지판에 적힌 그대로: 노선의 일본어 이름 (순환선은 안쪽 · 바깥쪽 돌기)
                    Text(segment.loopSign ?? segment.line.nameJa)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 24, weight: .heavy))
                        .foregroundStyle(.white)
                }
                Text(segment.headingSign)
                    .font(.system(size: bigSignSize, weight: .heavy))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.35)
                    .lineLimit(1)
                    .allowsTightening(true)
                Text(segment.step > 0 ? "\(segment.heading) · 역 번호가 커지는 쪽" : "\(segment.heading) · 역 번호가 작아지는 쪽")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.signBoard)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var legacySign: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                StationMark(code: segment.stations.count > 1 ? segment.stations[1].code : segment.boarding.code,
                            color: segment.line.swiftColor, size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    if let loop = segment.loopSign {
                        Text(loop)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    Text(segment.headingSign)
                        .font(.system(size: signSize, weight: .heavy))
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.45)
                        .lineLimit(1)
                        .allowsTightening(true)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right")
                    .font(.system(size: 26, weight: .heavy))
                    .foregroundStyle(.white)
            }
            Rectangle().fill(segment.line.swiftColor).frame(height: 4)
            Text(segment.step > 0 ? "\(segment.heading) · 역 번호가 커지는 쪽" : "\(segment.heading) · 역 번호가 작아지는 쪽")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white.opacity(0.75))
        }
        .padding(16)
        .background(Theme.signBoard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Route strip

/// A route as one bar of line colours, each as long as its ride, with white
/// dots where you change — the route at a glance.
struct RouteStrip: View {
    let route: Route
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            let total = max(route.stopCount, 1)
            let gap: CGFloat = 3
            let usable = geo.size.width - gap * CGFloat(max(route.segments.count - 1, 0))
            HStack(spacing: gap) {
                ForEach(route.segments) { seg in
                    Capsule()
                        .fill(seg.line.swiftColor)
                        .frame(width: max(usable * CGFloat(seg.stopCount) / CGFloat(total), height))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

