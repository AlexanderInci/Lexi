import SwiftUI

/// Tavlan: här visar Lexi hur hon räknar, ett steg i taget, i samma takt som hon förklarar.
final class Board: ObservableObject, @unchecked Sendable {
    static let shared = Board()
    @Published private(set) var frame: MathEngine.Frame?

    func show(_ frame: MathEngine.Frame) {
        DispatchQueue.main.async { withAnimation(.easeInOut(duration: 0.25)) { self.frame = frame } }
    }

    func hide() {
        DispatchQueue.main.async { withAnimation(.easeInOut(duration: 0.3)) { self.frame = nil } }
    }

    /// För förhandsbilder: sätt direkt (på huvudtråden).
    func preview(_ frame: MathEngine.Frame?) { self.frame = frame }
}

struct BoardView: View {
    let frame: MathEngine.Frame

    var body: some View {
        VStack(spacing: 22) {
            Text(frame.title)
                .font(.system(size: 26, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(frame.rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            CellView(cell: cell)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 56).padding(.vertical, 40)
        .background(
            RoundedRectangle(cornerRadius: 28)
                .fill(Color(red: 0.06, green: 0.09, blue: 0.08).opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: 28).stroke(.white.opacity(0.12), lineWidth: 1))
        )
        .shadow(color: .black.opacity(0.6), radius: 40)
    }
}

private struct CellView: View {
    let cell: MathEngine.Cell
    private let size: CGFloat = 54

    var body: some View {
        ZStack {
            if cell.style == .focus {
                RoundedRectangle(cornerRadius: 8).fill(Color(red: 0.98, green: 0.78, blue: 0.3).opacity(0.18))
            }
            switch cell.style {
            case .line where cell.text == "│":
                // Liggande stolens lodräta streck, ihop med linjen ovanför.
                Rectangle().fill(.white.opacity(0.7)).frame(width: 2, height: size * 1.4)
                    .offset(y: -size * 0.2)
            case .line:
                Rectangle().fill(.white.opacity(0.7)).frame(height: 2)
                    .frame(maxHeight: .infinity, alignment: .center)
            case .carry:
                Text(cell.text)
                    .font(.system(size: size * 0.45, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(red: 0.45, green: 0.8, blue: 1.0))
                    .frame(maxHeight: .infinity, alignment: .bottom)
            default:
                Text(cell.text)
                    .font(.system(size: size * 0.78, weight: cell.style == .result ? .bold : .regular, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .strikethrough(cell.style == .strike, color: Color(red: 1, green: 0.45, blue: 0.4))
            }
        }
        .frame(width: cell.text.count > 1 && cell.style != .line ? size * 0.62 * CGFloat(cell.text.count) : size * 0.62,
               height: cell.style == .line && cell.text != "│" ? size * 0.35 : size)
    }

    private var color: Color {
        switch cell.style {
        case .focus: return Color(red: 0.98, green: 0.82, blue: 0.4)
        case .result: return Color(red: 0.5, green: 0.95, blue: 0.6)
        case .dim, .strike: return .white.opacity(0.4)
        default: return .white.opacity(0.92)
        }
    }
}
