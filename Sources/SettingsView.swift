import SwiftUI

enum Settings {
    static var repo: String { "jakebway/ROMredo" }
}

struct SettingsView: View {
    @State var github = Secrets.get("github")
    @State var plaza = Secrets.get("plaza")

    var body: some View {
        Screen(title: "Settings") {
            Heading(text: "GitHub key")
            Text("Needed to build recomps. Make a fine-grained token for ROMredo only, with Actions: read and write.")
                .font(Retro.font(.caption)).foregroundStyle(Retro.dim)
            Field(prompt: "github_pat_...", text: $github, secure: true)
            if let url = URL(string: "https://github.com/settings/personal-access-tokens/new") {
                Link("Make one ->", destination: url)
            }
            Heading(text: "Romhack Plaza key (optional)")
            Text("Adds their catalog to patch search. Needs entries:read and entries:download.")
                .font(Retro.font(.caption)).foregroundStyle(Retro.dim)
            Field(prompt: "API key", text: $plaza, secure: true)
            if let url = URL(string: "https://romhackplaza.org") { Link("romhackplaza.org ->", destination: url) }
            Text("Keys stay in this iPhone's keychain.").font(Retro.font(.caption)).foregroundStyle(Retro.dim)
        }
        .onChange(of: github) { _, v in Secrets.set("github", v) }
        .onChange(of: plaza) { _, v in Secrets.set("plaza", v) }
    }
}
