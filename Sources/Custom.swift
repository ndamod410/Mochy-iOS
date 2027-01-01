// Mochy Custom (NDAMOD): các phần thêm riêng của bản mod. Bản gốc: Mochy Remake © HGPhutJB (pucpucpuc), GPL-3.0.
import UIKit

enum ModInfo {
    /// Phiên bản mod, đặt ở Info.plist (khoá `MochyModVersion`), tách khỏi phiên bản app.
    static var version: String {
        return (Bundle.main.object(forInfoDictionaryKey: "MochyModVersion") as? String) ?? "V1.1.1"
    }
    static let releasesPage = "https://github.com/ndamod410/Mochy-iOS/releases"

    /// So phiên bản mod dạng "V1.2.3" theo từng số; phần thiếu coi là 0.
    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        func parts(_ s: String) -> [Int] { return s.split { !$0.isNumber }.map { Int($0) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p < q ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    static func openReleases() {
        guard let url = URL(string: releasesPage) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}

/// Thông báo một lần ở lần mở đầu tiên. Không thay thế thông báo của BuildGuard.
enum WelcomeNotice {
    private static let key = "custom.welcomeAcknowledged"

    static var shouldShow: Bool { return !UserDefaults.standard.bool(forKey: key) }

    static func present(from presenter: UIViewController, then: @escaping () -> Void) {
        let alert = UIAlertController(title: nil,
                                      message: "Phiên bản này được custom bởi NDAMOD. Tác giả gốc: Pucpucpuc",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Đẳng cấp Vll", style: .default) { _ in
            UserDefaults.standard.set(true, forKey: key)
            // Đợi hộp thoại đóng xong rồi mới mở màn kế tiếp.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: then)
        })
        presenter.present(alert, animated: true, completion: nil)
    }
}

/// Mở lại màn "không phải ứng dụng chính thức" khi người dùng chạm dòng cảnh báo trong Cài đặt.
/// Màn hiện mỗi lần mở app do BuildGuard quản lý và không đổi.
enum UnofficialNotice {
    static func present(from host: UIViewController) {
        let notice = UnofficialViewController()
        notice.modalPresentationStyle = .fullScreen
        notice.onClose = { [weak notice] in notice?.dismiss(animated: true, completion: nil) }
        host.present(notice, animated: true, completion: nil)
    }
}

/// Màu dùng chung giữa thanh tiến trình của mini player, thanh tua và sóng nhạc của Poster.
enum PlayerTint {
    static var progress: UIColor {
        return PlayerEngine.shared.artwork?.songTone() ?? Theme.accent
    }
}

extension AppSettings {
    static var lyricThemeColor: Bool {
        get { return UserDefaults.standard.bool(forKey: "custom.lyricThemeColor") }
        set { UserDefaults.standard.set(newValue, forKey: "custom.lyricThemeColor") }
    }
}

extension Notification.Name {
    static let modColorsChanged = Notification.Name("MochyCustomColorsChanged")
}

extension AppSettings {
    static var waveThemeColor: Bool {
        get { return UserDefaults.standard.object(forKey: "custom.waveThemeColor") == nil || UserDefaults.standard.bool(forKey: "custom.waveThemeColor") }
        set { UserDefaults.standard.set(newValue, forKey: "custom.waveThemeColor") }
    }
}

/// Menu nổi bật/tắt màu theo chủ đề cho sóng nhạc và lời bài hát (tắt = màu trắng).
final class ThemeColorMenu: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0.13, alpha: 0.98)
        layer.cornerRadius = 20
        let title = UILabel()
        title.text = L("Màu theo chủ đề")
        title.font = AppFont.system(16, .bold)
        title.textColor = .white
        let column = UIStackView(arrangedSubviews: [title,
                                                    row(L("Sóng nhạc"), on: AppSettings.waveThemeColor, action: #selector(waveChanged(_:))),
                                                    row(L("Lời bài hát"), on: AppSettings.lyricThemeColor, action: #selector(lyricChanged(_:)))])
        column.axis = .vertical
        column.spacing = 14
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    private func row(_ text: String, on: Bool, action: Selector) -> UIStackView {
        let label = UILabel()
        label.text = text
        label.font = AppFont.system(15, .semibold)
        label.textColor = .white
        let toggle = UISwitch()
        toggle.isOn = on
        toggle.addTarget(self, action: action, for: .valueChanged)
        let stack = UIStackView(arrangedSubviews: [label, toggle])
        stack.alignment = .center
        return stack
    }

    @objc private func waveChanged(_ sender: UISwitch) {
        AppSettings.waveThemeColor = sender.isOn
        NotificationCenter.default.post(name: .modColorsChanged, object: nil)
    }

    @objc private func lyricChanged(_ sender: UISwitch) {
        AppSettings.lyricThemeColor = sender.isOn
        NotificationCenter.default.post(name: .modColorsChanged, object: nil)
    }
}

/// Màu chữ lời bài hát: trắng, hoặc màu chủ đề đã pha sáng để đọc được trên nền tối.
enum LyricInk {
    static var color: UIColor {
        guard AppSettings.lyricThemeColor else { return .white }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard Theme.accent.getRed(&r, green: &g, blue: &b, alpha: &a) else { return Theme.accent }
        let k: CGFloat = 0.3
        return UIColor(red: r + (1 - r) * k, green: g + (1 - g) * k, blue: b + (1 - b) * k, alpha: 1)
    }
}

/// Biểu tượng nút tải: chưa tải / đang tải (chạm để huỷ) / đã tải (mũi tên kèm dấu tích, chạm để xoá).
enum DownloadBadge {
    enum State { case idle, active, done }

    static func state(for song: Song) -> State {
        if DownloadManager.shared.isActive(song.videoId) { return .active }
        return Library.shared.isDownloaded(song) ? .done : .idle
    }

    static func image(_ state: State, side: CGFloat) -> UIImage {
        let size = CGSize(width: side + 6, height: side + 2)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.set()
            switch state {
            case .idle:
                Icons.download(side).withRenderingMode(.alwaysTemplate).draw(at: CGPoint(x: 3, y: 1))
            case .active:
                let ring = UIBezierPath(ovalIn: CGRect(x: 4, y: 2, width: side - 2, height: side - 2))
                ring.lineWidth = 2
                ring.stroke()
                UIBezierPath(rect: CGRect(x: size.width / 2 - 3.5, y: size.height / 2 - 3.5, width: 7, height: 7)).fill()
            case .done:
                Icons.download(side - 2).withRenderingMode(.alwaysTemplate).draw(at: CGPoint(x: 0, y: 2))
                Icons.check(side * 0.6).withRenderingMode(.alwaysTemplate).draw(at: CGPoint(x: size.width - side * 0.6, y: 0))
            }
        }.withRenderingMode(.alwaysTemplate)
    }

    /// Xử lý chạm nút tải cho bài đang phát.
    static func tapped(song: Song, from presenter: UIViewController, done: @escaping () -> Void) {
        Haptics.tap()
        switch state(for: song) {
        case .active:
            DownloadManager.shared.cancel(song.videoId)
            done()
        case .idle:
            DownloadManager.shared.start(song)
            done()
        case .done:
            DeleteDialogViewController.present(from: presenter, title: L("Xoá bản tải xuống"), message: song.title, onConfirm: {
                Library.shared.removeDownload(song)
                Toast.show(L("Đã xoá bản tải"))
                done()
            })
        }
    }
}
