import SwiftUI

/// 格位图：按设置里的每行格位数铺开，格子里显示元件名称与规格。
struct GridBoardView: View {
    @EnvironmentObject private var store: PartStore

    private var grouped: [Int: [Part]] {
        var map: [Int: [Part]] = [:]
        for part in store.parts {
            map[part.slot, default: []].append(part)
        }
        return map
    }

    var body: some View {
        GeometryReader { geo in
            let cols = max(4, min(16, store.columns))
            let spacing: CGFloat = 6
            let padding: CGFloat = 14
            let cellWidth = (geo.size.width - padding * 2 - spacing * CGFloat(cols - 1)) / CGFloat(cols)
            let nameSize = max(7.5, min(13, cellWidth * 0.23))
            let specSize = max(6.5, min(11, cellWidth * 0.19))

            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: cols),
                    spacing: spacing
                ) {
                    ForEach(0..<store.slotsTotal, id: \.self) { slot in
                        cell(slot: slot, width: cellWidth, nameSize: nameSize, specSize: specSize)
                    }
                }
                .padding(padding)
            }
        }
    }

    private func cell(slot: Int, width: CGFloat, nameSize: CGFloat, specSize: CGFloat) -> some View {
        let items = grouped[slot] ?? []
        let isLit = store.litSlots.contains(slot)

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { await store.lightSlots([slot]) }
        } label: {
            VStack(spacing: 1) {
                Text("\(slot + 1)")
                    .font(.system(size: max(6, nameSize * 0.6), weight: .semibold, design: .rounded))
                    .foregroundStyle(items.isEmpty ? Color.secondary.opacity(0.4) : Color.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 0)

                if let first = items.first {
                    Text(first.name)
                        .font(.system(size: nameSize, weight: .semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.55)
                        .multilineTextAlignment(.center)
                    if !first.spec.isEmpty {
                        Text(first.spec)
                            .font(.system(size: specSize))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.55)
                            .multilineTextAlignment(.center)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(4)
            .frame(maxWidth: .infinity)
            .frame(height: max(40, width * 1.02))
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isLit
                          ? Color.cyan.opacity(0.30)
                          : (items.isEmpty ? Color(.secondarySystemGroupedBackground) : Color.cyan.opacity(0.10)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isLit ? Color.cyan : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}
