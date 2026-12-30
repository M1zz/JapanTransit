import SwiftUI
import TrainBoardKit

/// 타고 가는 동안 역 이름 표지판을 비추는 카메라 창: 여기서 내려도 되는지 한 마디로 답한다.
/// 초록 = 내리세요, 남색 = 그대로 가세요, 빨강 = 지나왔거나 반대로 왔어요.
struct StationSignScanner: View {
    let judge: StationSignJudge
    /// 읽은 역이 타고 가는 역이면 그 자리(`leg.stops`): 안내의 '지금 여기'를 맞춘다.
    let onHere: (Int) -> Void

    @StateObject private var camera = BoardCamera(recognitionLanguages: ["ja-JP", "en-US"])
    @State private var verdict: StationSignJudge.Verdict?
    @State private var misses = 0

    var body: some View {
        ZStack {
            BoardCameraPreview(session: camera.session)
            if camera.denied { Theme.signBoard } else if let fill { fill.opacity(0.92) }
            content
                .foregroundStyle(.white)
                .padding(16)
        }
        .frame(height: 230)
        .cameraControls(camera)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(.easeOut(duration: 0.2), value: verdict)
        // 화면을 보지 않아도 손으로 안다: 내릴 역이면 톡, 잘못 왔으면 드르륵
        .sensoryFeedback(trigger: verdict) { _, new in
            switch new {
            case .alight: .success
            case .passed, .wrongWay: .error
            case .stay, .unclear, nil: nil
            }
        }
        .onChange(of: verdict) { _, new in
            guard let new else { return }
            AccessibilityNotification.Announcement([new.title, new.detail].compactMap { $0 }.joined(separator: ". ")).post()
            if let i = judge.stopIndex(of: new) { onHere(i) }
        }
        .task {
            let judge = judge
            camera.onBoxes = { boxes in
                let v = judge.judge(boxes: boxes)
                DispatchQueue.main.async { update(v) }
            }
            await camera.start()
        }
        .onDisappear { camera.stop() }
    }

    private var fill: Color? {
        switch verdict {
        case .alight: Theme.goFill
        case .stay: Theme.signBoard
        case .passed, .wrongWay: Theme.vermilionFill
        case .unclear, nil: nil
        }
    }

    @ViewBuilder private var content: some View {
        if camera.denied {
            Label("카메라 권한이 필요해요", systemImage: "video.slash.fill")
                .font(.title3.weight(.bold))
        } else if let verdict, fill != nil {
            VStack(spacing: 8) {
                Text(verdict.title)
                    .font(.largeTitle.weight(.black))
                    .minimumScaleFactor(0.5)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                if let detail = verdict.detail {
                    Text(detail)
                        .font(.title3.weight(.bold))
                        .multilineTextAlignment(.center)
                }
                if let station = verdict.station {
                    Text(station).font(.body.weight(.semibold)).opacity(0.9)
                }
            }
        } else {
            VStack {
                Spacer()
                Text(verdict == .unclear ? "표지판 전체를 비춰 주세요" : "역 이름 표지판을 비춰 주세요")
                    .font(.body.weight(.bold))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.black.opacity(0.6), in: Capsule())
            }
        }
    }

    /// 아무것도 못 읽은 화면이 이어질 때만 비워서 깜빡임을 막는다.
    private func update(_ new: StationSignJudge.Verdict?) {
        if let new {
            misses = 0
            verdict = new
        } else {
            misses += 1
            if misses >= 3 { verdict = nil }
        }
    }
}
