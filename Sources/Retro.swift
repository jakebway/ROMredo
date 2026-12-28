import SwiftUI

/// Retro, but quiet: black, one phosphor colour, monospace, square edges.
enum Retro {
    static let back = Color(red: 0.05, green: 0.06, blue: 0.07)
    static let ink = Color(red: 0.91, green: 0.90, blue: 0.84)
    static let dim = Color(red: 0.55, green: 0.57, blue: 0.53)
    static let accent = Color(red: 1.00, green: 0.69, blue: 0.20)
    static let bad = Color(red: 1.00, green: 0.42, blue: 0.36)

    static func font(_ style: Font.TextStyle = .body, _ weight: Font.Weight = .regular) -> Font {
        .system(style, design: .monospaced).weight(weight)
    }
}

struct RetroButton: ButtonStyle {
    var filled = false
    @Environment(\.isEnabled) var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Retro.font(.headline, .bold))
            .textCase(.uppercase)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .padding(.horizontal, 12)
            .foregroundStyle(filled ? Retro.back : Retro.accent)
            .background(filled ? Retro.accent : Color.clear)
            .overlay(Rectangle().stroke(Retro.accent, lineWidth: 2))
            .background(Retro.accent.opacity(0.35).offset(x: 4, y: 4).opacity(configuration.isPressed ? 0 : 1))
            .offset(x: configuration.isPressed ? 3 : 0, y: configuration.isPressed ? 3 : 0)
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Rectangle())
    }
}

/// A centred, readable column on any width (the Duo's open screen included).
struct Screen<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(20)
        }
        .background(Retro.back.ignoresSafeArea())
        .foregroundStyle(Retro.ink)
        .font(Retro.font())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.immediately)
    }
}

struct Heading: View {
    let text: String
    var body: some View {
        Text("> " + text.uppercased())
            .font(Retro.font(.footnote, .bold))
            .foregroundStyle(Retro.dim)
            .padding(.top, 8)
    }
}

struct Row: View {
    let title: String
    var detail: String = ""
    var badge: String = ""

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Retro.font(.body, .bold)).foregroundStyle(Retro.ink)
                if !detail.isEmpty {
                    Text(detail).font(Retro.font(.caption)).foregroundStyle(Retro.dim).lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !badge.isEmpty {
                Text(badge)
                    .font(Retro.font(.caption2, .bold))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .overlay(Rectangle().stroke(Retro.accent, lineWidth: 1))
                    .foregroundStyle(Retro.accent)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .overlay(Rectangle().stroke(Retro.dim.opacity(0.5), lineWidth: 1))
        .contentShape(Rectangle())
    }
}

struct Field: View {
    let prompt: String
    @Binding var text: String
    var secure = false

    var body: some View {
        Group {
            if secure { SecureField(prompt, text: $text) } else { TextField(prompt, text: $text) }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(12)
        .overlay(Rectangle().stroke(Retro.dim.opacity(0.7), lineWidth: 1))
    }
}

struct Status: View {
    let busy: String?
    let error: String?

    var body: some View {
        if let busy {
            HStack(spacing: 10) { ProgressView(); Text(busy) }.foregroundStyle(Retro.accent)
        }
        if let error {
            Text("! " + error).foregroundStyle(Retro.bad).textSelection(.enabled)
        }
    }
}
