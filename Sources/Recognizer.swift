import Foundation
import AVFoundation

enum RecognizeResult {
    case found(title: String, artist: String)
    case notFound
    case failed(String)
}

/// Nhận diện nhạc kiểu Shazam: thu ~12 giây từ micro (WAV 22 kHz mono), gửi lên máy chủ Mochy (/recognize) để tra qua AudD.
final class MusicRecognizer {
    static let shared = MusicRecognizer()
    static let seconds: TimeInterval = 12

    private struct CaptureError: Error { let message: String }

    private let engine = AVAudioEngine()
    private var file: AVAudioFile?
    private var timer: Timer?
    private var wasPlaying = false
    private var completion: ((RecognizeResult) -> Void)?
    private(set) var isListening = false
    private let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("mochycustom-recognize.wav")

    /// Bắt đầu nghe; `completion` được gọi trên luồng chính (không gọi nếu đã `cancel()`).
    func start(_ completion: @escaping (RecognizeResult) -> Void) {
        guard !isListening else { return }
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async {
                guard granted else {
                    completion(.failed(L("Chưa cấp quyền micro. Vào Cài đặt > Mochy Custom để bật.")))
                    return
                }
                self.begin(completion)
            }
        }
    }

    func cancel() {
        guard isListening else { return }
        completion = nil
        teardown()
        resumeIfNeeded()
    }

    private func begin(_ completion: @escaping (RecognizeResult) -> Void) {
        guard !isListening else { return }
        self.completion = completion
        wasPlaying = PlayerEngine.shared.isPlaying
        if wasPlaying { PlayerEngine.shared.pause() }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try session.setActive(true)
            let input = engine.inputNode
            let inFormat = input.outputFormat(forBus: 0)
            guard inFormat.sampleRate > 0,
                  let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 22050, channels: 1, interleaved: true),
                  let converter = AVAudioConverter(from: inFormat, to: outFormat) else {
                throw CaptureError(message: L("Không thu được âm thanh từ micro."))
            }
            try? FileManager.default.removeItem(at: url)
            let out = try AVAudioFile(forWriting: url, settings: outFormat.settings, commonFormat: .pcmFormatInt16, interleaved: true)
            file = out
            input.installTap(onBus: 0, bufferSize: 4096, format: inFormat) { buffer, _ in
                let capacity = AVAudioFrameCount(Double(buffer.frameLength) * outFormat.sampleRate / inFormat.sampleRate) + 32
                guard let converted = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
                var given = false
                var error: NSError?
                converter.convert(to: converted, error: &error) { _, status in
                    if given { status.pointee = .noDataNow; return nil }
                    given = true
                    status.pointee = .haveData
                    return buffer
                }
                if error == nil, converted.frameLength > 0 { try? out.write(from: converted) }
            }
            engine.prepare()
            try engine.start()
            isListening = true
            timer = Timer.scheduledTimer(withTimeInterval: MusicRecognizer.seconds, repeats: false) { [weak self] _ in self?.finish() }
        } catch {
            teardown()
            resumeIfNeeded()
            let message = (error as? CaptureError)?.message ?? L("Không thu được âm thanh từ micro.")
            self.completion = nil
            completion(.failed(message))
        }
    }

    private func finish() {
        let done = completion
        completion = nil
        teardown()
        guard let data = try? Data(contentsOf: url), let endpoint = URL(string: CloudConfig.baseURL + "/recognize") else {
            resumeIfNeeded()
            done?(.failed(L("Không thu được âm thanh từ micro.")))
            return
        }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 40
        req.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        URLSession.shared.dataTask(with: req) { [weak self] body, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = body.flatMap { (try? JSONSerialization.jsonObject(with: $0, options: [])) as? [String: Any] }
            let result: RecognizeResult
            if status == 200, let json = json {
                if (json["found"] as? Bool) == true, let title = json["title"] as? String {
                    result = .found(title: title, artist: (json["artist"] as? String) ?? "")
                } else {
                    result = .notFound
                }
            } else {
                result = .failed((json?["error"] as? String) ?? error?.localizedDescription ?? Lf("Máy chủ báo lỗi (mã %@).", status))
            }
            DispatchQueue.main.async {
                if case .found = result {} else { self?.resumeIfNeeded() }
                done?(result)
            }
        }.resume()
    }

    /// Dừng thu và trả phiên âm thanh về chế độ phát nhạc.
    private func teardown() {
        timer?.invalidate()
        timer = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        file = nil
        isListening = false
        DispatchQueue.global().async {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [])
            try? session.setActive(true)
        }
    }

    private func resumeIfNeeded() {
        guard wasPlaying else { return }
        wasPlaying = false
        // Chờ phiên âm thanh về chế độ phát (teardown chạy nền) rồi mới phát lại.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { PlayerEngine.shared.resume() }
    }
}
