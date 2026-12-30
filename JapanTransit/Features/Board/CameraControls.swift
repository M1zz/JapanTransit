import PhotosUI
import SwiftUI
import TrainBoardKit

/// 카메라 창 위의 단추: 멀리 있는 글자를 당겨 보는 배율, 앞 · 뒤 카메라 바꾸기, 사진으로 확인하기.
/// 사진을 고르면 카메라 대신 그 사진을 읽는다: 찍어 둔 전광판 · 표지판으로 판정을 미리 해 본다.
struct CameraControls: View {
    @ObservedObject var camera: BoardCamera
    var vertical = false
    @State private var picked: PhotosPickerItem?

    private var steps: [CGFloat] { [1, 2, 3].filter { $0 <= camera.maxZoom } }

    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            if camera.photo != nil {
                Button { camera.showCamera() } label: { symbol("camera.fill") }
                    .accessibilityLabel("카메라로 돌아가기")
            } else if !camera.denied {
                zoomAndFlip
            }
            PhotosPicker(selection: $picked, matching: .images) { symbol("photo.fill") }
                .accessibilityLabel("사진으로 확인하기")
        }
        .buttonStyle(.plain)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    camera.show(photo: image)
                }
                picked = nil
            }
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.body.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(.black.opacity(0.55), in: Circle())
    }

    @ViewBuilder private var zoomAndFlip: some View {
            if steps.count > 1 {
                ForEach(steps, id: \.self) { step in
                    let on = abs(camera.zoom - step) < 0.25
                    Button { camera.setZoom(step) } label: {
                        Text(verbatim: "\(Int(step))×")
                            .font(.body.weight(.heavy))
                            .foregroundStyle(on ? .black : .white)
                            .frame(width: 44, height: 44)
                            .background(on ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.55)), in: Circle())
                    }
                    .accessibilityLabel("\(Int(step))배 확대")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Button { camera.flip() } label: { symbol("arrow.triangle.2.circlepath.camera.fill") }
                .accessibilityLabel(camera.position == .back ? "앞 카메라로 바꾸기" : "뒤 카메라로 바꾸기")
    }
}

extension View {
    /// 카메라 창에 배율 · 카메라 바꾸기 · 사진 단추를 얹고, 두 손가락으로 벌려 당겨 보게 한다.
    func cameraControls(_ camera: BoardCamera, alignment: Alignment = .topLeading, vertical: Bool = false) -> some View {
        modifier(CameraControlsModifier(camera: camera, alignment: alignment, vertical: vertical))
    }
}

private struct CameraControlsModifier: ViewModifier {
    @ObservedObject var camera: BoardCamera
    let alignment: Alignment
    let vertical: Bool
    /// 벌리기 시작할 때의 배율
    @State private var base: CGFloat?

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        let start = base ?? camera.zoom
                        base = start
                        camera.setZoom(start * value.magnification)
                    }
                    .onEnded { _ in base = nil })
            .overlay(alignment: alignment) { CameraControls(camera: camera, vertical: vertical).padding(8) }
            // 지금 읽는 사진: 무엇을 보고 답했는지 알 수 있게 구석에 작게
            .overlay(alignment: .bottomTrailing) {
                if let photo = camera.photo {
                    Image(uiImage: photo)
                        .resizable().scaledToFill()
                        .frame(width: 96, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white, lineWidth: 2))
                        .padding(8)
                        .accessibilityHidden(true)
                }
            }
            #if DEBUG
            // 시험 · 스크린샷용: `-boardPhoto <파일>` 로 켜면 그 사진을 읽는다
            .task {
                let args = ProcessInfo.processInfo.arguments
                if let i = args.firstIndex(of: "-boardPhoto"), i + 1 < args.count, let image = UIImage(contentsOfFile: args[i + 1]) {
                    camera.show(photo: image)
                }
            }
            #endif
    }
}
