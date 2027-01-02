import UIKit

/// Bố cục cho màn hình cỡ iPad.
///
/// Ứng dụng khai là app iPhone (`UIDeviceFamily` chỉ có 1) và được ép chạy đầy màn hình trên iPad, nên `userInterfaceIdiom` vẫn là `.phone`:
/// phải nhận biết theo kích thước màn hình. iPhone lớn nhất có cạnh ngắn 430pt, iPad nhỏ nhất (mini) 744pt.
/// Ở chế độ tương thích (khung iPhone giữa màn iPad) màn hình báo cỡ iPhone nên vẫn dùng bố cục iPhone.
enum PadLayout {
    /// Cạnh ngắn tối thiểu (điểm) để coi là màn hình cỡ iPad.
    static let minimumSide: CGFloat = 700

    static func isActive(_ size: CGSize) -> Bool {
        return min(size.width, size.height) >= minimumSide
    }

    /// Máy đang chạy có màn hình cỡ iPad không (dùng khi dựng view, trước khi biết khung).
    static var device: Bool { return isActive(UIScreen.main.bounds.size) }

    // MARK: Số đo chung theo bản demo đã chốt (khung 1024×1366)

    /// Lề hai bên của nội dung.
    /// Bố cục iPad chỉ áp cho giao diện kiểu Android (mặc định); các kiểu khác giữ nguyên.
    static var styled: Bool { return UIStyle.android && device }
    static let margin: CGFloat = 32

    /// Hệ số chữ và khoảng cách cho iPad nhỏ hơn khung demo (cạnh ngắn 1024pt): iPad mini, 9,7" thu lại, tối thiểu 0,7.
    static func scale(side: CGFloat) -> CGFloat { return min(1, max(0.7, side / 1024)) }
    /// Lề hai bên của thanh dưới và khoảng cách giữa thanh tab, thanh phát và nút Tìm kiếm.
    static let barMargin: CGFloat = 28
    static let barSpacing: CGFloat = 12
    /// Thanh dưới cách mép dưới màn hình.
    static let barBottom: CGFloat = 20

    /// Bề rộng thanh tab: 420 trên màn 1024, hẹp dần trên màn nhỏ hơn.
    static func tabWidth(screenWidth: CGFloat) -> CGFloat {
        return min(420, max(276, (screenWidth * 0.41).rounded()))
    }
}
