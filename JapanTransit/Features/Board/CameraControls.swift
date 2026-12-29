import SwiftUI
import TrainBoardKit

/// 카메라 창 위의 단추: 멀리 있는 글자를 당겨 보는 배율과 앞 · 뒤 카메라 바꾸기.
struct CameraControls: View {
    @ObservedObject var camera: BoardCamera
    var vertical = false

    private var steps: [CGFloat] { [1, 2, 3].filter { $0 <= camera.maxZoom } }

    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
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
            Button { camera.flip() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.55), in: Circle())
            }
            .accessibilityLabel(camera.position == .back ? "앞 카메라로 바꾸기" : "뒤 카메라로 바꾸기")
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// 카메라 창에 배율 · 카메라 바꾸기 단추를 얹고, 두 손가락으로 벌려 당겨 보게 한다.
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
            .overlay(alignment: alignment) {
                if !camera.denied { CameraControls(camera: camera, vertical: vertical).padding(8) }
            }
    }
}
