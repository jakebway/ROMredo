import SwiftUI
import UniformTypeIdentifiers

let patchExtensions = ["xdelta", "xdelta3", "vcdiff", "bps", "ips", "ups", "ppf", "aps", "ebp", "zip"]

struct KnownPatch: Codable, Identifiable {
    var id: String
    var name: String
    var blurb: String
    var page: String
    var codes: [String]
    var engine: String?   // "1screenhgss" runs the project's own patcher
    var github: String?   // owner/name whose releases carry patch files

    func fits(_ rom: Rom) -> Bool { codes.contains { !$0.isEmpty && rom.code.hasPrefix($0) } }

    /// The list shipped in the app, replaced by the one in the ROMredo repo when reachable,
    /// so new entries show up without a rebuild.
    static func load() async -> [KnownPatch] {
        if let url = URL(string: "https://raw.githubusercontent.com/\(Settings.repo)/main/catalog/patches.json"),
           let data = try? await Net.data(Net.request(url)),
           let list = try? JSONDecoder().decode([KnownPatch].self, from: data) {
            return list
        }
        guard let url = Bundle.main.url(forResource: "patches", withExtension: "json", subdirectory: "catalog"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([KnownPatch].self, from: data) else { return [] }
        return list
    }
}

struct Found: Identifiable {
    let id: String
    let title: String
    let detail: String
}

struct PatchView: View {
    let rom: Rom
    @State var known: [KnownPatch] = []
    @State var repos: [Found] = []
    @State var plaza: [Found] = []
    @State var search = ""
    @State var link = ""
    @State var searching = false
    @State var searchError: String?
    @State var chosenFile: URL?

    var body: some View {
        Screen(title: "Patch") {
            let matches = known.filter { $0.fits(rom) }
            Heading(text: "Made for this game")
            if matches.isEmpty { Text("Nothing listed yet. Search below.").foregroundStyle(Retro.dim) }
            ForEach(matches) { patch in
                NavigationLink { destination(patch) } label: {
                    Row(title: patch.name, detail: patch.blurb, badge: "FITS")
                }
            }

            Heading(text: "Search online")
            Field(prompt: "game name", text: $search)
            Button("Find patches") { find() }.buttonStyle(RetroButton()).disabled(searching || search.isEmpty)
            Status(busy: searching ? "Searching..." : nil, error: searchError)

            if !plaza.isEmpty { Heading(text: "Romhack Plaza") }
            ForEach(plaza) { hit in
                NavigationLink { PlazaView(rom: rom, entry: hit) } label: { Row(title: hit.title, detail: hit.detail) }
            }
            if !repos.isEmpty { Heading(text: "GitHub") }
            ForEach(repos) { hit in
                NavigationLink { ReleasesView(rom: rom, slug: hit.id) } label: { Row(title: hit.title, detail: hit.detail) }
            }
            if let url = URL(string: "https://www.hackdex.app/discover") {
                Link("Browse Hackdex (Pokemon) ->", destination: url)
            }
            if let url = URL(string: "https://romhackplaza.org") { Link("Browse Romhack Plaza ->", destination: url) }

            Heading(text: "Bring your own")
            Button("Open a patch file") {
                FilePicker.present(types: [.item], copy: true) { chosenFile = $0 }
            }.buttonStyle(RetroButton())
            Field(prompt: "or paste a download link", text: $link)
            if let url = URL(string: link.trimmingCharacters(in: .whitespaces)), url.scheme == "https" {
                NavigationLink("Use this link") {
                    ApplyView(rom: rom, title: url.lastPathComponent) {
                        try await Net.download(url, name: url.lastPathComponent)
                    }
                }.buttonStyle(RetroButton())
            }
        }
        .navigationDestination(item: $chosenFile) { file in
            ApplyView(rom: rom, title: file.lastPathComponent) { file }
        }
        .task {
            if search.isEmpty { search = rom.searchName }
            if known.isEmpty { known = await KnownPatch.load() }
        }
    }

