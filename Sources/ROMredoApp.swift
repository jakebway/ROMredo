import SwiftUI

@main
struct ROMredoApp: App {
    @State var model = AppModel()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Retro.accent)
                .task { await selfTest() }
        }
    }

    @MainActor private func selfTest() async {
        guard ProcessInfo.processInfo.arguments.contains("-selftest") else { return }
        var bytes = [UInt8](repeating: 0, count: 0x8000)
        for (i, c) in "POKEMON HG".utf8.enumerated() { bytes[i] = c }
        for (i, c) in "IPKE".utf8.enumerated() { bytes[12 + i] = c }
        let tmp = FileManager.default.temporaryDirectory
        let rom = tmp.appendingPathComponent("Pokemon HeartGold (USA).nds")
        let patch = tmp.appendingPathComponent("t.ips")
        try? Data(bytes).write(to: rom)
        try? (Data("PATCH".utf8) + Data([0, 0, 0x40, 0, 2, 104, 105]) + Data("EOF".utf8)).write(to: patch)
        var report = ""
        do {
            _ = try await PythonEngine.call(["op": "apply", "rom": rom.path, "patch": patch.path,
                                             "out": tmp.appendingPathComponent("o.nds").path])
            report += "apply ok\n"
        } catch { report += "apply FAIL \(error.localizedDescription)\n" }
        do {
            _ = try await PythonEngine.call(["op": "hgss", "rom": rom.path, "out": tmp.appendingPathComponent("h.nds").path])
            report += "hgss ok\n"
        } catch { report += "hgss replied: \(error.localizedDescription)\n" }
        do {
            let r = try await PythonEngine.call(["op": "unpack", "path": rom.path, "folder": tmp.path])
            report += "unpack \(r)\n"
        } catch { report += "unpack replied: \(error.localizedDescription)\n" }
        model.insert(rom)
        try? await Task.sleep(for: .seconds(3))
        report += "console \(model.rom?.console ?? model.error ?? "nil")\n"
        let ports = try? await Ports.load(for: "Nintendo 64")
        report += "n64 ports \(ports?.ports.count ?? -1)\n"
        report += "known patches \(await KnownPatch.load().count)\n"
        try? report.write(to: Folders.documents.appendingPathComponent("selftest.txt"), atomically: true, encoding: .utf8)
    }
}
