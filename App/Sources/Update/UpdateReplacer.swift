import Foundation
import SwitcherCore

/// 将替换脚本写入工作目录，并以脱离当前进程的独立进程启动，等待本进程退出后完成替换与重启。
enum UpdateReplacer {
    static func scheduleReplaceAndRelaunch(
        replacing targetAppURL: URL,
        with stagedAppURL: URL,
        workFolder: URL,
        pid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) throws {
        let scriptURL = workFolder.appendingPathComponent("install.sh")
        let body = UpdateInstallScript.make(
            pid: pid,
            targetAppPath: targetAppURL.path,
            stagedAppPath: stagedAppURL.path,
            workDirectoryPath: workFolder.path
        )
        try body.write(to: scriptURL, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        process.arguments = ["/bin/bash", scriptURL.path]
        process.currentDirectoryURL = workFolder
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}
