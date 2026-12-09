import AppKit
import Foundation

/// Detects locally installed Steam games on macOS by inspecting Steam's VDF library folders
/// and `appmanifest_<id>.acf` files, and launches games via `steam://rungameid/<id>`.
enum LocalSteamService {
    static var defaultSteamAppsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Steam/steamapps", isDirectory: true)
    }

    static func installedAppIDs() -> Set<Int> {
        let fm = FileManager.default
        var folders: [URL] = [defaultSteamAppsDirectory]

        let vdfURL = defaultSteamAppsDirectory.appendingPathComponent("libraryfolders.vdf")
        if let vdfText = try? String(contentsOf: vdfURL, encoding: .utf8) {
            for path in parseLibraryFolderPaths(from: vdfText) {
                let steamApps = URL(fileURLWithPath: path, isDirectory: true)
                    .appendingPathComponent("steamapps", isDirectory: true)
                if !folders.contains(steamApps) {
                    folders.append(steamApps)
                }
            }
        }

        var installed: Set<Int> = []
        for folder in folders where fm.fileExists(atPath: folder.path) {
            guard let files = try? fm.contentsOfDirectory(atPath: folder.path) else { continue }
            for name in files where name.hasPrefix("appmanifest_") && name.hasSuffix(".acf") {
                let middle = name
                    .dropFirst("appmanifest_".count)
                    .dropLast(".acf".count)
                if let appID = Int(middle), appID > 0 {
                    installed.insert(appID)
                }
            }
        }
        return installed
    }

    @MainActor
    @discardableResult
    static func launch(appID: Int) -> Bool {
        guard let url = URL(string: "steam://rungameid/\(appID)") else { return false }
        return NSWorkspace.shared.open(url)
    }

    private static func parseLibraryFolderPaths(from vdf: String) -> [String] {
        var paths: [String] = []
        let pattern = #""path"\s+"([^"]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return paths }
        let nsText = vdf as NSString
        let matches = regex.matches(in: vdf, range: NSRange(location: 0, length: nsText.length))
        for match in matches where match.numberOfRanges >= 2 {
            let raw = nsText.substring(with: match.range(at: 1))
            let unescaped = raw.replacingOccurrences(of: #"\\"#, with: #"\"#)
            if !unescaped.isEmpty {
                paths.append(unescaped)
            }
        }
        return paths
    }
}