    @ViewBuilder private func destination(_ patch: KnownPatch) -> some View {
        if patch.engine == "1screenhgss" {
            OneScreenView(rom: rom, patch: patch)
        } else if let slug = patch.github {
            ReleasesView(rom: rom, slug: slug)
        }
    }

    private func find() {
        searching = true
        searchError = nil
        repos = []
        plaza = []
        let words = search
        Task {
            var problems: [String] = []
            if !Secrets.get("plaza").isEmpty {
                do {
                    let url = URL(string: "https://romhackplaza.org/api/v1/entries/search?types%5B%5D=romhacks&types%5B%5D=translations&per_page=50&search=" + Net.query(words))!
                    let reply = try await Net.json(url) as? [String: Any]
                    plaza = (reply?["data"] as? [[String: Any]] ?? []).compactMap { e in
                        guard let id = e["id"] else { return nil }
                        return Found(id: "\(id)", title: e["title"] as? String ?? "Entry \(id)",
                                     detail: (e["type"] as? String ?? ""))
                    }
                } catch { problems.append(error.localizedDescription) }
            }
            do {
                let url = Net.github("search/repositories?per_page=20&q=" + Net.query(words + " patch"))
                let reply = try await Net.json(url) as? [String: Any]
                repos = (reply?["items"] as? [[String: Any]] ?? []).compactMap { r in
                    guard let name = r["full_name"] as? String else { return nil }
                    return Found(id: name, title: name, detail: r["description"] as? String ?? "")
                }
            } catch { problems.append(error.localizedDescription) }
            if problems.isEmpty && repos.isEmpty && plaza.isEmpty { problems = ["No results. Try a shorter name."] }
            searchError = problems.isEmpty ? nil : problems.joined(separator: "\n")
            searching = false
        }
    }
}

struct ReleasesView: View {
    let rom: Rom
    let slug: String
    @State var assets: [Net.Asset] = []
    @State var busy = true
    @State var error: String?

