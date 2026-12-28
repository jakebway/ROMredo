import SwiftUI
import Observation

struct Rom: Equatable {
    var url: URL
    var console: String
    var title: String
    var code: String
    var crc32: String
    var sha1: String
    var size: Int

    var name: String { url.deletingPathExtension().lastPathComponent }

    /// The file name without region and revision tags: what people search for.
    var searchName: String {
        name.replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}

enum Folders {
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let patched = make(documents.appendingPathComponent("Patched"))
    static let ipas = make(documents.appendingPathComponent("IPAs"))
    static let work = make(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("work"))

    static func make(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// An empty folder of its own for one download or unpack.
    static func scratch() -> URL { make(work.appendingPathComponent(UUID().uuidString)) }
}

@MainActor @Observable
final class AppModel {
    var rom: Rom?
    var busy: String?
    var error: String?

    static let romTypes = ["nds", "dsi", "srl", "ids", "gba", "gb", "gbc", "nes", "fds", "unf", "unif",
                           "sfc", "smc", "fig", "swc", "z64", "n64", "v64", "ndd", "vb", "vboy",
                           "gcm", "tgc", "wbfs", "wad", "iso", "rvz", "wia", "gcz", "ciso",
                           "3ds", "3dz", "cci", "cxi", "cia", "nsp", "xci", "nro", "nca", "nso"]

    func insert(_ picked: URL) {
        busy = "Reading cartridge..."
        error = nil
        Task {
            do {
                let slot = Folders.work.appendingPathComponent("rom")
                try? FileManager.default.removeItem(at: slot)
                _ = Folders.make(slot)
                var url = slot.appendingPathComponent(picked.lastPathComponent)
                try FileManager.default.moveItem(at: picked, to: url)
                if url.pathExtension.lowercased() == "zip" {
                    let reply = try await PythonEngine.call([
                        "op": "unpack", "path": url.path, "folder": slot.appendingPathComponent("zip").path,
                        "exts": Self.romTypes.map { "." + $0 }])
                    guard let first = (reply["files"] as? [[String: String]])?.first, let path = first["path"] else {
                        throw Failure("That zip has no Nintendo ROM inside.")
                    }
                    url = URL(fileURLWithPath: path)
                }
                let info = try await PythonEngine.call(["op": "identify", "path": url.path])
                rom = Rom(url: url,
                          console: info["console"] as? String ?? "Unknown",
                          title: info["title"] as? String ?? "",
                          code: info["code"] as? String ?? "",
                          crc32: info["crc32"] as? String ?? "",
                          sha1: info["sha1"] as? String ?? "",
                          size: info["size"] as? Int ?? 0)
            } catch {
                self.error = error.localizedDescription
            }
            busy = nil
        }
    }

    func eject() {
        try? FileManager.default.removeItem(at: Folders.work)
        _ = Folders.make(Folders.work)
        rom = nil
        error = nil
    }
}
