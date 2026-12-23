import SwiftUI

/// 관광지 한 곳과 그 근처 역들. 역을 누르면 그 역을 고른다.
/// 도착이면 "이 역에서 내리세요", 출발이면 "여기서 가까운 역이에요".
struct SpotCard: View {
    let spot: Spot
    var purpose: StationPickPurpose = .arrival
    let onPick: (Place) -> Void

    private let network = RailNetwork.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let photo = spot.photo {
                PhotoHeader(photo: photo) { header(onPhoto: true) }
            } else {
                header(onPhoto: false)
            }

            Text(purpose.spotCaption)
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.inkSoft)

            VStack(spacing: 8) {
                ForEach(Array(spot.stations.enumerated()), id: \.offset) { _, access in
                    accessRow(access)
                }
            }

            if let tip = spot.tipText, !tip.isEmpty {
                Label(tip, systemImage: "lightbulb")
                    .font(.caption)
                    .foregroundStyle(Theme.caution)
            }
        }
    }

    private func header(onPhoto: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: spot.symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Theme.vermilionFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(spot.name).font(.headline).foregroundStyle(onPhoto ? .white : Theme.ink)
                Text("\(spot.ja) · \(spot.categoryName)").font(.caption)
                    .foregroundStyle(onPhoto ? .white.opacity(0.85) : Theme.inkSoft)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func accessRow(_ access: Spot.Access) -> some View {
        let line = network.line(access.line)
        let place = network.place(for: access, in: spot)
        let code = line?.stations.first { $0.ja == access.ja }?.code
        Button {
            if let place { onPick(place) }
        } label: {
            HStack(spacing: 10) {
                if let line, let code {
                    StationMark(code: code, color: line.swiftColor, size: 30)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(access.ja).font(.body.weight(.bold)).foregroundStyle(Theme.ink)
                        Text(place?.name ?? "").font(.caption).foregroundStyle(Theme.inkSoft)
                    }
                    Text(detail(access, line: line))
                        .font(.caption)
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.inkSoft)
            }
            .padding(10)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(place == nil)
        .accessibilityLabel("\(place?.name ?? access.ja)역 고르기. \(detail(access, line: line))")
    }

    private func detail(_ a: Spot.Access, line: RailLine?) -> String {
        var parts: [String] = []
        if let line { parts.append(line.name) }
        if let exit = a.exit, !exit.isEmpty { parts.append(String(localized: "\(exit) 출구")) }
        switch a.walkMinutes {
        case 0?: parts.append(String(localized: "역과 바로 이어져요"))
        case let m? where m > 20: parts.append(String(localized: "걸어가기엔 멀어요 (약 \(m)분)"))
        case let m?: parts.append(String(localized: "걸어서 \(m)분"))
        case nil: break
        }
        if var note = a.noteText, !note.isEmpty {
            // Notes often open with the line name we've already shown.
            if let name = line?.name, note.hasPrefix(name) {
                note = String(note.dropFirst(name.count)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            }
            if !note.isEmpty { parts.append(note) }
        }
        return parts.joined(separator: " · ")
    }
}

/// 사진을 깔고 아래쪽을 어둡게 한 머리. 흰 글자가 밝은 사진 위에서도 읽힌다.
/// 높이는 최소만 정하고 글씨가 커지면 같이 커진다. 사진은 꾸밈이라 읽어 주지 않는다.
struct PhotoHeader<Content: View>: View {
    let photo: String
    var minHeight: CGFloat = 140
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .bottomLeading)
            // 그늘은 사진이 아니라 보이는 칸에 맞춘다. 사진은 칸보다 크게 깔려 잘리므로, 사진에 맞추면 글자 자리에서 옅어진다.
            // 글자가 서는 아래 3분의 1은 0.6 이상: 새하얀 사진 위의 흰 글자도 대비 4.5:1 을 넘는다.
            .background {
                LinearGradient(stops: [.init(color: .clear, location: 0.2),
                                       .init(color: .black.opacity(0.6), location: 0.6),
                                       .init(color: .black.opacity(0.75), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .background {
                Image(photo)
                    .resizable()
                    .scaledToFill()
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