    var body: some View {
        Screen(title: "Releases") {
            Text(slug).font(Retro.font(.headline, .bold))
            Status(busy: busy ? "Loading..." : nil, error: error)
            if !busy && assets.isEmpty && error == nil {
                Text("No patch files in its releases. Check the project page.").foregroundStyle(Retro.dim)
            }
            ForEach(assets) { asset in
                NavigationLink {
                    ApplyView(rom: rom, title: asset.name) { try await Net.download(asset.url, name: asset.name) }
                } label: { Row(title: asset.name, detail: asset.release) }
            }
            if let url = URL(string: "https://github.com/" + slug) { Link("Project page ->", destination: url) }
        }
        .task {
            do { assets = try await Net.releaseAssets(slug, extensions: patchExtensions) }
            catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

struct PlazaView: View {
    let rom: Rom
    let entry: Found
    @State var files: [(name: String, url: URL)] = []
    @State var busy = true
    @State var error: String?

    var body: some View {
        Screen(title: "Romhack Plaza") {
            Text(entry.title).font(Retro.font(.headline, .bold))
            Status(busy: busy ? "Loading..." : nil, error: error)
            ForEach(files, id: \.url) { file in
                NavigationLink {
                    ApplyView(rom: rom, title: file.name) { try await Net.download(file.url, name: file.name) }
                } label: { Row(title: file.name) }
            }
        }
        .task {
            do {
                let id = Net.query(entry.id)
                let reply = try await Net.json(URL(string: "https://romhackplaza.org/api/v1/entries/\(id)/download")!) as? [String: Any]
                files = (reply?["data"] as? [[String: Any]] ?? []).compactMap { f in
                    guard let name = f["filename"] as? String, let link = f["download"] as? String,
                          let url = URL(string: link), url.host == "romhackplaza.org" else { return nil }
                    return (name, url)
                }
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

/// Fetch (or take) a patch file, unzip if needed, apply it, offer the result.
struct ApplyView: View {
    let rom: Rom
    let title: String
    let fetch: () async throws -> URL
    @State var choices: [(name: String, path: String)] = []
    @State var output: URL?
    @State var busy: String?
    @State var error: String?
    @State var source: URL?

    var body: some View {
        Screen(title: "Apply") {
            Text(title).font(Retro.font(.headline, .bold))
            Status(busy: busy, error: error)
            if let output {
                Done(file: output, note: "Open it in your emulator.")
            } else if choices.count > 1 {
                Heading(text: "Which patch?")
                ForEach(choices, id: \.path) { c in
                    Button { apply(URL(fileURLWithPath: c.path)) } label: { Row(title: c.name) }
                        .disabled(busy != nil)
                }
            } else {
                Button("Patch now") { start() }.buttonStyle(RetroButton(filled: true)).disabled(busy != nil)
            }
        }
    }

    private func start() {
        busy = "Getting the patch..."
        error = nil
        Task {
            do {
                if source == nil { source = try await fetch() }
                guard let file = source else { return }
                if file.pathExtension.lowercased() == "zip" {
                    let reply = try await PythonEngine.call(["op": "unpack", "path": file.path,
                                                             "folder": Folders.scratch().path])
                    let found = (reply["files"] as? [[String: String]] ?? []).compactMap { f in
                        f["path"].map { (name: f["name"] ?? $0, path: $0) }
                    }
                    if found.isEmpty { throw Failure("That zip has no patch file inside.") }
                    choices = found
                    busy = nil
                    if found.count == 1 { apply(URL(fileURLWithPath: found[0].path)) }
                } else {
                    apply(file)
                }
            } catch {
                self.error = error.localizedDescription
                busy = nil
            }
        }
    }

    private func apply(_ patch: URL) {
        busy = "Patching..."
        error = nil
        let tag = patch.deletingPathExtension().lastPathComponent
        let out = Folders.patched.appendingPathComponent("\(rom.name) [\(tag)].\(rom.url.pathExtension)")
        Task {
            do {
                _ = try await PythonEngine.call(["op": "apply", "rom": rom.url.path, "patch": patch.path, "out": out.path])
                output = out
            } catch { self.error = error.localizedDescription }
            busy = nil
        }
    }
}

struct OneScreenView: View {
    let rom: Rom
    let patch: KnownPatch
    @State var theme = "heartgold"
    @State var output: URL?
    @State var log = ""
    @State var busy = false
    @State var error: String?

    var body: some View {
        Screen(title: patch.name) {
            Text(patch.blurb).foregroundStyle(Retro.dim)
            Heading(text: "Menu colours")
            Picker("Theme", selection: $theme) {
                ForEach(["classic", "heartgold", "soulsilver"], id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            Status(busy: busy ? "Patching... this can take a minute." : nil, error: error)
            if let output {
                Done(file: output, note: "In your emulator, show only the top screen.")
                DisclosureGroup("Patch log") {
                    Text(log).font(Retro.font(.caption2)).textSelection(.enabled)
                }
            } else {
                Button("Patch now") { run() }.buttonStyle(RetroButton(filled: true)).disabled(busy)
            }
            if let url = URL(string: patch.page) { Link("Project page ->", destination: url) }
        }
        .onAppear { if rom.code.hasPrefix("IPG") { theme = "soulsilver" } }
    }

    private func run() {
        busy = true
        error = nil
        let out = Folders.patched.appendingPathComponent("\(rom.name)-1screen.nds")
        Task {
            do {
                let reply = try await PythonEngine.call(["op": "hgss", "rom": rom.url.path, "out": out.path, "theme": theme])
                log = reply["log"] as? String ?? ""
                output = out
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

struct Done: View {
    let file: URL
    let note: String

    var body: some View {
        Text("DONE").font(Retro.font(.title, .heavy)).foregroundStyle(Retro.accent)
        Text(file.lastPathComponent).font(Retro.font(.footnote))
        ShareLink(item: file) { Text("Share / save") }.buttonStyle(RetroButton(filled: true))
        Text(note + " Also in Files > On My iPhone > ROMredo.").font(Retro.font(.caption)).foregroundStyle(Retro.dim)
    }
}
