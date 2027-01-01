// Mochy Custom (NDAMOD): sóng nhạc cho bài phát bằng HLS (SoundCloud, luồng dự phòng của YouTube). iOS không cho gắn bộ đọc âm thanh vào luồng HLS, nên app tải thêm một bản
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
    private var loading = false
    private var attempts = 0
    private var retryAfter = Date.distantPast
    private var userAgent = Web.desktopUA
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
        guard SpectrumHub.shared.wanted, let song = engine.currentSong, !AppleMusic.isTrack(song.videoId),
              let url = engine.currentStreamURL, url.absoluteString.contains("m3u8") else { return }
        let failed = samples.isEmpty && !loading && attempts < 3 && Date() > retryAfter
        if key != song.videoId || failed {
            if key != song.videoId { attempts = 0 }
            userAgent = engine.currentUserAgent ?? Web.desktopUA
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
        guard duration <= HLSSpectrum.maxSeconds else { attempts = 3; return }
        loading = true
        attempts += 1
        let agent = userAgent
        queue.async { [weak self] in
            guard let self = self else { return }
            var decoded: [Int16] = []
            if let file = self.fetchAudio(url, agent: agent, token: token) {
                decoded = HLSSpectrum.decode(file)
                try? FileManager.default.removeItem(at: file)
            }
            DispatchQueue.main.async {
                guard token == self.currentGeneration() else { return }
                self.samples = decoded
                self.loading = false
                self.retryAfter = Date().addingTimeInterval(12)
            }
        }
    }

    private func get(_ url: URL, agent: String) -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        let done = DispatchSemaphore(value: 0)
        var result: Data?
        URLSession.shared.dataTask(with: request) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200 { result = data }
            done.signal()
        }.resume()
        done.wait()
        return result
    }

    /// Tải playlist và nối các đoạn thành một tệp tạm: fMP4 nối thẳng; MPEG-TS tách lấy tiếng; AAC/MP3 bỏ thẻ ID3 đầu đoạn.
    private func fetchAudio(_ url: URL, agent: String, token: Int) -> URL? {
        var playlistURL = url
        guard let first = get(playlistURL, agent: agent), var text = String(data: first, encoding: .utf8) else { return nil }
        if text.contains("#EXT-X-STREAM-INF") {
            guard let line = HLSSpectrum.uriLines(text).first, let variant = URL(string: line, relativeTo: playlistURL)?.absoluteURL,
                  let next = get(variant, agent: agent), let nextText = String(data: next, encoding: .utf8) else { return nil }
            playlistURL = variant; text = nextText
        }
        // Luồng có mã hoá thì không đọc.
        if text.contains("#EXT-X-KEY") && !text.contains("METHOD=NONE") { return nil }
        var parts: [String] = []
        var ext = ""
        if let map = text.range(of: "#EXT-X-MAP:URI=\""), let end = text[map.upperBound...].firstIndex(of: "\"") {
            parts.append(String(text[map.upperBound..<end]))
            ext = "mp4"
        }
        parts += HLSSpectrum.uriLines(text)
        var audio = Data()
        for part in parts {
            guard token == currentGeneration(), let partURL = URL(string: part, relativeTo: playlistURL)?.absoluteURL,
                  let chunk = get(partURL, agent: agent) else { return nil }
            if ext == "mp4" {
                audio.append(chunk)
            } else if chunk.first == 0x47 {
                let demuxed = HLSSpectrum.demuxTS([UInt8](chunk))
                audio.append(contentsOf: demuxed.bytes)
                if !demuxed.bytes.isEmpty { ext = demuxed.mp3 ? "mp3" : "aac" }
            } else {
                let bytes = HLSSpectrum.dropID3([UInt8](chunk))
                if ext.isEmpty, bytes.count > 2 { ext = (bytes[0] == 0xFF && bytes[1] & 0x06 == 0) ? "aac" : "mp3" }
                audio.append(contentsOf: bytes)
            }
            if audio.count > HLSSpectrum.maxBytes { return nil }
        }
        guard !audio.isEmpty, !ext.isEmpty else { return nil }
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("mochycustom-spectrum-\(token).\(ext)")
        guard (try? audio.write(to: file)) != nil else { return nil }
        return file
    }

    private static func dropID3(_ b: [UInt8]) -> [UInt8] {
        guard b.count > 10, b[0] == 0x49, b[1] == 0x44, b[2] == 0x33 else { return b }
        let size = Int(b[6] & 0x7F) << 21 | Int(b[7] & 0x7F) << 14 | Int(b[8] & 0x7F) << 7 | Int(b[9] & 0x7F)
        return 10 + size < b.count ? Array(b[(10 + size)...]) : []
    }

    /// Lấy phần tiếng (AAC ADTS hoặc MP3) ra khỏi một đoạn MPEG-TS.
    private static func demuxTS(_ b: [UInt8]) -> (bytes: [UInt8], mp3: Bool) {
        var pmtPID = -1, audioPID = -1
        var mp3 = false
        var out: [UInt8] = []
        var p = 0
        while p + 188 <= b.count {
            defer { p += 188 }
            guard b[p] == 0x47 else { continue }
            let start = b[p + 1] & 0x40 != 0
            let pid = Int(b[p + 1] & 0x1F) << 8 | Int(b[p + 2])
            let control = (b[p + 3] >> 4) & 3
            var q = p + 4
            if control & 2 != 0 { q += 1 + Int(b[p + 4]) }
            let end = p + 188
            guard control & 1 != 0, q < end else { continue }
            if pid == 0 && start {
                let section = q + 1 + Int(b[q])
                if section + 12 <= end { pmtPID = Int(b[section + 10] & 0x1F) << 8 | Int(b[section + 11]) }
            } else if pid == pmtPID && start {
                let section = q + 1 + Int(b[q])
                guard section + 12 <= end else { continue }
                let length = Int(b[section + 1] & 0x0F) << 8 | Int(b[section + 2])
                let stop = min(end, section + 3 + length - 4)
                var e = section + 12 + (Int(b[section + 10] & 0x0F) << 8 | Int(b[section + 11]))
                while e + 5 <= stop {
                    let type = b[e]
                    if audioPID < 0 && (type == 0x0F || type == 0x03 || type == 0x04) {
                        audioPID = Int(b[e + 1] & 0x1F) << 8 | Int(b[e + 2])
                        mp3 = type != 0x0F
                    }
                    e += 5 + (Int(b[e + 3] & 0x0F) << 8 | Int(b[e + 4]))
                }
            } else if pid == audioPID {
                if start, q + 9 <= end, b[q] == 0, b[q + 1] == 0, b[q + 2] == 1 { q += 9 + Int(b[q + 8]) }
                if q < end { out.append(contentsOf: b[q..<end]) }
            }
        }
        return (out, mp3)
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
