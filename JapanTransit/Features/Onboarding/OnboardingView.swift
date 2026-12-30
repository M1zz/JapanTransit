import SwiftUI
import AVFoundation
import CoreLocation
import Vision
import LeeoKit
import TrainBoardKit

/// 처음 연 사람만 본다: 샘플 전광판으로 "이 열차 타도 될까?" 를 직접 해 보고 → 카메라를 켜고 → 도착역을 고른다.
/// 이미 쓰던 사람(고른 역 · 도시 · 탄 열차 기록이 있거나 카메라 · 위치를 이미 물었으면)과
/// 스크린샷 · 시험 실행에는 띄우지 않는다.
enum Onboarding {
    static let seenKey = "hasSeenOnboarding"

    /// 스크린샷 · 시험용 실행 인자. 하나라도 있으면 안내 없이 바로 앱을 연다.
    private static let automationFlags: Set<String> = [
        "-skipOnboarding", "-screenshot", "-demo",
        "-linesTab", "-openFirstRoute", "-openGuide", "-openPicker", "-openPickerFrom",
        "-openSettings", "-pickerMap", "-pickerQuery", "-detailBottom", "-lateNight", "-openDisruption",
    ]

    /// 스크린샷 · 시험 실행인가 (첫 실행 안내도, 사용 팁도 띄우지 않는다)
    static var isAutomatedRun: Bool {
        let info = ProcessInfo.processInfo
        return info.environment["XCTestConfigurationFilePath"] != nil
            || !automationFlags.isDisjoint(with: info.arguments)
    }

    /// 앱을 열 때 한 번. 안내를 띄울지 정하고, 이미 쓰던 사람이면 본 것으로 적어 둔다.
    @MainActor static func shouldShow(_ defaults: UserDefaults = .standard) -> Bool {
        #if DEBUG
        // `-ForceOnboarding`: 쓰던 사람이어도 안내를 띄운다. 출시 빌드에는 없다.
        if ProcessInfo.processInfo.arguments.contains("-ForceOnboarding") { return true }
        #endif
        if isAutomatedRun { return false }
        guard !defaults.bool(forKey: seenKey) else { return false }
        let savedKeys = ["planner.from", "planner.to", Region.homeKey, JapanTransitTipMoments.boardedKey, "trip.saved"]
        let usedBefore = savedKeys.contains { defaults.object(forKey: $0) != nil }
            || AVCaptureDevice.authorizationStatus(for: .video) != .notDetermined
            || CLLocationManager().authorizationStatus != .notDetermined
        if usedBefore { defaults.set(true, forKey: seenKey) }
        return !usedBefore
    }

    /// 끝까지 갔으면 completed, 건너뛰었으면 skipped — 따로 센다.
    static func track(completed: Bool) {
        JapanTransitSpec.analytics.track(completed ? "onboarding_completed" : "onboarding_skipped")
    }
}

struct OnboardingView: View {
    /// true = 끝까지 갔다, false = 건너뛰었다
    let onFinish: (_ completed: Bool) -> Void

