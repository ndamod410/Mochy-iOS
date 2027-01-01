// Mochy Custom (NDAMOD): sóng nhạc cho bài SoundCloud. iOS không cho gắn bộ đọc âm thanh vào luồng HLS, nên app tải thêm một bản
// của cùng luồng, giải mã ra PCM rồi đưa vào SpectrumHub đúng theo vị trí đang phát. Không đụng tới đường phát nhạc.
import Foundation
import AVFoundation
import UIKit

final class HLSSpectrum {
    static let shared = HLSSpectrum()

    private static let rate = 32_000
    private static let maxSeconds = 600.0            // dài hơn thì bỏ qua để đỡ tốn bộ nhớ máy 1 GB
    private static let maxBytes = 30 * 1024 * 1024

    private var key = ""
    private var samples: [Int16] = []
    private var fed = -1
    private var generation = 0
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "mochycustom.spectrum", qos: .utility)
    private var block = [Float](repeating: 0, count: 1024)

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            self?.samples = []   // thiếu RAM: bỏ sóng của bài này, bài sau nạp lại
            self?.fed = -1
        }
    }

    /// Gọi ở luồng chính mỗi khung hình sóng nhạc, trước khi đọc SpectrumHub.
    func pump(at position: Double) {
        let engine = PlayerEngine.shared
        guard SpectrumHub.shared.wanted, let song = engine.currentSong, SoundCloud.trackId(of: song.videoId) != nil,
              let url = engine.currentStreamURL, url.absoluteString.contains("m3u8") else { return }
        if key != song.videoId {
            load(url, key: song.videoId, duration: engine.duration)
            return
        }
        guard !samples.isEmpty, position.isFinite, position >= 0 else { return }
        let rate = Double(HLSSpectrum.rate)
        let target = min(samples.count, Int((position + 0.35) * rate))
        // Tua hoặc vừa mở lại màn hình: bắt đầu lại ngay trước vị trí đang nghe.
        if fed < 0 || target < fed || target - fed > HLSSpectrum.rate { fed = max(0, min(target, Int((position - 0.25) * rate))) }
        SpectrumHub.shared.sampleRate = Float(HLSSpectrum.rate)
        while fed < target {
            let count = min(block.count, target - fed)
            for i in 0..<count { block[i] = Float(samples[fed + i]) / 32768 }
            let start = Double(fed) / rate
            block.withUnsafeMutableBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                SpectrumHub.shared.feed(l: base, r: nil, stride: 1, frames: count, mediaStart: start)
            }
            fed += count
        }
    }

    private func currentGeneration() -> Int {
        lock.lock(); defer { lock.unlock() }
        return generation
    }

    private func load(_ url: URL, key: String, duration: Double) {
        guard duration > 0 else { return }   // chưa biết độ dài: thử lại ở khung sau
        self.key = key
        samples = []
        fed = -1
        lock.lock(); generation += 1; let token = generation; lock.unlock()
        guard duration <= HLSSpectrum.maxSeconds else { return }
        queue.async { [weak self] in
            guard let self = self, let file = self.fetchAudio(url, token: token) else { return }
            let decoded = HLSSpectrum.decode(file)
            try? FileManager.default.removeItem(at: file)
            DispatchQueue.main.async {
                guard token == self.currentGeneration() else { return }
                self.samples = decoded
            }
        }
    }

    private func get(_ url: URL) -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(Web.desktopUA, forHTTPHeaderField: "User-Agent")
        let done = DispatchSemaphore(value: 0)
        var result: Data?
        URLSession.shared.dataTask(with: request) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200 { result = data }
            done.signal()
        }.resume()
        done.wait()
        return result
    }

    /// Tải playlist và nối các đoạn thành một tệp tạm (MP3 hoặc fMP4 đều nối được).
    private func fetchAudio(_ url: URL, token: Int) -> URL? {
        var playlistURL = url
        guard var data = get(playlistURL), var text = String(data: data, encoding: .utf8) else { return nil }
        if text.contains("#EXT-X-STREAM-INF") {
            guard let line = HLSSpectrum.uriLines(text).first, let variant = URL(string: line, relativeTo: playlistURL)?.absoluteURL,
                  let next = get(variant), let nextText = String(data: next, encoding: .utf8) else { return nil }
            playlistURL = variant; data = next; text = nextText
        }
        // Luồng có mã hoá thì không đọc.
        if text.contains("#EXT-X-KEY") && !text.contains("METHOD=NONE") { return nil }
        var parts: [String] = []
        var fragmented = false
        if let map = text.range(of: "#EXT-X-MAP:URI=\""), let end = text[map.upperBound...].firstIndex(of: "\"") {
            parts.append(String(text[map.upperBound..<end]))
            fragmented = true
        }
        parts += HLSSpectrum.uriLines(text)
        var audio = Data()
        for part in parts {
            guard token == currentGeneration(), let partURL = URL(string: part, relativeTo: playlistURL)?.absoluteURL,
                  let chunk = get(partURL) else { return nil }
            audio.append(chunk)
            if audio.count > HLSSpectrum.maxBytes { return nil }
        }
        guard !audio.isEmpty else { return nil }
        let name = "mochycustom-spectrum-\(token)." + (fragmented ? "mp4" : "mp3")
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
        guard (try? audio.write(to: file)) != nil else { return nil }
        return file
    }

    private static func uriLines(_ text: String) -> [String] {
        return text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    private static func decode(_ file: URL) -> [Int16] {
        let asset = AVURLAsset(url: file)
        let tracks = asset.tracks(withMediaType: .audio)
        guard !tracks.isEmpty, let reader = try? AVAssetReader(asset: asset) else { return [] }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: settings)
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }
        let limit = Int(maxSeconds) * rate
        var result: [Int16] = []
        while result.count < limit, let buffer = output.copyNextSampleBuffer() {
            guard let data = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var chunk = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(data) / 2)
            chunk.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress, raw.count > 0 else { return }
                _ = CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: raw.count, destination: base)
            }
            result += chunk
        }
        return result
    }
}
