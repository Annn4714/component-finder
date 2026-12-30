import SwiftUI

struct PartRowView: View {
    let part: Part
    let isLit: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(initial)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(isLit ? Color.black : Color.cyan)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(isLit ? Color.cyan : Color.cyan.opacity(0.14))
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(part.name)
                    .font(.headline)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(spacing: 1) {
                Text("\(part.slotNumber)")
                    .font(.system(.headline, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isLit ? Color.cyan : Color.primary)
                Text("格")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 40)
        }
        .padding(.vertical, 4)
        .listRowBackground(isLit ? Color.cyan.opacity(0.10) : Color.clear)
    }

    private var initial: String {
        guard let first = part.name.first else { return "?" }
        return String(first).uppercased()
    }

    private var subtitle: String {
        var pieces: [String] = []
        if !part.spec.isEmpty { pieces.append(part.spec) }
        pieces.append("数量 \(part.qty)")
        if !part.note.isEmpty { pieces.append(part.note) }
        return pieces.joined(separator: " · ")
    }
}
