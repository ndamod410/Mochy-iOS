import UIKit
import AVFoundation

/// Kiểu Poster của Mochy (Android): ảnh bìa cắt thành một hình tròn rất lớn quay từ góc trên-trái,
/// thanh tua nằm mỏng trên mép cung tròn; chạm vào thì thanh nở ra ngoài, hiện các vạch và hai mốc thời gian.
enum PosterGeometry {
    /// Tâm 0,13W · 0,06W, bán kính 1,14W trong khung W × 1,22W (CoverRing / PosterPlayerStyle của bản Android).
    static let center = CGPoint(x: 0.13, y: 0.06)
    static let radius: CGFloat = 1.14
    static let aspect: CGFloat = 1.22
    /// Thanh sóng âm bắt đầu cách mép cung `barGap` (lúc thanh thời lượng thu lại) và dài tối đa `barMaxLength`;
    /// lời của Poster nằm dưới `bandReach` này để không chạm thanh.
    static let barGap: CGFloat = 13
    static let barMaxLength: CGFloat = 42
    static var bandReach: CGFloat { return barGap + barMaxLength }

    /// Đơn vị dài của poster: bằng bề ngang màn hình, nhưng màn thấp (16:9) thì thu lại theo chiều cao để bìa vẫn nằm trọn
    /// trong vòng tròn và lời không bị cung đè lên (cùng luật `minOf(w, h * 0.48f)` của bản Android cho màn gần vuông).
    static func unit(width w: CGFloat, height h: CGFloat) -> CGFloat {
        if isPadPortrait(CGSize(width: w, height: h)) { return (w * 0.651).rounded() }
        return min(w, max(h * 0.5, w * 0.7))
    }

    /// iPad dọc: cung tròn theo bản demo đã chốt (tâm 120 · 40, bán kính ≈760, đáy ≈800 trên khung 1024×1366).
    static func isPadPortrait(_ size: CGSize) -> Bool {
        return size.height > size.width && PadLayout.isActive(size)
    }

    /// Tâm cung (theo đơn vị poster) cho khung `size`; iPad dọc lùi sang phải một chút như bản demo.
    static func centerPoint(for size: CGSize) -> CGPoint {
        return isPadPortrait(size) ? CGPoint(x: 0.18, y: center.y) : center
    }

    static func circlePath(width w: CGFloat, center: CGPoint = PosterGeometry.center) -> CGPath {
        let c = CGPoint(x: center.x * w, y: center.y * w)
        return UIBezierPath(arcCenter: c, radius: radius * w, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
    }

    /// Góc (radian, đo từ trục x, chiều kim đồng hồ trong hệ toạ độ màn hình) của hai điểm cung cắt mép phải và mép trái.
    static func arcAngles(width: CGFloat = 0, unit: CGFloat = 0) -> (start: CGFloat, end: CGFloat) {
        // Mép phải màn hình nằm ở w/u đơn vị (bằng 1 khi unit = w); màn 16:9 thì u < w nên cung phải đi tiếp tới sát mép.
        let edge: CGFloat = (width > 0 && unit > 0) ? width / unit : 1
        let right = acos(min(0.999, (edge - center.x) / radius))      // chạm mép phải
        let left = acos((0 - center.x) / radius)       // chạm mép trái
        return (left, right)                           // đi từ trái (góc lớn) sang phải (góc nhỏ)
    }
}

/// Thanh thời lượng và sóng âm quanh bìa tròn của Poster (Mochy Custom):
/// - Thanh thời lượng là một cung cố định NẰM TRONG viền bìa, luôn mở rộng, luôn hiện đã phát và tổng thời lượng.
/// - Đang giữ để tua thì chỉ theo ngón tay; thả ra thì chờ trình phát tới vị trí mới rồi mới cập nhật tiếp (không nhảy qua lại).
/// - Sóng âm đúng 20 thanh, chia đều dải tần (thấp bên trái), giãn đều từ viền trái sang viền phải.
final class PosterRingView: UIView {
    var onScrub: ((Double, Bool) -> Void)?
    private(set) var isDragging = false
    private(set) var value: Double = 0

    /// Màu thanh đã phát và sóng âm, đồng bộ với thanh tiến trình của mini player.
    var tint: UIColor = .white { didSet { renderBar() } }
    var visualizerOn = false { didSet { if oldValue != visualizerOn { updateLink() } } }
    var playing = false { didSet { if oldValue != playing { updateLink() } } }

    private static let barCount = 20

    private final class LinkProxy {
        weak var owner: PosterRingView?
        @objc func tick(_ l: CADisplayLink) { owner?.step(l) }
    }

