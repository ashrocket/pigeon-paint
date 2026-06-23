import SwiftUI

// Colors mirrored from the web viewer's :root (roost_sim/viewer.html) so the
// native app reads as the same product.
enum Theme {
    static let bg      = Color(hex: "#f4f5f7")
    static let panel   = Color(hex: "#ffffff")
    static let panel2  = Color(hex: "#eceff3")
    static let ink     = Color(hex: "#15181d")
    static let muted   = Color(hex: "#5b6472")
    static let line    = Color(hex: "#c8ced8")
    static let active  = Color(hex: "#d2413c")
    static let backdrop = Color(hex: "#dfe3e9")  // canvas wrapper
}

extension Color {
    init(hex: String) {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let v = UInt64(s, radix: 16) ?? 0
        self.init(.sRGB,
                  red:     Double((v >> 16) & 0xFF) / 255,
                  green:   Double((v >> 8)  & 0xFF) / 255,
                  blue:    Double( v        & 0xFF) / 255,
                  opacity: 1)
    }
}

// Small uppercase muted section header, like the web's <h2>.
struct SectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.7)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// Web-style button: white bg / line border / radius 6; active = dark ink bg, white text.
struct WebButton: View {
    let label: String
    var active: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 26)
                .foregroundStyle(active ? Color.white : Theme.ink)
                .background(active ? Theme.ink : Theme.panel)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(active ? Theme.ink : Theme.line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }
}
