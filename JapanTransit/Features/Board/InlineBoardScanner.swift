import SwiftUI
import TrainBoardKit

/// 안내 화면에 박힌 카메라 창 (한국길찾기와 같은 모양). 열지 않아도 바로 켜진다:
/// 열차 앞이나 전광판에 폰을 들면 창이 초록(타세요) · 빨강(타지 마세요)으로 물들고,
/// 읽은 역 이름이 창 가득 크게 선다. 글은 판정 한 마디뿐.
struct InlineBoardScanner: View {
    let segment: RouteSegment

    @StateObject private var camera = BoardCamera(recognitionLanguages: ["ja-JP", "en-US"])
    @StateObject private var model = ScannerModel()
    @State private var countedBoarding = false
    @AppStorage(NewDesign.key) private var newDesign = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let corner: CGFloat = newDesign ? 6 : 16
        return ZStack {
            BoardCameraPreview(session: camera.session)
            Color.black.opacity(0.001)
            if newDesign, camera.denied {
                // 카메라를 못 쓰면 남색 판에 그 말만 (흰 바탕에 흰 글자가 되지 않게)
                Theme.signBoard
            } else if newDesign, let fill = model.verdictFill {
                // 새 짜임: 판정이 서면 창 전체가 그 색 판이 된다 (답이 가장 크게)
                fill.opacity(0.92)
            } else if let color = model.verdictColor {
                color.opacity(0.4)
            }
            content
        }
        .frame(height: 230)
        .cameraControls(camera)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous)
            .strokeBorder((newDesign && !camera.denied ? model.verdictFill : model.verdictColor) ?? .white.opacity(0.3), lineWidth: 6))
        .animation(.easeOut(duration: 0.2), value: model.verdict)
        // 화면을 보지 않아도 손으로 안다: 타도 되면 톡, 아니면 드르륵
        .sensoryFeedback(trigger: model.verdict) { _, new in
            switch new {
            case .board: .success
            case .wrongDirection, .skipsStop: .error
            case .ambiguous, nil: nil
            }
        }
        .onChange(of: model.verdict) { _, verdict in
            guard verdict != nil else { return }
            AccessibilityNotification.Announcement(segment.verdictTitle(verdict)).post()
            if case .board = verdict, !countedBoarding {
                countedBoarding = true
                JapanTransitTipMoments.recordBoarding()
            }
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
    }

    @ViewBuilder private var content: some View {
        if camera.denied {
            verdict(word: nil, reading: nil, icon: "video.slash.fill", text: String(localized: "카메라 권한이 필요해요"))
        } else {
            switch model.verdict {
            case .board(let m), .wrongDirection(let m):
                verdict(word: m, reading: segment.reading(m),
                        icon: model.verdictColor == .green ? "checkmark.circle.fill" : "xmark.octagon.fill",
                        text: segment.verdictTitle(model.verdict))
            case .skipsStop(let word, _):
                verdict(word: word, reading: nil, icon: "forward.fill", text: segment.verdictTitle(model.verdict))
            case .ambiguous:
                verdict(word: nil, reading: nil, icon: "questionmark.circle", text: segment.verdictTitle(model.verdict))
            case nil:
                VStack {
                    Spacer()
                    Text("열차 행선지나 전광판을 비춰 주세요")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(.black.opacity(reduceTransparency ? 0.85 : 0.45), in: Capsule())
                        .padding(12)
                }
            }
        }
    }

    /// 읽은 글자(판정의 까닭)를 창 가득, 그 아래 한 마디.
    @ViewBuilder private func verdict(word: String?, reading: String?, icon: String, text: String) -> some View {
        if newDesign {
            // 새 짜임: 판정 한 마디가 가장 크고, 읽은 글자(까닭)는 그 아래 한 줄
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 34, weight: .black))
                    .accessibilityHidden(true)
                Text(text)
                    .font(.system(size: 44, weight: .black))
                    .minimumScaleFactor(0.4)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                if let word {
                    Text(reading.flatMap { $0 != word ? "\(word) · \($0)" : nil } ?? word)
                        .font(.title3.weight(.bold))
                        .opacity(0.9)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .allowsTightening(true)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .accessibilityElement(children: .combine)
        } else {
            legacyVerdict(word: word, reading: reading, icon: icon, text: text)
        }
    }

    private func legacyVerdict(word: String?, reading: String?, icon: String, text: String) -> some View {
        VStack(spacing: 4) {
            if let word {
                Text(word)
                    .font(.system(size: 64, weight: .black))
                    .minimumScaleFactor(0.3)
                    .lineLimit(1)
                    .allowsTightening(true)
                if let reading, reading != word {
                    Text(reading).font(.title3.weight(.bold)).opacity(0.9)
                }
            }
            Label(text, systemImage: icon)
                .font(word == nil ? .title2.weight(.black) : .headline.weight(.heavy))
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.5), radius: 6)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
    }
}