    private let barsLayer = CAShapeLayer()
    private let baseLayer = CAShapeLayer()
    private let fillLayer = CAShapeLayer()
    private let elapsedLabel = UILabel()
    private let totalLabel = UILabel()
    private let knob = CALayer()
    private var dyn = BarDynamics()
    private var analysis = SpectrumFrame()
    private var latency: Double = 0
    private var latencyStamp: CFTimeInterval = 0
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    private var duration: Double = 0
    private var pendingSeek: (value: Double, until: Date)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false
        for l in [barsLayer, baseLayer, fillLayer] {
            l.fillColor = UIColor.clear.cgColor
            l.lineCap = .round
            layer.addSublayer(l)
        }
        barsLayer.lineWidth = 5
        knob.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        knob.cornerRadius = 8
        layer.addSublayer(knob)
        for l in [elapsedLabel, totalLabel] {
            l.font = AppFont.font(12, .semibold)
            l.textColor = .white
            addSubview(l)
        }
        elapsedLabel.text = "0:00"
        totalLabel.text = "-:--"
        // Nhấn là bắt đầu tua ngay (không đợi ngón tay di chuyển).
        let press = UILongPressGestureRecognizer(target: self, action: #selector(scrub(_:)))
        press.minimumPressDuration = 0
        addGestureRecognizer(press)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    var unit: CGFloat = 0 { didSet { if abs(oldValue - unit) > 0.5 { setNeedsLayout() } } }
    private var u: CGFloat { return unit > 0 ? unit : bounds.width }
    private var pad: Bool { return PosterGeometry.isPadPortrait(bounds.size) }
    private var c: CGPoint {
        let k = PosterGeometry.centerPoint(for: bounds.size)
        return CGPoint(x: k.x * u, y: k.y * u)
    }
    private var R: CGFloat { return PosterGeometry.radius * u }
    private var barRadius: CGFloat { return R - 18 }

    /// Góc (rad, 0 = phải, π/2 = xuống) nơi đường tròn bán kính r cắt hoành độ x ở nửa dưới.
    private func angleAtX(_ x: CGFloat, _ r: CGFloat) -> CGFloat {
        let dx = min(max(x - c.x, -r * 0.999), r * 0.999)
        return atan2(sqrt(r * r - dx * dx), dx)
    }

    private func barEnds() -> (CGFloat, CGFloat) {
        let left: CGFloat = pad ? 96 : 64
        return (angleAtX(left, barRadius), angleAtX(bounds.width - 52, barRadius))
    }

    // MARK: Tiến độ

    /// Cập nhật từ trình phát. Bỏ qua khi người dùng đang giữ, hoặc khi lệnh tua vừa gửi chưa có hiệu lực.
    func setProgress(_ fraction: Double, duration total: Double) {
        duration = total
        if isDragging { return }
        if let pending = pendingSeek {
            if abs(fraction - pending.value) * total < 2 || Date() > pending.until { pendingSeek = nil } else { return }
        }
        apply(fraction)
    }

    /// Đổi bài: bỏ trạng thái chờ tua.
    func resetProgress() {
        pendingSeek = nil
        duration = 0
        apply(0)
    }

    private func apply(_ fraction: Double) {
        value = min(1, max(0, fraction))
        let elapsed = PosterRingView.time(value * duration)
        let total = duration > 0 ? PosterRingView.time(duration) : "-:--"
        let textChanged = elapsedLabel.text != elapsed || totalLabel.text != total
        if textChanged { elapsedLabel.text = elapsed; totalLabel.text = total }
        renderBar()
    }

    private static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let s = Int(seconds)
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        barsLayer.frame = bounds
        for l in [elapsedLabel, totalLabel] { l.font = pad ? AppFont.font(16, .bold) : AppFont.font(12, .semibold) }
        renderBar()
    }

    private func renderBar() {
        guard bounds.width > 0 else { return }
        let r = barRadius
        let (start, end) = barEnds()
        let stroke: CGFloat = pad ? 10 : 7
        let v = CGFloat(value)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        baseLayer.path = UIBezierPath(arcCenter: c, radius: r, startAngle: start, endAngle: end, clockwise: false).cgPath
        baseLayer.lineWidth = stroke
        baseLayer.strokeColor = UIColor(white: 1, alpha: 0.38).cgColor
        fillLayer.path = UIBezierPath(arcCenter: c, radius: r, startAngle: start, endAngle: start + (end - start) * max(v, 0.0005), clockwise: false).cgPath
        fillLayer.lineWidth = stroke
        fillLayer.strokeColor = tint.cgColor
        let a = start + (end - start) * v
        knob.position = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
        knob.backgroundColor = tint.cgColor
        let k: CGFloat = isDragging ? 1.35 : 1
        knob.transform = CATransform3DMakeScale(k, k, 1)
        CATransaction.commit()
        place(elapsedLabel, at: start, outward: 1, r: r)
        place(totalLabel, at: end, outward: -1, r: r)
    }

