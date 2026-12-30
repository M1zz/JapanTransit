import SwiftUI

/// 처음 타는 사람 안내: 일본에 처음 온 사람이 표를 사고, 들어가고, 방향을 고르는 법.
/// 요금처럼 자주 바뀌는 숫자는 적지 않는다.
struct FirstRideView: View {
    struct Step {
        let symbol: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey
    }

    static let steps: [Step] = [
        Step(symbol: "creditcard", title: "교통카드 한 장이면 거의 다 타요",
             text: "Suica, PASMO, ICOCA 같은 교통카드는 회사가 달라도 전국 대부분의 전철과 지하철에서 씁니다. 아이폰의 지갑 앱에 넣어 쓸 수도 있습니다."),
        Step(symbol: "arrow.left.arrow.right", title: "들어갈 때와 나갈 때 찍어요",
             text: "개찰구에서 카드를 대고 들어가고, 내린 역에서 다시 대고 나옵니다. 잔액이 모자라면 개찰구 안쪽의 정산기(のりこし精算機)에서 채웁니다."),
        Step(symbol: "ticket", title: "표는 가는 역까지의 금액으로 사요",
             text: "표 사는 기계 위 노선도에서 내릴 역의 금액을 찾아 그 금액의 표를 삽니다. 표는 나갈 때 개찰구에 넣어야 하니 끝까지 가지고 있으세요."),
        Step(symbol: "building.2", title: "회사가 바뀌면 개찰구를 다시 지나요",
             text: "JR, 지하철, 사철은 서로 다른 회사입니다. 다른 회사 노선으로 갈아탈 때는 개찰구를 나와 다시 들어가고 요금도 따로 냅니다."),
        Step(symbol: "forward", title: "열차 종류마다 서는 역이 달라요",
             text: "各停(각역정차)은 모든 역에 서고 快速, 急行, 特急은 일부 역을 지나칩니다. 같은 승강장에 여러 종류가 오니 이 앱이 알려 주는 종류와 행선지를 맞춰 보세요."),
        Step(symbol: "safari", title: "方面과 行으로 방향을 골라요",
             text: "승강장 안내판의 ○○方面은 그쪽으로 가는 방향, 열차의 ○○行은 그 열차의 종점입니다."),
        Step(symbol: "rectangle.portrait.and.arrow.right", title: "出口는 나가는 곳, のりかえ는 갈아타는 곳",
             text: "노란 안내판이 나가는 길입니다. 큰 역은 출구가 많으니 번호나 이름을 확인하고 나가세요."),
    ]

    var body: some View {
        List {
            ForEach(Self.steps, id: \.symbol) { step in
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(step.title).font(.title3.weight(.heavy))
                            Text(step.text).font(.body).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: step.symbol).foregroundStyle(.tint)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("일본 전철 처음 타기")
        .navigationBarTitleDisplayMode(.inline)
    }
}
