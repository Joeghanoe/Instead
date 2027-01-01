import AppKit
import Foundation
import Observation

public struct ReleaseInfo: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let notes: String
    public let htmlURL: URL
    public let zipDownloadURL: URL?

    public init(version: String, tagName: String, notes: String, htmlURL: URL, zipDownloadURL: URL?) {
        self.version = version
        self.tagName = tagName
        self.notes = notes
        self.htmlURL = htmlURL
        self.zipDownloadURL = zipDownloadURL
    }
}

public enum SemVer {
    /// Returns true if `candidate` is strictly newer than `current` (e.g. "v1.1.0" > "1.0.0").
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = parse(candidate)
        let b = parse(current)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv {
                return av > bv
            }
        }
        return false
    }

    public static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("v") || trimmed.hasPrefix("V") ? String(trimmed.dropFirst()) : trimmed
    }

    private static func parse(_ raw: String) -> [Int] {
        let clean = normalize(raw).split(separator: "-").first.map(String.init) ?? normalize(raw)
        return clean.split(separator: ".").map { Int($0) ?? 0 }
    }
}

@MainActor
@Observable
final class UpdateManager {
    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case updateAvailable(ReleaseInfo)
        case installing
        case failed(String)
    }

    static let repoSlug = "Joeghanoe/Instead"
    private static let checkInterval: TimeInterval = 24 * 60 * 60 // once per day
    private static let lastCheckKey = "Instead.lastUpdateCheck"

    var status: Status = .idle
    var lastCheckedAt: Date? = UserDefaults.standard.object(forKey: UpdateManager.lastCheckKey) as? Date

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    var availableRelease: ReleaseInfo? {
        if case .updateAvailable(let info) = status {
            return info
        }
        return nil
    }

    private var dailyTimer: Timer?

    func startPeriodicChecks() {
        stopPeriodicChecks()

        // Check shortly after launch if more than 24h since last check (or never checked).
        let shouldCheckNow: Bool
        if let last = lastCheckedAt {
            shouldCheckNow = Date().timeIntervalSince(last) >= Self.checkInterval
        } else {
            shouldCheckNow = true
        }

        if shouldCheckNow {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                await self?.checkForUpdates(userInitiated: false)
            }
        }

        dailyTimer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.checkForUpdates(userInitiated: false)
            }
        }
        if let dailyTimer {
            RunLoop.main.add(dailyTimer, forMode: .common)
        }
    }

    func stopPeriodicChecks() {
        dailyTimer?.invalidate()
        dailyTimer = nil
    }

    func checkForUpdates(userInitiated: Bool) async {
        if case .checking = status { return }
        if case .installing = status { return }

        if userInitiated {
            status = .checking
        }

        let current = currentVersion
        let endpoint = URL(string: "https://api.github.com/repos/\(Self.repoSlug)/releases/latest")!
        var request = URLRequest(url: endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Instead/\(current)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                if userInitiated { status = .failed("Invalid server response.") }
                return
            }

            let now = Date()
            lastCheckedAt = now
            UserDefaults.standard.set(now, forKey: Self.lastCheckKey)

            if http.statusCode == 404 {
                // No releases published yet.
                status = .upToDate
                return
            }
            guard (200...299).contains(http.statusCode) else {
                if userInitiated { status = .failed("GitHub returned HTTP \(http.statusCode).") }
                return
            }

            let decoded = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let version = SemVer.normalize(decoded.tag_name)
            let zipAsset = decoded.assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })
            let releaseURL = URL(string: decoded.html_url) ?? URL(string: "https://github.com/\(Self.repoSlug)/releases")!
            let zipURL = zipAsset.flatMap { URL(string: $0.browser_download_url) }

            let info = ReleaseInfo(
                version: version,
                tagName: decoded.tag_name,
                notes: decoded.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                htmlURL: releaseURL,
                zipDownloadURL: zipURL
            )

            if SemVer.isNewer(version, than: current) {
                status = .updateAvailable(info)
            } else {
                status = .upToDate
            }
        } catch {
            if userInitiated {
                status = .failed(error.localizedDescription)
            }
        }
    }

    func installAvailableUpdate() async {
        guard let release = availableRelease else { return }

        let bundlePath = Bundle.main.bundlePath
        guard bundlePath.hasSuffix(".app"), let zipURL = release.zipDownloadURL else {
            NSWorkspace.shared.open(release.htmlURL)
            return
        }

        status = .installing

        do {
            let (downloadedURL, response) = try await URLSession.shared.download(from: zipURL)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                status = .failed("Download failed (HTTP \(http.statusCode)).")
                return
            }

            let stagingDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("Instead-update-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

            let zipCopy = stagingDir.appendingPathComponent("Instead.zip")
            try FileManager.default.moveItem(at: downloadedURL, to: zipCopy)

            // Unzip with ditto to preserve macOS bundle metadata & code signatures.
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zipCopy.path, stagingDir.path]
            try unzip.run()
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else {
                status = .failed("Failed to extract update archive.")
                return
            }

            let extractedApp = stagingDir.appendingPathComponent("Instead.app")
            guard FileManager.default.fileExists(atPath: extractedApp.path) else {
                status = .failed("Update archive did not contain Instead.app.")
                return
            }

            // Launch a tiny detached shell script to swap the bundle after this process exits and relaunch.
            let pid = ProcessInfo.processInfo.processIdentifier
            let script = """
            while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
            rm -rf "$1"
            cp -R "$2" "$1"
            xattr -dr com.apple.quarantine "$1" 2>/dev/null || true
            touch "$1"
            open "$1"
            rm -rf "$3"
            """

            let updater = Process()
            updater.executableURL = URL(fileURLWithPath: "/bin/sh")
            updater.arguments = ["-c", script, "instead-updater", bundlePath, extractedApp.path, stagingDir.path]
            try updater.run()

            NSApp.terminate(nil)
        } catch {
            status = .failed("Update failed: \(error.localizedDescription)")
        }
    }

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
        let assets: [Asset]

        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
    }
}
