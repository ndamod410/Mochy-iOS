// Mochy Custom (NDAMOD): cập nhật trong app từ kho của bản mod. Phần tải và xác minh dựa trên Updater.swift © HGPhutJB (pucpucpuc), GPL-3.0.
// `Updater`, `UpdateConfig` và `BuildGuard` của bản gốc được giữ nguyên, không sửa.
import Foundation
import UIKit
import Security

enum ModUpdateConfig {
    static let appId = "com.puc.mochy.nda.mod"
    static let releasesPage = "https://github.com/ndamod410/Mochy-iOS/releases"
    static let stableManifest = "https://github.com/ndamod410/Mochy-iOS/releases/latest/download/update.json"
    static let devManifest = "https://github.com/ndamod410/Mochy-iOS/releases/download/dev/update.json"
    static let downloadPathPrefix = "/ndamod410/Mochy-iOS/releases/download/"
    static let maxDownloadBytes: Int64 = 80 * 1024 * 1024
    static let maxManifestBytes = 256 * 1024
    static let checkInterval: TimeInterval = 6 * 3600

    /// Khoá công khai do build.sh gắn vào Info.plist khi CI có secret UPDATE_SIGNING_KEY; rỗng nếu bản phát hành không ký.
    static var publicKeyBase64: String {
        return (Bundle.main.object(forInfoDictionaryKey: "ModUpdatePublicKey") as? String) ?? ""
    }

    static func verifySignature(data: Data, signature: Data) -> Bool {
        guard let keyData = Data(base64Encoded: publicKeyBase64) else { return false }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: 256
        ]
        var keyError: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(keyData as CFData, attributes as CFDictionary, &keyError) else { return false }
        var verifyError: Unmanaged<CFError>?
        return SecKeyVerifySignature(key, .ecdsaSignatureMessageX962SHA256, data as CFData, signature as CFData, &verifyError)
    }

    static func isTrustedDownload(url: URL, name: String, size: Int64, sha256: String) -> Bool {
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == "github.com" else { return false }
        guard url.path.lowercased().hasPrefix(downloadPathPrefix.lowercased()) else { return false }
        guard url.lastPathComponent == name else { return false }
        guard size > 0 && size <= maxDownloadBytes else { return false }
        guard sha256.range(of: "^[0-9a-fA-F]{64}$", options: .regularExpression) != nil else { return false }
        guard name.range(of: "^[A-Za-z0-9._-]{1,100}$", options: .regularExpression) != nil else { return false }
        let lower = name.lowercased()
        return lower.hasSuffix(".deb") || lower.hasSuffix(".ipa")
    }
}

/// Kiểm tra và tải bản cập nhật Mochy Custom. Chỉ HTTPS trên GitHub; kiểm chữ ký (khi có khoá), kích thước, SHA-256 và số build.
/// Không tự cài: người dùng mở tệp đã xác minh bằng Sileo / ESign.
final class ModUpdater: NSObject, URLSessionDownloadDelegate {
    static let shared = ModUpdater()

    private(set) var available: UpdateInfo?
    private(set) var isChecking = false
    private(set) var lastMessage = ""
    private(set) var lastCheck: Date?
    private(set) var lastCheckWasManual = false

