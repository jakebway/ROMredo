import SwiftUI

struct Port: Identifiable {
    var id: String          // repo address
    var name: String
    var game: String
    var console: String
    var about: String
    var iPhone: Bool        // listed as running on iPhone
    var padmint: PadGame?

    func isFor(_ rom: Rom) -> Bool {
        if let codes = padmint?.codes, codes.contains(where: { !rom.code.isEmpty && $0.hasPrefix(rom.code) }) {
            return true
        }
        let want = words(rom.searchName)
        let have = words(game)
        if want.isEmpty || have.isEmpty { return false }
        return want.isSubset(of: have) || have.isSubset(of: want)
    }

    private func words(_ s: String) -> Set<String> {
        let skip: Set<String> = ["the", "of", "a", "an", "and", "legend", "version", "usa", "europe"]
        let parts = s.folding(options: .diacriticInsensitive, locale: nil).lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
        return Set(parts.filter { !$0.isEmpty && !skip.contains($0) })
    }
}

struct PadGame: Codable {
    var id: String
    var name: String
    var game: String
    var repo: String
    var ios: Bool
    var github: Bool
    var `private`: Bool
    var codes: [String]
    var help: String
}

enum Ports {
    private struct Entry: Codable {
        var name: String
        var subject: String?
        var originalPlatform: String?
        var summary: String?
        var repo: String?
        var targets: [String]?
    }

    static let catalogURL = URL(string: "https://raw.githubusercontent.com/andrewnakas/recompsoftware/main/data/projects/games.json")!

    private static func padmint() -> [PadGame] {
        guard let url = Bundle.main.url(forResource: "padmint", withExtension: "json", subdirectory: "catalog"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([PadGame].self, from: data) else { return [] }
        return list
    }

    static func matches(_ platform: String, _ console: String) -> Bool {
        let p = platform.lowercased()
        switch console {
        case "Nintendo 64": return p.contains("nintendo 64")
        case "Nintendo DS": return p.contains("nintendo ds")
        case "Nintendo 3DS": return p.contains("3ds")
        case "Nintendo Switch": return p.contains("switch")
        case "Game Boy": return p == "game boy"
        case "NES": return p == "nes"
        case "SNES": return p.contains("snes") || p.contains("super nintendo")
        case "Wii": return p == "wii"
        default: return p == console.lowercased()
        }
    }

    /// PadMint names the console in brackets: "Star Fox 64 (N64)".
    private static func console(of game: String) -> String? {
        if game.contains("(N64") { return "Nintendo 64" }
        if game.contains("(GameCube") { return "GameCube" }
        if game.contains("(Wii") { return "Wii" }
        return nil
    }

    static func load(for console: String) async throws -> (ports: [Port], warning: String?) {
        var entries: [Entry] = []
        var warning: String?
        do {
            entries = try JSONDecoder().decode([Entry].self, from: try await Net.data(Net.request(catalogURL)))
        } catch {
            warning = "Online catalog unavailable (\(error.localizedDescription)). Showing the built-in list."
        }
        var pads = padmint().filter { Self.console(of: $0.game) == console && $0.ios }
        var ports: [Port] = entries.compactMap { e in
            guard let repo = e.repo, matches(e.originalPlatform ?? "", console) else { return nil }
            let onPhone = (e.targets ?? []).contains { $0.lowercased().contains("ios") || $0.lowercased().contains("iphone") }
            var pad: PadGame?
            if let i = pads.firstIndex(where: { $0.repo.lowercased() == repo.lowercased() }) { pad = pads.remove(at: i) }
            return Port(id: repo, name: e.name, game: e.subject ?? e.name, console: console,
                        about: e.summary ?? "", iPhone: onPhone || pad != nil, padmint: pad)
        }
        ports += pads.map { p in
            Port(id: p.repo, name: p.name, game: p.game.components(separatedBy: " (").first ?? p.game,
                 console: console, about: "iPhone port built with PadMint.", iPhone: true, padmint: p)
        }
        var seen = Set<String>()
        ports = ports.filter { seen.insert($0.id.lowercased()).inserted }
        ports.sort {
            if ($0.padmint?.github == true) != ($1.padmint?.github == true) { return $0.padmint?.github == true }
            if $0.iPhone != $1.iPhone { return $0.iPhone }
            return $0.name.lowercased() < $1.name.lowercased()
        }
        return (ports, warning)
    }
}

struct RecompView: View {
    let rom: Rom
    @State var ports: [Port] = []
    @State var busy = true
    @State var error: String?
    @State var everything = false

    var body: some View {
        Screen(title: "Recompile") {
            Status(busy: busy ? "Looking for recomps..." : nil, error: error)
            let mine = ports.filter { $0.isFor(rom) }
            Heading(text: "For this game")
            if !busy && mine.isEmpty {
                Text("No recomp found for \(rom.searchName). Browse the rest below.").foregroundStyle(Retro.dim)
            }
            ForEach(mine) { row($0) }

            Heading(text: "All \(rom.console)")
            Toggle("include ones without an iPhone version", isOn: $everything).font(Retro.font(.footnote))
            LazyVStack(spacing: 14) {
                ForEach(ports.filter { everything || $0.iPhone }) { row($0) }
            }
            Text("Catalog: recompsoftware.com. iPhone builds: PadMint by Chris Sotraidis.")
                .font(Retro.font(.caption2)).foregroundStyle(Retro.dim)
        }
        .task {
            guard ports.isEmpty else { return }
            do {
                let result = try await Ports.load(for: rom.console)
                ports = result.ports
                error = result.warning
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    private func row(_ port: Port) -> some View {
        let badge: String
        if let pad = port.padmint { badge = pad.github ? "BUILD IPA" : "NEEDS MAC" }
        else { badge = port.iPhone ? "IPHONE" : "" }
        return NavigationLink { PortView(port: port) } label: {
            Row(title: port.name, detail: port.game + "\n" + port.about, badge: badge)
        }
    }
}
