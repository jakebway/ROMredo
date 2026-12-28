import SwiftUI

/// Starts recomp.yml in the user's ROMredo repo, waits, and brings the IPA back.
/// Nothing from the phone is uploaded: these ports take the game file inside the finished app.
struct PortView: View {
    let port: Port
    @Environment(\.scenePhase) var phase
    @State var assets: [Net.Asset] = []
    @State var checked = false
    @State var ipa: URL?
    @State var busy: String?
    @State var error: String?
    @State var runPage: URL?
    @State var watching: Task<Void, Never>?

    private var pendingKey: String { "build." + (port.padmint?.id ?? "") }
    private var pending: String? { UserDefaults.standard.string(forKey: pendingKey) }

    var body: some View {
        Screen(title: port.name) {
            Text(port.game).font(Retro.font(.headline, .bold))
            Text(port.about).foregroundStyle(Retro.dim)

            if let pad = port.padmint { builder(pad) }
            Status(busy: busy, error: error)
            if let runPage { Link("Watch the build ->", destination: runPage) }
            if let ipa {
                Text("IPA READY").font(Retro.font(.title2, .heavy)).foregroundStyle(Retro.accent)
                ShareLink(item: ipa) { Text("Send to FlareStore") }.buttonStyle(RetroButton(filled: true))
                Text("After installing, add your own ROM inside the game.")
                    .font(Retro.font(.caption)).foregroundStyle(Retro.dim)
            }

            Heading(text: "Ready-made IPAs from the project")
            if !checked {
                Text("Checking...").foregroundStyle(Retro.dim)
            } else if assets.isEmpty {
                Text("None published.").foregroundStyle(Retro.dim)
            }
            ForEach(assets) { asset in
                Button { fetch(asset) } label: {
                    Row(title: asset.name, detail: asset.release + "  " +
                        ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file), badge: "GET")
                }
                .disabled(busy != nil)
            }
            if let url = URL(string: port.id) { Link("Project page ->", destination: url) }
        }
        .task {
            if let slug = Net.slug(port.id) {
                do { assets = try await Net.releaseAssets(slug, extensions: ["ipa"]) }
                catch { self.error = error.localizedDescription }
            }
            checked = true
        }
        .onAppear { resume() }
        .onDisappear { watching?.cancel() }
        .onChange(of: phase) { _, new in if new == .active { resume() } }
    }

    @ViewBuilder private func builder(_ pad: PadGame) -> some View {
        if !pad.github {
            Text("This one can only be built on a Mac. See the project page.").foregroundStyle(Retro.dim)
        } else if pad.private {
            Text("This port must be built in a private repo, so it is off for a public one. See the project page.")
                .foregroundStyle(Retro.dim)
        } else if Secrets.get("github").isEmpty {
            NavigationLink("Add GitHub key to build") { SettingsView() }.buttonStyle(RetroButton(filled: true))
        } else {
            Button("Build IPA") { build(pad) }.buttonStyle(RetroButton(filled: true)).disabled(busy != nil)
            Text("Runs on GitHub's Mac. Often 15 minutes or more. You can leave and come back.")
                .font(Retro.font(.caption)).foregroundStyle(Retro.dim)
        }
    }

    private func build(_ pad: PadGame) {
        let request = String(UUID().uuidString.prefix(8))
        busy = "Starting the build..."
        error = nil
        ipa = nil
        Task {
            do {
                let url = Net.github("repos/\(Settings.repo)/actions/workflows/recomp.yml/dispatches")
                _ = try await Net.data(Net.request(url, method: "POST",
                    body: ["ref": "main", "inputs": ["game": pad.id, "request": request]]))
                UserDefaults.standard.set(request, forKey: pendingKey)
                busy = nil
                resume()
            } catch {
                self.error = error.localizedDescription
                busy = nil
            }
        }
    }

    private func resume() {
        guard let request = pending, ipa == nil else { return }
        watching?.cancel()
        watching = Task { await watch(request) }
    }

    private func watch(_ request: String) async {
        busy = "Building on GitHub..."
        error = nil
        var misses = 0
        while !Task.isCancelled {
            do {
                let runs = try await Net.json(Net.github(
                    "repos/\(Settings.repo)/actions/workflows/recomp.yml/runs?per_page=30")) as? [String: Any]
                let run = (runs?["workflow_runs"] as? [[String: Any]] ?? [])
                    .first { ($0["display_title"] as? String ?? "").hasSuffix(request) }
                if let run, let id = run["id"] as? Int {
                    runPage = (run["html_url"] as? String).flatMap(URL.init(string:))
                    if run["status"] as? String == "completed" {
                        if run["conclusion"] as? String != "success" {
                            UserDefaults.standard.removeObject(forKey: pendingKey)
                            throw Failure("The build failed. Open it to see why.")
                        }
                        try await collect(id)
                        busy = nil
                        return
                    }
                } else {
                    misses += 1
                    if misses > 20 {
                        UserDefaults.standard.removeObject(forKey: pendingKey)
                        throw Failure("GitHub never started the build. Check Actions in your repo.")
                    }
                }
                try await Task.sleep(for: .seconds(run == nil ? 6 : 30))
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                self.error = error.localizedDescription
                busy = nil
                return
            }
        }
    }

    private func collect(_ run: Int) async throws {
        busy = "Downloading the IPA..."
        let reply = try await Net.json(Net.github("repos/\(Settings.repo)/actions/runs/\(run)/artifacts")) as? [String: Any]
        guard let artifact = (reply?["artifacts"] as? [[String: Any]])?.first,
              artifact["expired"] as? Bool != true,
              let link = artifact["archive_download_url"] as? String, let url = URL(string: link) else {
            UserDefaults.standard.removeObject(forKey: pendingKey)
            throw Failure("The IPA expired (GitHub keeps it one day). Build again.")
        }
        let zip = try await Net.download(url, name: "build.zip")
        let reply2 = try await PythonEngine.call(["op": "unpack", "path": zip.path,
                                                  "folder": Folders.scratch().path, "exts": [".ipa"]])
        guard let path = (reply2["files"] as? [[String: String]])?.first?["path"] else {
            throw Failure("The build finished but held no IPA.")
        }
        ipa = try keep(URL(fileURLWithPath: path))
        UserDefaults.standard.removeObject(forKey: pendingKey)
        try? FileManager.default.removeItem(at: zip)
    }

    private func keep(_ file: URL) throws -> URL {
        let dest = Folders.ipas.appendingPathComponent(file.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: file, to: dest)
        return dest
    }

    private func fetch(_ asset: Net.Asset) {
        busy = "Downloading \(asset.name)..."
        error = nil
        Task {
            do { ipa = try keep(try await Net.download(asset.url, name: asset.name)) }
            catch { self.error = error.localizedDescription }
            busy = nil
        }
    }
}
