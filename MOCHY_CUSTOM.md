# Mochy Custom (NDAMOD)

Bản chỉnh sửa từ Mochy Remake. Tác giả gốc: Pucpucpuc (HGPhutJB). Giấy phép GPL-3.0.

## Khác bản gốc
- Bundle ID / DEB: `com.puc.mochy.nda.mod`; thư mục dữ liệu, Keychain và thư mục cài đặt riêng.
- Bỏ AppLock, mật khẩu gói Dev, đọc sách, Material 3, Liquid Glass, iPod Classic, video nền.
- Thanh tab, mini player, Poster, nút tải, màu lời: xem lịch sử commit.
- Cập nhật tải tay từ trang Releases của kho này (app không tự cập nhật).

## Giữ nguyên
- `BuildGuard` và thông báo bản không chính thức, `MochyOrigin`/`MochySeal`, credit, `UpdateConfig`.
- Backend, API, Premium, tài khoản, định dạng đồng bộ và sao lưu.

## Ghi chú CI
- Không đặt secret `UPDATE_SIGNING_KEY` bằng khoá khác cặp với `tools/update_pub.pem`, bước kiểm chữ ký sẽ lỗi.