    @State private var step = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let lastStep = 2

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                Group {
                    switch step {
                    case 0: TryBoardStep()
                    case 1: CameraStep()
                    default: StartStep()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .id(step)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                                   removal: .move(edge: .leading).combined(with: .opacity)))
            }
            .scrollBounceBehavior(.basedOnSize)
            bottomBar
        }
        .background(Theme.paper.ignoresSafeArea())
    }

    private var topBar: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(0...lastStep, id: \.self) { i in
                    Capsule()
                        .fill(i <= step ? Theme.indigo : Theme.hairline)
                        .frame(width: i == step ? 22 : 8, height: 8)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("\(step + 1)/\(lastStep + 1)단계")
            Spacer()
            if step < lastStep {
                Button("건너뛰기") { onFinish(false) }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: step)
    }

    @ViewBuilder private var bottomBar: some View {
        VStack(spacing: 6) {
            if step < lastStep {
                primaryButton("다음") { go(to: step + 1) }
            } else {
                primaryButton("도착역 고르기") {
                    TransitRouter.shared.pendingArrivalPick = true
                    onFinish(true)
                }
                Button("나중에") { onFinish(true) }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private func primaryButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Theme.indigoFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func go(to next: Int) {
        if reduceMotion { step = next } else { withAnimation(.easeInOut(duration: 0.3)) { step = next } }
    }
}

// MARK: - 1단계: 샘플 전광판으로 직접 해 보기

/// 앱에 넣은 전광판 사진을 카메라와 같은 글자 인식 · 같은 판정에 태운다. 결과는 저장하지 않는다.
private struct TryBoardStep: View {
    private struct Sample: Identifiable {
        let id: String
        let label: LocalizedStringKey
    }
    private let samples = [
        Sample(id: "OnboardingBoardTokkai", label: "전광판 1"),
        Sample(id: "OnboardingBoardShort", label: "전광판 2"),
    ]
    /// 신주쿠 → 하치오지, 주오선 한 구간. 빠른 열차 · 중간에서 끝나는 열차가 섞여 헷갈리는 길.
    private let segment = RoutePlanner(network: .shared).routes(from: "新宿", to: "八王子").first?.segments.first

    @State private var picked: String?
    @State private var reading = false
    @State private var verdict: TrainBoardJudge.Verdict?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepTitle(title: "이 열차, 타도 될까요?",
                      message: "신주쿠에서 하치오지로 간다고 해 볼게요. 승강장 전광판 사진을 눌러 보세요.")
            if let segment {
                HStack(spacing: 8) {
                    LineBadge(line: segment.line, size: 24)
                    Text("\(segment.boarding.name) → \(segment.alighting.name)")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                }
                .accessibilityElement(children: .combine)
                ForEach(samples) { sample in
                    sampleButton(sample, segment: segment)
                }
            }
        }
        .sensoryFeedback(trigger: verdict) { _, new in
            switch new {
            case .board: .success
            case .wrongDirection, .skipsStop: .error
            case .ambiguous, nil: nil
            }
        }
    }

    private func sampleButton(_ sample: Sample, segment: RouteSegment) -> some View {
        let isPicked = picked == sample.id
        let color: Color? = isPicked ? verdictColor : nil
        return Button { check(sample, on: segment) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Image(sample.id)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .accessibilityHidden(true)
                if isPicked {
                    resultRow(segment: segment)
                        // 다 읽으면 판정이 흐릿했다가 선명해진다
                        .animation(.easeOut(duration: 0.3), value: reading)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background((color ?? Theme.inkSoft).opacity(0.15))
                }
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(color ?? Theme.hairline, lineWidth: color == nil ? 1 : 4))
        }
        .buttonStyle(.plain)
        .disabled(reading)
        .accessibilityLabel(Text(sample.label))
        .accessibilityHint("눌러서 타도 되는 열차인지 확인")
    }

    @ViewBuilder private func resultRow(segment: RouteSegment) -> some View {
        if reading {
            Label("읽는 중…", systemImage: "text.viewfinder")
                .font(.headline)
                .foregroundStyle(Theme.ink)
        } else {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: verdictIcon)
                    .font(.title2.weight(.black))
                    .foregroundStyle(verdictColor ?? Theme.inkSoft)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(segment.verdictTitle(verdict))
                        .font(.title3.weight(.black))
                        .foregroundStyle(Theme.ink)
                    if let detail = segment.verdictDetail(verdict) {
                        Text(detail)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Theme.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .transition(.leeoBlur)
        }
    }

    private var verdictColor: Color? {
        switch verdict {
        case .board: .green
        case .wrongDirection, .skipsStop: .red
        default: nil
        }
    }

    private var verdictIcon: String {
        switch verdict {
        case .board: "checkmark.circle.fill"
        case .wrongDirection: "xmark.octagon.fill"
        case .skipsStop: "forward.fill"
        default: "questionmark.circle"
        }
    }

    private func check(_ sample: Sample, on segment: RouteSegment) {
        guard let image = UIImage(named: sample.id)?.cgImage else { return }
        picked = sample.id
        verdict = nil
        reading = true
        Task {
            let rows = await Task.detached(priority: .userInitiated) { Self.rows(in: image) }.value
            verdict = segment.boardJudge().judge(rows: rows)
            reading = false
            AccessibilityNotification.Announcement(
                [segment.verdictTitle(verdict), segment.verdictDetail(verdict)].compactMap { $0 }.joined(separator: ". ")
            ).post()
        }
    }

    /// 승강장 카메라와 같은 설정의 글자 인식 → 전광판 줄로 묶기.
    private nonisolated static func rows(in image: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["ja-JP", "en-US"]
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let boxes = (request.results ?? []).compactMap { obs -> TrainBoardJudge.TextBox? in
            guard let text = obs.topCandidates(1).first?.string else { return nil }
            let r = obs.boundingBox
            return .init(text: text, minY: r.minY, maxY: r.maxY, minX: r.minX)
        }
        return TrainBoardJudge.rows(from: boxes)
    }
}

