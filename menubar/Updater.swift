import Foundation
import CryptoKit

/// GitHub Release 更新信息。
struct UpdateInfo {
    let version: String       // 如 "v1.3.0"
    let name: String          // Release 标题
    let body: String          // Release 说明
    let zipURL: URL           // update-*.zip 下载地址
    let sha256: String?       // "sha256:<hex>"
}

/// 更新检查 + 下载 + 校验 + 安装（GitHub Releases API，无认证）。
///
/// 流程：checkForUpdates 对比版本 → downloadAndInstall 下载 update.zip
/// → sha256 校验 → ditto 解压 → 运行 update_install.sh（替换组件并重启）。
final class Updater: NSObject, URLSessionDownloadDelegate {

    private static let apiURL = URL(string: "https://api.github.com/repos/JackthinShin/LivePanoWallpaper/releases/latest")!

    /// 当前本地版本（PanoControl Info.plist）。
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    /// 语义化版本比较：a>b→1，a<b→-1，相等→0。容忍 `v` 前缀与不同段数。
    static func compareVersion(_ a: String, _ b: String) -> Int {
        func nums(_ s: String) -> [Int] {
            s.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                .split(separator: ".").compactMap { Int($0) }
        }
        let an = nums(a), bn = nums(b)
        for i in 0..<max(an.count, bn.count) {
            let x = i < an.count ? an[i] : 0
            let y = i < bn.count ? bn[i] : 0
            if x != y { return x > y ? 1 : -1 }
        }
        return 0
    }

    /// 检查 GitHub 最新 Release。有更新返回 UpdateInfo，无更新/网络失败返回 nil。
    static func checkForUpdates(completion: @escaping (UpdateInfo?) -> Void) {
        var req = URLRequest(url: apiURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("LivePanoWallpaper-Updater", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, error in
            guard error == nil, let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async { completion(nil) }; return
            }
            guard let tag = json["tag_name"] as? String,
                  let assets = json["assets"] as? [[String: Any]] else {
                DispatchQueue.main.async { completion(nil) }; return
            }
            // 找 update-*.zip 预编译更新包
            let asset = assets.first {
                let n = ($0["name"] as? String ?? "").lowercased()
                return n.hasPrefix("update-") && n.hasSuffix(".zip")
            }
            guard let asset,
                  let urlStr = asset["browser_download_url"] as? String,
                  let zipURL = URL(string: urlStr) else {
                DispatchQueue.main.async { completion(nil) }; return
            }
            let info = UpdateInfo(
                version: tag,
                name: json["name"] as? String ?? tag,
                body: json["body"] as? String ?? "",
                zipURL: zipURL,
                sha256: asset["digest"] as? String)
            DispatchQueue.main.async { completion(info) }
        }.resume()
    }

    // MARK: - 下载 + 安装

    private var downloadTask: URLSessionDownloadTask?
    private var progressHandler: ((Double) -> Void)?
    private var completionHandler: ((Result<URL, Error>) -> Void)?
    private var expectedSHA256: String?
    private let session: URLSession

    override init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
        super.init()
    }

    /// 下载更新包 → 校验 → 解压 → 运行 update_install.sh。
    /// completion: (成功, 消息)。
    func downloadAndInstall(_ info: UpdateInfo,
                            progress: @escaping (Double) -> Void,
                            completion: @escaping (Bool, String) -> Void) {
        progressHandler = progress
        completionHandler = { [weak self] result in
            switch result {
            case .success(let dir): self?.runInstallScript(dir, completion: completion)
            case .failure(let e):   completion(false, e.localizedDescription)
            }
        }
        expectedSHA256 = info.sha256
        var req = URLRequest(url: info.zipURL)
        req.setValue("LivePanoWallpaper-Updater", forHTTPHeaderField: "User-Agent")
        downloadTask = session.downloadTask(with: req)
        downloadTask?.resume()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // 1. sha256 校验
        if let hex = expectedSHA256?.replacingOccurrences(of: "sha256:", with: ""),
           let data = try? Data(contentsOf: location) {
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest.lowercased() == hex.lowercased() else {
                completionHandler?(.failure(NSError(domain: "Update", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "下载文件校验失败（sha256 不匹配）"])))
                return
            }
        }
        // 2. ditto 解压到临时目录
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lpw-update-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        } catch { completionHandler?(.failure(error)); return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = ["-x", "-k", location.path, tmp.path]
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else {
                completionHandler?(.failure(NSError(domain: "Update", code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "更新包解压失败"])))
                return
            }
            completionHandler?(.success(tmp))
        } catch { completionHandler?(.failure(error)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 {
            progressHandler?(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        }
    }

    private func runInstallScript(_ dir: URL, completion: @escaping (Bool, String) -> Void) {
        let script = dir.appendingPathComponent("update_install.sh")
        guard FileManager.default.fileExists(atPath: script.path) else {
            completion(false, "更新包缺少安装脚本")
            return
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = [script.path]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            completion(proc.terminationStatus == 0,
                       proc.terminationStatus == 0 ? "更新完成" : "更新脚本执行失败")
        } catch { completion(false, error.localizedDescription) }
    }
}
