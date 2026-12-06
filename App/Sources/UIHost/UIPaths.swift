import Foundation

/// nsh 界面用到的目录与文件。
///
/// - Application Support/io.github.yinerx.suoying/
///   - ui-dev/      开发目录：`tools/install-ui-dev.sh` 写的源码包（只有 Debug 构建读）
///   - ui/          已安装的签名包 `current.nshpkg`（+ 版本 `current.json`）、上一版 `previous.*`（回滚用）、
///                  信任状态 `trust/`、包内资源 `assets/`
/// - Caches/io.github.yinerx.suoying/nsh/   界面的 `${dataDir}`：缩略图、图标文件
/// - Suoying.app/Contents/Resources/ui/     随 App 签名的兜底包（版本在 `build.json`）；`ui-root.pub` 是签名包的根公钥
enum UIPaths {
    private static let bundleID = "io.github.yinerx.suoying"

    private static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(bundleID, isDirectory: true)
    }

    static var developmentDirectory: URL { applicationSupport.appendingPathComponent("ui-dev", isDirectory: true) }
    static var developmentBundle: URL { developmentDirectory.appendingPathComponent("bundle.js") }
    static var developmentInfo: URL { developmentDirectory.appendingPathComponent("build.json") }

    static var installedDirectory: URL { applicationSupport.appendingPathComponent("ui", isDirectory: true) }
    static var installedPackage: URL { installedDirectory.appendingPathComponent("current.nshpkg") }
    static var installedInfo: URL { installedDirectory.appendingPathComponent("current.json") }
    static var previousPackage: URL { installedDirectory.appendingPathComponent("previous.nshpkg") }
    static var previousInfo: URL { installedDirectory.appendingPathComponent("previous.json") }
    static var incomingPackage: URL { installedDirectory.appendingPathComponent("incoming.nshpkg") }
    static var trustDirectory: URL { installedDirectory.appendingPathComponent("trust", isDirectory: true) }
    static var packageAssets: URL { installedDirectory.appendingPathComponent("assets", isDirectory: true) }

    static var bundledBundle: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("ui", isDirectory: true).appendingPathComponent("bundle.js")
    }

    static var bundledInfo: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("ui", isDirectory: true).appendingPathComponent("build.json")
    }

    /// 签名包的根公钥（`nsh keygen` 的 `.pub`，base64）。没有就不加载签名包。
    static var rootPublicKey: String? {
        guard let url = Bundle.main.url(forResource: "ui-root", withExtension: "pub"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return nil }
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }

    static var dataDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("nsh", isDirectory: true)
    }

    static func exists(_ url: URL?) -> Bool {
        guard let url else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }
}