    private func place(_ label: UILabel, at angle: CGFloat, outward: CGFloat, r: CGFloat) {
        label.transform = .identity
        label.sizeToFit()
        let a = angle + outward * (label.bounds.width / 2 + 12) / r
        label.center = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
        var turn = a - .pi / 2
        while turn > .pi / 2 { turn -= .pi }
        while turn < -.pi / 2 { turn += .pi }
        label.transform = CGAffineTransform(rotationAngle: turn)
    }

    // MARK: Sóng âm

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { link?.invalidate(); link = nil } else { DispatchQueue.main.async { [weak self] in self?.updateLink() } }
    }

    private func updateLink() {
        let need = window != nil && visualizerOn && (playing || !dyn.settled)
        if need, link == nil {
            let proxy = LinkProxy(); proxy.owner = self
            let l = CADisplayLink(target: proxy, selector: #selector(LinkProxy.tick(_:)))
            l.preferredFramesPerSecond = 30   // 30 khung/giây: nhẹ cho iPhone 6
            l.add(to: .main, forMode: .common)
            link = l
            lastFrame = 0
        } else if !need, let l = link {
            l.invalidate(); link = nil
        }
        if !visualizerOn {
            dyn = BarDynamics()
            barsLayer.path = nil
        }
    }

    private func step(_ l: CADisplayLink) {
        guard bounds.width > 0 else { return }
        let dt = lastFrame == 0 ? 0.033 : min(max(l.timestamp - lastFrame, 0.001), 0.05)
        lastFrame = l.timestamp
        if visualizerOn { renderBars(dt: Float(dt)) }
        updateLink()
    }

    private func audibleTime() -> Double? {
        let now = CACurrentMediaTime()
        if now - latencyStamp > 0.5 {
            latencyStamp = now
            let hardware = min(0.5, max(0, AVAudioSession.sharedInstance().outputLatency))
            latency = hardware + Double(AppSettings.visualizerDelayMs) / 1000
        }
        let t = PlayerEngine.shared.livePosition
        return t.isFinite ? t - latency : nil
    }

    private func renderBars(dt: Float) {
        let count = PosterRingView.barCount
        dyn.resize(count, sampleRate: SpectrumHub.shared.sampleRate)
        var heard = false
        if playing, SpectrumHub.shared.read(into: &analysis, count: count, at: audibleTime(), fallbackDelay: latency) {
            heard = true
            dyn.update(analysis, dt: dt)
        }
        if !heard { dyn.silence(dt: dt) }
        let gap = PosterGeometry.barGap
        let maxLen = PosterGeometry.barMaxLength
        // Chia đều theo hoành độ của ĐIỂM GIỮA thanh, nên đầu và đuôi thanh đều nằm trong màn hình.
        let mid = R + gap + maxLen / 2
        let margin: CGFloat = 17
        let path = UIBezierPath()
        for i in 0..<count {
            let x = margin + (bounds.width - margin * 2) * CGFloat(i) / CGFloat(count - 1)
            let a = angleAtX(x, mid)
            let len = 4 + (maxLen - 4) * CGFloat(dyn.level(i))
            let dir = CGPoint(x: cos(a), y: sin(a))
            let inner = CGPoint(x: c.x + dir.x * (R + gap), y: c.y + dir.y * (R + gap))
            path.move(to: inner)
            path.addLine(to: CGPoint(x: inner.x + dir.x * len, y: inner.y + dir.y * len))
        }
        let beat = CGFloat(max(dyn.pulse[0], max(dyn.pulse[1], dyn.pulse[2])))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        barsLayer.path = path.cgPath
        barsLayer.strokeColor = tint.withAlphaComponent(min(1, 0.65 + beat * 0.35)).cgColor
        CATransaction.commit()
    }

    // MARK: Chạm / kéo

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let d = hypot(point.x - c.x, point.y - c.y)
        if d < barRadius - 24 || d > barRadius + 24 { return false }
        let (start, end) = barEnds()
        let ang = atan2(point.y - c.y, point.x - c.x)
        return ang >= min(start, end) - 0.07 && ang <= max(start, end) + 0.07
    }

    private func fraction(at p: CGPoint) -> Double {
        let (start, end) = barEnds()
        let ang = atan2(p.y - c.y, p.x - c.x)
        return Double(min(1, max(0, (ang - start) / (end - start))))
    }

    @objc private func scrub(_ g: UILongPressGestureRecognizer) {
        let v = fraction(at: g.location(in: self))
        switch g.state {
        case .began, .changed:
            if g.state == .began { Haptics.tap() }
            isDragging = true
            pendingSeek = nil
            apply(v)
            onScrub?(v, false)
        case .ended:
            isDragging = false
            pendingSeek = (v, Date().addingTimeInterval(1.5))
            apply(v)
            onScrub?(v, true)
        default:
            isDragging = false
            renderBar()
        }
    }
}
