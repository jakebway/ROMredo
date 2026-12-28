import Foundation
import Security

enum Secrets {
    static func get(_ key: String) -> String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrAccount as String: key, kSecReturnData as String: true]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data {
            return String(decoding: data, as: UTF8.self)
        }
        return ""
    }

    static func set(_ key: String, _ value: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return }
        var add = base
        add[kSecValueData as String] = Data(clean.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// Keys are only ever sent to the host they belong to, including after redirects.
private final class DropKeyOnRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        var next = request
        if next.url?.host != task.originalRequest?.url?.host {
            next.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(next)
    }
}

enum Net {
    static func request(_ url: URL, method: String = "GET", body: [String: Any]? = nil) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("ROMredo", forHTTPHeaderField: "User-Agent")
        var key = ""
        if url.host == "api.github.com" {
            r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            key = Secrets.get("github")
        } else if url.host == "romhackplaza.org" {
            key = Secrets.get("plaza")
        }
        if !key.isEmpty && url.scheme == "https" {
            r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
        if let body { r.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        return r
    }

    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode >= 300 else { return }
        let host = http.url?.host ?? "server"
        switch http.statusCode {
        case 401: throw Failure("\(host) refused the key. Check it in Settings.")
        case 403, 429: throw Failure("\(host) says no for now (rate limit or missing permission). A key in Settings raises the limit.")
        case 404: throw Failure("Not found on \(host).")
        default: throw Failure("\(host) answered \(http.statusCode).")
        }
    }

    static func data(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request, delegate: DropKeyOnRedirect())
        try check(response)
        return data
    }

    static func json(_ url: URL) async throws -> Any {
        try JSONSerialization.jsonObject(with: try await data(request(url)))
    }

    static func download(_ url: URL, name: String) async throws -> URL {
        guard url.scheme == "https" else { throw Failure("Only https downloads are allowed.") }
        let (temp, response) = try await URLSession.shared.download(for: request(url), delegate: DropKeyOnRedirect())
        try check(response)
        var file = (name as NSString).lastPathComponent
        if (file as NSString).pathExtension.isEmpty, let suggested = response.suggestedFilename {
            file = (suggested as NSString).lastPathComponent
        }
        if file.isEmpty || file == ".." || file == "." { file = "download" }
        let dest = Folders.scratch().appendingPathComponent(file)
        try FileManager.default.moveItem(at: temp, to: dest)
        return dest
    }

    static func github(_ path: String) -> URL { URL(string: "https://api.github.com/" + path)! }

    static func query(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    /// "owner/name" for a github.com address.
    static func slug(_ repo: String) -> String? {
        guard let url = URL(string: repo), url.host == "github.com" else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2 else { return nil }
        return parts[0] + "/" + parts[1].replacingOccurrences(of: ".git", with: "")
    }

    struct Asset: Identifiable {
        let name: String
        let release: String
        let url: URL
        let size: Int
        var id: URL { url }
    }

    static func releaseAssets(_ slug: String, extensions: [String]) async throws -> [Asset] {
        let releases = try await json(github("repos/\(slug)/releases?per_page=8")) as? [[String: Any]] ?? []
        return releases.flatMap { release -> [Asset] in
            let tag = release["tag_name"] as? String ?? ""
            return (release["assets"] as? [[String: Any]] ?? []).compactMap { a in
                guard let name = a["name"] as? String,
                      extensions.contains((name as NSString).pathExtension.lowercased()),
                      let link = a["browser_download_url"] as? String, let url = URL(string: link) else { return nil }
                return Asset(name: name, release: tag, url: url, size: a["size"] as? Int ?? 0)
            }
        }
    }
}
