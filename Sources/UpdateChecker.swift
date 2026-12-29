import AppKit
import Foundation

struct ReleaseInfo {
    let tagName: String
    let version: String
    let htmlURL: URL
    let downloadURL: URL?
    let fileName: String?
    let notes: String
}

enum UpdateCheckResult {
    case upToDate(current: String)
    case updateAvailable(ReleaseInfo)
    case failed(String)
}

final class UpdateChecker {
    static let repo = "FerumXL/battwatch"
    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.4.0"
    }

    private var activeTask: URLSessionDataTask?

    private struct GHRelease: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
        let assets: [GHAsset]?
    }

    private struct GHAsset: Decodable {
        let name: String
        let browser_download_url: String
    }

    func checkForUpdates(completion: @escaping (UpdateCheckResult) -> Void) {
        activeTask?.cancel()
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else {
            completion(.failed("Invalid URL"))
            return
        }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("BattWatch/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")

        let task = URLSession.shared.dataTask(with: req) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failed(error.localizedDescription))
                    return
                }
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                      let data = data,
                      let rel = try? JSONDecoder().decode(GHRelease.self, from: data),
                      let htmlURL = URL(string: rel.html_url)
                else {
                    completion(.failed("Bad GitHub response"))
                    return
                }

                let remoteVer = Self.normalizeVersion(rel.tag_name)
                let localVer = Self.normalizeVersion(Self.currentVersion)

                if Self.compareVersions(remoteVer, localVer) > 0 {
                    let (dlURL, fileName) = Self.pickInstallerURL(from: rel, version: remoteVer)
                    let info = ReleaseInfo(
                        tagName: rel.tag_name,
                        version: remoteVer,
                        htmlURL: htmlURL,
                        downloadURL: dlURL,
                        fileName: fileName,
                        notes: rel.body ?? ""
                    )
                    completion(.updateAvailable(info))
                } else {
                    completion(.upToDate(current: localVer))
                }
            }
        }
        activeTask = task
        task.resume()
    }

    func downloadAndOpenInstaller(for info: ReleaseInfo, completion: @escaping (Result<URL, Error>) -> Void) {
        guard let downloadURL = info.downloadURL else {
            NSWorkspace.shared.open(info.htmlURL)
            completion(.failure(NSError(domain: "BattWatchUpdate", code: 1, userInfo: [NSLocalizedDescriptionKey: "No direct installer URL"])))
            return
        }

        var req = URLRequest(url: downloadURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        req.setValue("BattWatch/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")

        let task = URLSession.shared.downloadTask(with: req) { tempURL, response, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let tempURL = tempURL
            else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "BattWatchUpdate", code: 2, userInfo: [NSLocalizedDescriptionKey: "Download failed"])))
                }
                return
            }

            let fm = FileManager.default
            let downloadsDir = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let fileName = info.fileName ?? downloadURL.lastPathComponent
            let destURL = downloadsDir.appendingPathComponent(fileName)

            do {
                let attrs = try fm.attributesOfItem(atPath: tempURL.path)
                let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                guard fileSize > 100_000 else {
                    throw NSError(domain: "BattWatchUpdate", code: 3, userInfo: [NSLocalizedDescriptionKey: "Downloaded file too small"])
                }

                // Basic header check for .pkg ('xar!')
                if fileName.lowercased().hasSuffix(".pkg") {
                    let handle = try FileHandle(forReadingFrom: tempURL)
                    let header = handle.readData(ofLength: 4)
                    try? handle.close()
                    guard header == Data("xar!".utf8) else {
                        throw NSError(domain: "BattWatchUpdate", code: 4, userInfo: [NSLocalizedDescriptionKey: "Invalid PKG signature"])
                    }
                }

                if fm.fileExists(atPath: destURL.path) {
                    try fm.removeItem(at: destURL)
                }
                try fm.moveItem(at: tempURL, to: destURL)

                DispatchQueue.main.async {
                    NSWorkspace.shared.open(destURL)
                    completion(.success(destURL))
                }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
        task.resume()
    }

    private static func pickInstallerURL(from rel: GHRelease, version: String) -> (URL?, String?) {
        // 1. Prefer universal .pkg, then any .pkg, then universal .dmg, then any .dmg asset
        if let assets = rel.assets, !assets.isEmpty {
            let preferredChecks: [(GHAsset) -> Bool] = [
                { $0.name.lowercased().contains("universal") && $0.name.lowercased().hasSuffix(".pkg") },
                { $0.name.lowercased().hasSuffix(".pkg") },
                { $0.name.lowercased().contains("universal") && $0.name.lowercased().hasSuffix(".dmg") },
                { $0.name.lowercased().hasSuffix(".dmg") },
            ]
            for check in preferredChecks {
                if let asset = assets.first(where: check), let u = URL(string: asset.browser_download_url) {
                    return (u, asset.name)
                }
            }
        }

        // 2. Fallback: extract direct repo raw link from release body (prefers universal .pkg)
        if let body = rel.body {
            let patterns = [
                #"https://github\.com/FerumXL/battwatch/raw/[^\s\)\]]*universal[^\s\)\]]*\.pkg"#,
                #"https://github\.com/FerumXL/battwatch/raw/[^\s\)\]]+\.pkg"#,
                #"https://github\.com/FerumXL/battwatch/raw/[^\s\)\]]*universal[^\s\)\]]*\.dmg"#,
                #"https://github\.com/FerumXL/battwatch/raw/[^\s\)\]]+\.dmg"#,
            ]
            for p in patterns {
                if let m = firstMatch(in: body, pattern: p), let u = URL(string: m) {
                    return (u, u.lastPathComponent)
                }
            }
        }

        // 3. Convention fallback (Universal binary)
        let name = "BattWatch-\(version)-macOS-universal.pkg"
        return (URL(string: "https://github.com/\(repo)/raw/main/releases/\(name)"), name)
    }

    private static func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let r = Range(match.range, in: text)
        else { return nil }
        return String(text[r])
    }

    private static func normalizeVersion(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: #"^v"#, with: "", options: .regularExpression)
    }

    static func compareVersions(_ lhs: String, _ rhs: String) -> Int {
        let lp = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let rp = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(lp.count, rp.count)
        for i in 0..<count {
            let a = i < lp.count ? lp[i] : 0
            let b = i < rp.count ? rp[i] : 0
            if a != b { return a > b ? 1 : -1 }
        }
        return 0
    }
}