    private var recheckRequested = false
    private var activeFile: UpdateFile?
    private var progressHandler: ((Double) -> Void)?
    private var completionHandler: ((Result<URL, UpdateError>) -> Void)?
    private var downloadTask: URLSessionDownloadTask?
    private var abortReason: String?

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private lazy var downloadSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 900
        return URLSession(configuration: config, delegate: self, delegateQueue: OperationQueue.main)
    }()

    private override init() {
        super.init()
        lastCheck = UserDefaults.standard.object(forKey: "mod.update.lastCheck") as? Date
    }

    private var userAgent: String {
        return "MochyCustom/\(ModInfo.version) (build \(AppInfo.build); iOS \(AppInfo.osVersion))"
    }

    private static var updatesDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("MochyCustomUpdates", isDirectory: true)
    }

    /// Tệp phù hợp với cách cài hiện tại: .deb cho jailbreak, .ipa cho sideload.
    func preferredFile(for info: UpdateInfo) -> UpdateFile? {
        if AppInfo.isJailbreakInstall { return info.deb ?? info.ipa }
        return info.ipa ?? info.deb
    }

    // MARK: - Kiểm tra

    func autoCheckIfNeeded() {
        guard AppSettings.autoCheck else { return }
        if let last = lastCheck, Date().timeIntervalSince(last) < ModUpdateConfig.checkInterval { return }
        check(manual: false)
    }

    func channelDidChange() {
        available = nil
        lastMessage = ""
        if isChecking {
            recheckRequested = true
            postState()
        } else {
            check(manual: true)
        }
    }

    func check(manual: Bool) {
        if isChecking { return }
        isChecking = true
        lastCheckWasManual = manual
        postState()

        let channel = AppSettings.channel
        let address = channel == .dev ? ModUpdateConfig.devManifest : ModUpdateConfig.stableManifest
        guard let manifestURL = URL(string: address) else {
            finish(.failed(L("Địa chỉ cập nhật không hợp lệ")))
            return
        }
        fetch(manifestURL) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                if error.notFound {
                    self.finish(.failed(channel == .stable ? L("Chưa có bản ổn định nào trên GitHub") : L("Chưa có bản thử nghiệm nào trên GitHub")))
                } else {
                    self.finish(.failed(error.message))
                }
            case .success(let data):
                // Có khoá công khai thì bắt buộc phải có chữ ký hợp lệ.
                if ModUpdateConfig.publicKeyBase64.isEmpty {
                    self.finish(self.evaluate(data, channel: channel, signed: false))
                    return
                }
                self.fetch(manifestURL.appendingPathExtension("sig")) { signature in
                    switch signature {
                    case .success(let signatureData):
                        if ModUpdateConfig.verifySignature(data: data, signature: signatureData) {
                            self.finish(self.evaluate(data, channel: channel, signed: true))
                        } else {
                            self.finish(.failed(L("Chữ ký của bản cập nhật KHÔNG hợp lệ. Đã bỏ qua vì lý do an toàn.")))
                        }
                    case .failure(let error):
                        self.finish(.failed(Lf("Không tải được chữ ký: %@", error.message)))
                    }
                }
            }
        }
    }

    private func fetch(_ url: URL, completion: @escaping (Result<Data, UpdateError>) -> Void) {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        session.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(UpdateError(error.localizedDescription)))
                    return
                }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 404 {
                    completion(.failure(UpdateError("HTTP 404", notFound: true)))
                    return
                }
                guard code == 200, let data = data else {
                    completion(.failure(UpdateError(Lf("Máy chủ trả về HTTP %@", code))))
                    return
                }
                if data.count > ModUpdateConfig.maxManifestBytes {
                    completion(.failure(UpdateError(L("Tệp cập nhật quá lớn"))))
                    return
                }
                completion(.success(data))
            }
        }.resume()
    }

    private func evaluate(_ data: Data, channel: UpdateChannel, signed: Bool) -> UpdateResult {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let json = object as? [String: Any] else { return .failed(L("update.json không đọc được")) }
        guard (json["app"] as? String) == ModUpdateConfig.appId,
              (json["channel"] as? String) == channel.rawValue else { return .failed(L("Bản cập nhật không dành cho ứng dụng này")) }
        guard let version = json["version"] as? String,
              let build = (json["build"] as? NSNumber)?.intValue else { return .failed(L("update.json thiếu version hoặc build")) }
        let files = json["files"] as? [String: Any] ?? [:]

        func parseFile(_ key: String) -> UpdateFile? {
            guard let entry = files[key] as? [String: Any],
                  let name = entry["name"] as? String,
                  let urlString = entry["url"] as? String,
                  let url = URL(string: urlString),
                  let sha = entry["sha256"] as? String,
                  let size = (entry["size"] as? NSNumber)?.int64Value,
                  ModUpdateConfig.isTrustedDownload(url: url, name: name, size: size, sha256: sha) else { return nil }
            return UpdateFile(name: name, url: url, sha256: sha.lowercased(), size: size)
        }

        let remoteMod = (json["modVersion"] as? String) ?? ""
        let modOrder = remoteMod.isEmpty ? ComparisonResult.orderedSame : ModInfo.compare(remoteMod, ModInfo.version)
        let shownVersion = remoteMod.isEmpty ? version : "\(version) · Mod \(remoteMod)"

        let info = UpdateInfo(version: shownVersion, build: build, channel: channel.rawValue,
                              commit: (json["commit"] as? String) ?? "", minOS: (json["minOS"] as? String) ?? "12.0",
                              date: (json["date"] as? String) ?? "", notes: (json["notes"] as? String) ?? "",
                              signed: signed, deb: parseFile("deb"), ipa: parseFile("ipa"))

        // Phiên bản mod mới hơn thì luôn nhận; cùng phiên bản mod thì so số build; mod cũ hơn thì bỏ (chống hạ cấp).
        switch modOrder {
        case .orderedAscending: return .upToDate
        case .orderedSame: if info.build <= AppInfo.build { return .upToDate }
        case .orderedDescending: break
        }
        if AppInfo.osVersion.compare(info.minOS, options: .numeric) == .orderedAscending {
            return .failed(Lf("Bản mới cần iOS %@ trở lên", info.minOS))
        }
        if info.deb == nil && info.ipa == nil { return .failed(L("Bản mới không có tệp cài đặt hợp lệ")) }
        return .available(info)
    }

    private func finish(_ result: UpdateResult) {
        isChecking = false
        let now = Date()
        lastCheck = now
        UserDefaults.standard.set(now, forKey: "mod.update.lastCheck")
        switch result {
        case .available(let info):
            available = info
            lastMessage = Lf("Có bản mới %@ (build %@)", info.version, info.build)
        case .upToDate:
            available = nil
            lastMessage = L("Bạn đang dùng bản mới nhất")
        case .failed(let message):
            lastMessage = Lf("Không kiểm tra được: %@", message)
        }
        postState()
        if recheckRequested {
            recheckRequested = false
            check(manual: true)
        }
    }

    private func postState() {
        NotificationCenter.default.post(name: .updateStateChanged, object: nil)
    }

    // MARK: - Tải về

    func download(_ file: UpdateFile,
                  progress: @escaping (Double) -> Void,
                  completion: @escaping (Result<URL, UpdateError>) -> Void) {
        guard downloadTask == nil else {
            completion(.failure(UpdateError(L("Đang có một lần tải khác"))))
            return
        }
        guard ModUpdateConfig.isTrustedDownload(url: file.url, name: file.name, size: file.size, sha256: file.sha256) else {
            completion(.failure(UpdateError(L("Liên kết tải không nằm trong repo cập nhật chính thức"))))
            return
        }
        activeFile = file
        progressHandler = progress
        completionHandler = completion
        abortReason = nil
        var request = URLRequest(url: file.url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let task = downloadSession.downloadTask(with: request)
        downloadTask = task
        task.resume()
    }

    func cancelDownload() {
        downloadTask?.cancel()
    }

    private func finishDownload(_ result: Result<URL, UpdateError>) {
        let handler = completionHandler
        completionHandler = nil
        progressHandler = nil
        activeFile = nil
        downloadTask = nil
        abortReason = nil
        handler?(result)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if let url = request.url, UpdateVerifier.isAllowedHost(url) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let file = activeFile else { return }
        if totalBytesWritten > file.size + 4096 || totalBytesWritten > ModUpdateConfig.maxDownloadBytes {
            abortReason = L("Tệp tải về lớn hơn khai báo, đã dừng")
            downloadTask.cancel()
            return
        }
        if file.size > 0 { progressHandler?(min(1.0, Double(totalBytesWritten) / Double(file.size))) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let file = activeFile else { return }
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
            finishDownload(.failure(UpdateError(Lf("Máy chủ trả về HTTP %@", http.statusCode))))
            return
        }
        if let problem = UpdateVerifier.verifyFile(at: location, expectedSize: file.size, expectedSHA256: file.sha256) {
            finishDownload(.failure(problem))
            return
        }
        do {
            let manager = FileManager.default
            let directory = ModUpdater.updatesDirectory
            try? manager.removeItem(at: directory)
            try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
            let destination = directory.appendingPathComponent(file.name)
            try manager.moveItem(at: location, to: destination)
            finishDownload(.success(destination))
        } catch {
            finishDownload(.failure(UpdateError(Lf("Không lưu được tệp: %@", error.localizedDescription))))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, completionHandler != nil else { return }
        if let reason = abortReason {
            finishDownload(.failure(UpdateError(reason)))
        } else if (error as NSError).code == NSURLErrorCancelled {
            finishDownload(.failure(UpdateError(L("Đã huỷ"), cancelled: true)))
        } else {
            finishDownload(.failure(UpdateError(error.localizedDescription)))
        }
    }
}
