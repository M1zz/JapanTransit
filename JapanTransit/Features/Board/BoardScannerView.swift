import SwiftUI
import TrainBoardKit

/// 승강장에서 열차 앞이나 전광판을 비추면 이 경로에 탈 열차인지 알려 준다.
/// 초록 = 타세요, 빨강 = 반대 방향이거나 내 역에 서지 않는 열차.
struct BoardScannerView: View {
    let segment: RouteSegment

    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = BoardCamera(recognitionLanguages: ["ja-JP", "en-US"])
    @StateObject private var model = ScannerModel()
    /// 이번에 비춘 동안 "타세요" 를 이미 셌는가. 한 번 비추기에 한 번만 센다(팁 부탁의 숫자).
    @State private var countedBoarding = false
    @AppStorage(NewDesign.key) private var newDesign = false
    /// 투명도 줄이기: 카메라 화면이 비치는 반투명 바탕을 짙은 바탕으로 (흰 글자가 흔들리는 배경에 묻히지 않게)
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if newDesign { boardLayout } else { legacyLayout }
        }
        .animation(.easeOut(duration: 0.2), value: model.verdict)
        // 화면을 보지 않아도 손으로 안다: 타도 되면 톡, 아니면 드르륵
        .sensoryFeedback(trigger: model.verdict) { _, new in
            switch new {
            case .board: .success
            case .wrongDirection, .skipsStop: .error
            case .ambiguous, nil: nil
            }
        }
        // 화면을 볼 수 없어도 판정이 바뀌면 VoiceOver 가 바로 읽어 준다
        .onChange(of: model.verdict) { _, verdict in
            guard verdict != nil else { return }
            AccessibilityNotification.Announcement(verdictTitle).post()
        }
        .onChange(of: model.verdict) { _, verdict in
            guard case .board = verdict, !countedBoarding else { return }
            countedBoarding = true
            JapanTransitTipMoments.recordBoarding()
        }
        .task {
            let judge = segment.boardJudge()
            let model = model
            camera.onRows = { [weak model] rows in
                let v = judge.judge(rows: rows)
                DispatchQueue.main.async { model?.update(v) }
            }
            await camera.start()
        }
        .onDisappear { camera.stop() }
        .cameraControls(camera, alignment: .trailing, vertical: true)
    }

    // MARK: 새 짜임

    /// 새 짜임: 발차 안내판처럼. 아래 판 하나가 답을 말한다.
    /// 찾는 동안은 남색 판에 찾을 방면 글자가, 판정이 서면 초록 · 빨강 판에 "타세요 / 타지 마세요" 가 가장 크게 선다.
    private var boardLayout: some View {
        ZStack {
            BoardCameraPreview(session: camera.session)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    LineBadge(line: segment.line, size: 26)
                    Text("\(segment.boarding.name) → \(segment.alighting.name)")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .allowsTightening(true)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("닫기")
                }
                .padding(.leading, 20)
                .padding(.trailing, 8)
                .padding(.bottom, 8)
                .background(.black.opacity(reduceTransparency ? 0.9 : 0.55), ignoresSafeAreaEdges: .top)
                Spacer()
                answerBoard
            }
        }
    }

    /// 화면 아래 판: 노선 색 띠 → 답 한 마디(가장 크게) → 까닭 한 줄.
    private var answerBoard: some View {
        let (icon, title, detail): (String, String, String) = if camera.denied {
            ("video.slash.fill", String(localized: "카메라 권한이 필요해요"), String(localized: "설정 ▸ 일본길찾기 ▸ 카메라를 켜 주세요"))
        } else {
            switch model.verdict {
            case .board: ("checkmark.circle.fill", verdictTitle, verdictDetail)
            case .wrongDirection: ("xmark.octagon.fill", verdictTitle, verdictDetail)
            case .skipsStop: ("forward.fill", verdictTitle, verdictDetail)
            case .ambiguous: ("questionmark.circle", verdictTitle, String(localized: "열차 앞의 행선지나 전광판을 비춰 주세요"))
            case nil: ("viewfinder", verdictTitle, String(localized: "\(segment.headingStations[0].ja) 같은 글자가 화면에 들어오게 해 주세요"))
            }
        }
        let decided = model.verdictFill != nil && !camera.denied
        return VStack(alignment: .leading, spacing: 0) {
            segment.line.swiftColor.frame(height: 12)
            VStack(alignment: .leading, spacing: 10) {
                if decided {
                    Image(systemName: icon)
                        .font(.system(size: 44, weight: .black))
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.system(size: 56, weight: .black))
                        .minimumScaleFactor(0.4)
                        .lineLimit(2)
                } else if camera.denied {
                    Label(title, systemImage: icon)
                        .font(.title.weight(.heavy))
                } else {
                    // 아직 답이 없으면 찾을 글자(방면)가 가장 크다
                    Label(title, systemImage: icon)
                        .font(.headline.weight(.heavy))
                        .opacity(0.85)
                    Text(segment.headingSign)
                        .font(.system(size: 46, weight: .heavy))
                        .minimumScaleFactor(0.35)
                        .lineLimit(1)
                        .allowsTightening(true)
                }
                Text(detail)
                    .font(.title3.weight(.semibold))
                    .opacity(0.9)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
        }
        .background(decided ? model.verdictFill ?? Theme.signBoard : Theme.signBoard, ignoresSafeAreaEdges: .bottom)
        .accessibilityElement(children: .combine)
    }

    // MARK: 지금 화면

    private var legacyLayout: some View {
        ZStack {
            BoardCameraPreview(session: camera.session)
                .ignoresSafeArea()
            LinearGradient(colors: [.black.opacity(0.6), .clear, .black.opacity(0.75)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            if let color = model.verdictColor {
                Rectangle()
                    .strokeBorder(color, lineWidth: 16)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                header
                Spacer()
                verdictCard
                    .padding(.horizontal, 16)
                    .padding(.bottom, 32)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    LineBadge(line: segment.line, size: 26)
                    Text(segment.headingSign)
                        .font(.title2.weight(.black))
                        .foregroundStyle(.white)
                }
                Text("\(segment.boarding.name) → \(segment.alighting.name)")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white)
            }
            .accessibilityLabel("닫기")
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    @ViewBuilder private var verdictCard: some View {
        if camera.denied {
            card(icon: "video.slash.fill", title: String(localized: "카메라 권한이 필요해요"),
                 detail: String(localized: "설정 ▸ 일본길찾기 ▸ 카메라를 켜 주세요"), color: .orange)
        } else {
            switch model.verdict {
            case .board:
                card(icon: "checkmark.circle.fill", title: verdictTitle, detail: verdictDetail, color: .green)
            case .wrongDirection:
                card(icon: "xmark.octagon.fill", title: verdictTitle, detail: verdictDetail, color: .red)
            case .skipsStop:
                card(icon: "forward.fill", title: verdictTitle, detail: verdictDetail, color: .red)
            case .ambiguous:
                card(icon: "questionmark.circle", title: verdictTitle,
                     detail: String(localized: "열차 앞의 행선지나 전광판을 비춰 주세요"), color: .white)
            case nil:
                card(icon: "viewfinder", title: verdictTitle,
                     detail: String(localized: "\(segment.headingStations[0].ja) 같은 글자가 화면에 들어오게 해 주세요"), color: .white)
            }
        }
    }

    private var verdictTitle: String { segment.verdictTitle(model.verdict) }
    private var verdictDetail: String { segment.verdictDetail(model.verdict) ?? "" }

    private func card(icon: String, title: String, detail: String, color: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 36, weight: .black))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title2.weight(.black)).foregroundStyle(.white)
                Text(detail).font(.callout.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(reduceTransparency ? AnyShapeStyle(Color.black.opacity(0.85)) : AnyShapeStyle(.ultraThinMaterial))
        .background(color.opacity(0.2))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

extension RouteSegment {
    /// 판정 한 마디: 전체 화면 스캐너와 안내 화면의 카메라 창이 같은 말을 쓴다.
    func verdictTitle(_ verdict: TrainBoardJudge.Verdict?) -> String {
        switch verdict {
        case .board: String(localized: "타세요")
        case .wrongDirection(let matched) where endsShort(at: matched): String(localized: "여기까지 안 가요")
        case .wrongDirection: String(localized: "반대 방향이에요")
        case .skipsStop: String(localized: "이 열차는 타지 마세요")
        case .ambiguous: String(localized: "양쪽 역 이름이 다 보여요")
        case nil: String(localized: "행선지를 찾는 중…")
        }
    }

    /// 판정의 까닭 한 줄. 전체 화면 스캐너와 첫 실행 안내(샘플 전광판)가 같은 말을 쓴다.
    func verdictDetail(_ verdict: TrainBoardJudge.Verdict?) -> String? {
        switch verdict {
        case .board(let matched):
            reading(matched).map { String(localized: "\(matched) (\($0)) 방향이 맞아요") } ?? String(localized: "\(matched) 방향이 맞아요")
        case .wrongDirection(let matched) where endsShort(at: matched):
            String(localized: "\(reading(matched) ?? matched)에서 끝나는 열차예요. \(alighting.name)까지 가지 않아요")
        case .wrongDirection(let matched):
            reading(matched).map { String(localized: "\(matched) (\($0)) 쪽으로 가는 열차예요") } ?? String(localized: "\(matched) 쪽으로 가는 열차예요")
        case .skipsStop(let word, let station):
            String(localized: "\(word) 열차는 \(reading(station) ?? station)에서 탈 수 없어요. 各停(각역정차)을 타세요")
        case .ambiguous, nil:
            nil
        }
    }

    /// 표지판의 일본어 역 이름 → 앱 언어의 이름 (한국어 읽기 / 로마자)
    func reading(_ ja: String) -> String? {
        RailNetwork.shared.place(line.placeID(named: ja))?.name
    }
}

/// 판정을 화면에 올린다. 아무것도 못 읽은 프레임이 이어질 때만 비워서 깜빡임을 막는다.
@MainActor
final class ScannerModel: ObservableObject {
    @Published private(set) var verdict: TrainBoardJudge.Verdict?
    private var missStreak = 0

    var verdictColor: Color? {
        switch verdict {
        case .board: return .green
        case .wrongDirection, .skipsStop: return .red
        default: return nil
        }
    }

    /// 판정 판의 바탕 (흰 글자 아래): 타세요 초록, 타지 마세요 빨강.
    var verdictFill: Color? {
        switch verdict {
        case .board: return Theme.goFill
        case .wrongDirection, .skipsStop: return Theme.vermilionFill
        default: return nil
        }
    }

    func update(_ v: TrainBoardJudge.Verdict?) {
        if let v {
            missStreak = 0
            if v != verdict { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            verdict = v
        } else {
            missStreak += 1
            if missStreak >= 3 { verdict = nil }
        }
    }
}