// MARK: - 2단계: 카메라

/// 권한은 여기서 하나만, 쓰는 까닭을 보여 준 자리에서 묻는다. 거절해도 앱은 그대로 쓸 수 있다.
private struct CameraStep: View {
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            StepSymbol(name: "camera.viewfinder")
            StepTitle(title: "승강장에서는 카메라로",
                      message: "열차 앞 행선지나 전광판을 비추면 방금처럼 바로 알려 줘요. 화면을 보지 않아도 타도 되면 톡, 아니면 드르륵 떨려요.")
            switch status {
            case .notDetermined:
                Button {
                    Task {
                        _ = await AVCaptureDevice.requestAccess(for: .video)
                        status = AVCaptureDevice.authorizationStatus(for: .video)
                    }
                } label: {
                    Label("카메라 허용하기", systemImage: "camera.fill")
                        .font(.headline)
                        .foregroundStyle(Theme.indigo)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Theme.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                Text("사진은 찍지도 저장하지도 않아요. 글자만 읽어요.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSoft)
            case .authorized:
                Label("카메라를 쓸 수 있어요", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                    .transition(.leeoBlur)
            default:
                Label("설정 ▸ 일본길찾기 ▸ 카메라에서 언제든 켤 수 있어요", systemImage: "info.circle")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
            }
        }
        // 허용하면 결과 줄이 흐릿했다가 선명해진다
        .animation(.easeOut(duration: 0.3), value: status)
    }
}

// MARK: - 3단계: 내 길로 시작

/// 지금 있는 도시를 고르면(설정과 같은 값) 도착역 고르기에 그 도시 역만 나온다.
private struct StartStep: View {
    @AppStorage(Region.homeKey) private var home = Region.tokyo.id
    @ScaledMetric private var chipMin: CGFloat = 110

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            StepSymbol(name: "mappin.and.ellipse")
            StepTitle(title: "어느 도시에 있어요?",
                      message: "고른 도시의 역만 보여요. 이제 갈 곳을 골라 보세요.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: chipMin), spacing: 8)], spacing: 8) {
                ForEach(RailNetwork.shared.regions) { r in
                    let on = r.id == home
                    Button { home = r.id } label: {
                        Text(r.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(on ? .white : Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .allowsTightening(true)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(on ? Theme.indigoFill : Theme.card,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(on ? .clear : Theme.hairline))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

// MARK: - 공통

private struct StepTitle: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title.weight(.heavy))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.body)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct StepSymbol: View {
    let name: String
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 52
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(Theme.indigo)
            .symbolEffect(.bounce, value: reduceMotion ? false : shown)
            .accessibilityHidden(true)
            .onAppear { shown = true }
    }
}

#Preview {
    OnboardingView { _ in }
}
