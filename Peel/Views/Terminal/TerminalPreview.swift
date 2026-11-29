import PeelCore
import SwiftUI

extension Color {
    init(terminal color: UInt32) {
        self.init(
            .sRGB,
            red: Double(color >> 16 & 0xFF) / 255,
            green: Double(color >> 8 & 0xFF) / 255,
            blue: Double(color & 0xFF) / 255
        )
    }
}

struct TerminalSession: View {
    let theme: TerminalTheme
    var scale: CGFloat = 1

    private static let windowButtons: [UInt32] = [0xFF5F57, 0xFEBC2E, 0x28C840]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleBar
            VStack(alignment: .leading, spacing: 3 * scale) {
                line(prompt("ls"))
                line(run("Packages", 4) + run("  ") + run("Peel", 4) + run("  README.md  ") + run("build.sh", 2))
                line(prompt("git log --oneline"))
                line(run("e29c61b", 3) + run(" Add a Terminal page"))
                line(run("8ab8c43", 3) + run(" Hello, Peel"))
                line(prompt("swift build"))
                line(run("Build complete!", 2) + run(" (4.21s)", 8))
                swatches(0..<8)
                    .padding(.top, 5 * scale)
                swatches(8..<16)
                HStack(spacing: 0) {
                    line(prompt(""))
                    Rectangle()
                        .fill(Color(terminal: theme.cursor))
                        .frame(width: 7 * scale, height: 13 * scale)
                }
                .padding(.top, 5 * scale)
            }
            .padding(12 * scale)
        }
        .font(.system(size: 11 * scale, design: .monospaced))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(terminal: theme.background))
        .clipShape(.rect(cornerRadius: 10 * scale))
        .overlay { RoundedRectangle(cornerRadius: 10 * scale).strokeBorder(.separator) }
        .accessibilityHidden(true)
    }

    private var titleBar: some View {
        HStack(spacing: 6 * scale) {
            ForEach(Self.windowButtons, id: \.self) { color in
                Circle()
                    .fill(Color(terminal: color))
                    .frame(width: 10 * scale, height: 10 * scale)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            Text(AttributedString("peel"))
                .font(.system(size: 11 * scale, weight: .medium))
                .foregroundStyle(Color(terminal: theme.text).opacity(0.6))
        }
        .padding(.horizontal, 10 * scale)
        .frame(height: 26 * scale)
        .background(Color(terminal: theme.text).opacity(0.06))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(terminal: theme.text).opacity(0.1))
                .frame(height: 1)
        }
    }

    private func line(_ text: AttributedString) -> some View {
        Text(text)
            .lineLimit(1)
            .fixedSize()
    }

    private func run(_ text: String, _ slot: Int? = nil) -> AttributedString {
        var run = AttributedString(text)
        run.foregroundColor = Color(terminal: slot.map { theme.ansi[$0] } ?? theme.text)
        return run
    }

    private func prompt(_ command: String) -> AttributedString {
        run("~/Projects/peel", 6) + run(" main", 5) + run(" ❯ ", 2) + run(command)
    }

    private func swatches(_ slots: Range<Int>) -> some View {
        HStack(spacing: 3 * scale) {
            ForEach(slots, id: \.self) { slot in
                RoundedRectangle(cornerRadius: 2 * scale)
                    .fill(Color(terminal: theme.ansi[slot]))
                    .frame(width: 18 * scale, height: 9 * scale)
            }
        }
    }
}
