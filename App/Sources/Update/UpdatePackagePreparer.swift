import CryptoKit
import Foundation
import SwitcherCore

/// 下载、解压、校验都通过后的新版。
struct PreparedUpdate: Sendable {
    let workFolder: URL
    let appURL: URL
    let bundleIdentifier: String?
    let signature: SignatureVerdict
}

enum UpdateInstallError: Error, Equatable {
    /// 下载安装包失败（网络 / 状态码），沿用检查更新的分类。
    case download(UpdateCheckError)
    case checksumMismatch
    case unzipFailed
    case appNotFound
    /// 解压出的 App 的 CFBundleVersion 与 latest.json 的 versionCode 不一致。
    case versionMismatch(expected: Int, found: Int?)
    case fileSystem
}

/// 下载 `downloadUrl` → 校验 sha256（如有）→ 用 ditto 解压 → 找到 .app → 核对版本号并读取 Bundle ID → 比对代码签名。
/// 准备好新包后，由 UpdateController 按策略安排自动替换并重启，或必要时退回访达手动安装。
struct UpdatePackagePreparer: Sendable {
    let downloader: any UpdateFileDownloading
    let userAgent: String

    func prepare(_ manifest: UpdateManifest) async throws -> PreparedUpdate {
        let folder = try Self.makeWorkFolder(versionCode: manifest.versionCode)
        do {
            return try await prepare(manifest, in: folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    private func prepare(_ manifest: UpdateManifest, in folder: URL) async throws -> PreparedUpdate {
        let zipURL = try await downloadZip(from: manifest.downloadURL, into: folder)
        try Task.checkCancellation()
        try Self.verifyChecksum(of: zipURL, expected: manifest.sha256)
        let extracted = folder.appendingPathComponent("extracted", isDirectory: true)
        try Self.createDirectory(at: extracted)
        try await Self.unzip(zipURL, to: extracted)
        try? FileManager.default.removeItem(at: zipURL)
        try Task.checkCancellation()
        let appURL = try Self.locateApp(in: extracted)
        let bundleIdentifier = try Self.verifyVersionAndReadBundleID(of: appURL, expected: manifest.versionCode)
        return PreparedUpdate(
            workFolder: folder,
            appURL: appURL,
            bundleIdentifier: bundleIdentifier,
            signature: CodeSignatureInspector.compareWithRunningApp(candidate: appURL)
        )
    }

    private static func createDirectory(at url: URL) throws {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw UpdateInstallError.fileSystem
        }
    }

    /// `~/Library/Caches/<bundle id>/Updates/<versionCode>/`，每次重新开始。放在 Caches 里不会触发「下载」文件夹的隐私授权。
    private static func makeWorkFolder(versionCode: Int) throws -> URL {
        let manager = FileManager.default
        guard let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            throw UpdateInstallError.fileSystem
        }
        let folder = caches
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "io.github.yinerx.suoying", isDirectory: true)
            .appendingPathComponent("Updates", isDirectory: true)
            .appendingPathComponent(String(versionCode), isDirectory: true)
        do {
            if manager.fileExists(atPath: folder.path) { try manager.removeItem(at: folder) }
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw UpdateInstallError.fileSystem
        }
        return folder
    }

    private func downloadZip(from url: URL, into folder: URL) async throws -> URL {
        let file: DownloadedFile
        do {
            file = try await downloader.download(UpdateRequests.download(url, userAgent: userAgent))
        } catch {
            throw UpdateInstallError.download(.network)
        }
        if let error = UpdateCheckError.classify(statusCode: file.statusCode) {
            try? FileManager.default.removeItem(at: file.fileURL)
            throw UpdateInstallError.download(error)
        }
        let destination = folder.appendingPathComponent("Suoying.zip")
        do {
            try FileManager.default.moveItem(at: file.fileURL, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: file.fileURL)
            throw UpdateInstallError.fileSystem
        }
        return destination
    }

    private static func verifyChecksum(of zipURL: URL, expected: String?) throws {
        guard expected != nil else { return }
        guard let data = try? Data(contentsOf: zipURL, options: .mappedIfSafe) else {
            throw UpdateInstallError.fileSystem
        }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if UpdateChecksum.verify(expected: expected, actualHex: actual) == .mismatch {
            throw UpdateInstallError.checksumMismatch
        }
    }

    /// 用系统自带的 `/usr/bin/ditto` 解压（与 CI 里 `ditto -c -k` 打包对应，保留签名所需的扩展属性）。
    private static func unzip(_ zipURL: URL, to destination: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-x", "-k", zipURL.path, destination.path]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in
                if finished.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: UpdateInstallError.unzipFailed)
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: UpdateInstallError.unzipFailed)
            }
        }
    }

    private static func locateApp(in folder: URL) throws -> URL {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        guard let app = items.first(where: { $0.pathExtension == "app" }) else {
            throw UpdateInstallError.appNotFound
        }
        return app
    }

    /// 直接读 Info.plist（不用 `Bundle(url:)`，它会按路径缓存），核对版本号并返回 Bundle ID。
    private static func verifyVersionAndReadBundleID(of appURL: URL, expected: Int) throws -> String? {
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw UpdateInstallError.appNotFound
        }
        let found = UpdateVersion.code(fromBundleVersion: plist["CFBundleVersion"] as? String)
        guard found == expected else { throw UpdateInstallError.versionMismatch(expected: expected, found: found) }
        return plist["CFBundleIdentifier"] as? String
    }
}
