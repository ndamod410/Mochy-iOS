# Bàn giao Mochy Custom, Mod V1.1.2

Ngày bàn giao: 02/01/2027. Phiên bản app gốc: 0.20.8. Phiên bản mod: V1.1.2.
Gốc: Mochy Remake (`HGPhutJB/Mochy-iOS`). Bản mod: `ndamod410/Mochy-iOS`.

> **Trạng thái kiểm thử:** trợ lý chưa biên dịch và chưa thử trên máy thật ở bất kỳ phiên bản nào (không có Xcode). Xem mục 8.

## 1. Định danh và dữ liệu

| Mục | Giá trị |
|---|---|
| Tên app | Mochy Custom |
| Bundle ID và DEB Package | `com.puc.mochy.nda.mod` |
| Thư mục DEB | `/Applications/MochyCustom.app`, tệp chạy `MochyCustom` |
| Keychain service | `com.puc.mochy.nda.mod.accounts` |
| Thư mục dữ liệu | `MochyCustom` (thư viện), `MochyCustomFonts`, `MochyCustomBackup`, `MochyCustom-AutoEQ`, `MochyCustom-lyric-translations`, `MochyCustomUpdates` |
| iOS tối thiểu | 12.2, arm64 |

- App cài song song với Mochy Remake, không dùng chung dữ liệu cục bộ.
- Backend, API, tài khoản, Premium giữ như bản gốc. Hai app cùng tài khoản dùng chung dữ liệu đồng bộ cloud.
- Tệp sao lưu tương thích hai chiều với Mochy Remake.

## 2. Tính năng đã gỡ

- AppLock (khóa mật khẩu khi mở app).
- Mật khẩu và mã hóa gói cập nhật Dev.
- Đọc sách (và phạm vi Sách trong Tìm kiếm).
- Giao diện Material 3. Còn hai giao diện: “Gốc” và “Mochy Remake”.
- Chế độ Liquid Glass.
- Trình phát iPod Classic.
- Video làm nền khi phát.
- Tự thu gọn thanh tab khi cuộn; vuốt lên mini player để mở Now Playing.
- Nút Cài đặt ở góc trên Trang chủ (đã chuyển xuống thanh tab).

## 3. Giao diện và tính năng mới

### Thanh tab
- Ba tab: Trang chủ, Thư viện, Cài đặt; nút Tìm kiếm tròn riêng.
- Mọi giao diện dùng chung kiểu của giao diện “Gốc”: cao 58pt, viên chọn bầu dục cách viền 4pt.
- Khi mở rộng, cả hàng thẳng mép với mini player (lề 12pt).
- Nền kính trong khoảng 70%. Chấm đỏ trên tab Cài đặt khi có bản mới.

### Mini player
- Vuốt xuống để thu nhỏ, vuốt lên để mở rộng. Chạm viên tab đã thu gọn cũng mở rộng.
- Giữ khoảng 0,18 giây rồi kéo để kéo giãn. Chạm để mở Now Playing.
- Ảnh bìa lớn hơn, cách đều mép trên dưới; thanh tiến trình bắt đầu từ vị trí chữ.

### Now Playing và Poster
- Nút tải nằm trên nút thích: chưa tải, đang tải (chạm để hủy), đã tải (chạm để xóa, có xác nhận).
- Poster: đổi chỗ hai nút chuyển bài; chạm tên bài hoặc nghệ sĩ để mở trang nghệ sĩ.
- Thanh tiến trình cố định trong viền bìa, kéo dài sát hai mép, không có nút tròn. Số thời gian nằm phía trên, đậm, 14.4pt.
- Đang giữ để tua thì thanh chỉ theo ngón tay.
- Sóng nhạc 20 thanh, chia đều từ trái sang phải, 30 khung hình/giây.
- Màu theo chủ đề cho sóng nhạc (mặc định bật) và lời bài hát (mặc định tắt). Giao diện Gốc chỉnh ở nút “Sửa” trong màn đổi giao diện; Mochy Remake chỉnh màu lời trong menu trình phát.

### Cài đặt và khác
- Thông báo một lần ở lần mở đầu: “Phiên bản này được custom bởi NDAMOD. Tác giả gốc: Pucpucpuc”, nút “Đẳng cấp Vll”.
- Màn Credit thêm mục đầu “Custom by NDAMOD😎”.
- Sửa thẻ tài khoản bị lệch và thanh trượt Audio Lab tràn sang phải.
- Dòng phiên bản hiện cả phiên bản mod.

## 4. Sửa lỗi và hiệu năng

| Lỗi | Cách sửa | Tệp |
|---|---|---|
| Nhạc đứng ở khoảng 0:59 | Link YouTube trực tiếp đi qua bộ tải theo đoạn ngay từ đầu (đoạn đầu 192 KiB, sau đó 768 KiB) | `ChunkedLoader`, `PlayerEngine` |
| Nhạc khựng khi đóng mở Poster | Giữ bộ đọc âm thanh suốt bài, không gắn rồi gỡ giữa chừng | `AudioFXSettings`, `PlayerEngine` |
| Sóng nhạc lúc có lúc không | Màn dựng sẵn không còn tắt sóng của màn đang hiện; gắn lỗi thì thử lại tối đa 3 lần | `NowPlayingViewController`, `PlayerEngine` |
| Không có sóng với luồng HLS (SoundCloud, luồng dự phòng YouTube) | Tải thêm một bản, giải mã ra PCM để vẽ sóng; tốn thêm dữ liệu, bỏ qua bài dài hơn 10 phút | `HLSSpectrum` |
| Tốn RAM trên máy 1 GB | Bộ nhớ ảnh giới hạn 40 MB | `ImageLoader` |

## 5. Cập nhật trong app (`ModUpdater`)

- Nguồn: Releases của `ndamod410/Mochy-iOS`. Kênh Ổn định đọc `releases/latest`, kênh Nhà phát triển đọc tag `dev`.
- So phiên bản mod trước, cùng phiên bản thì so số build (`github.run_number`). Không hạ phiên bản mod.
- Kiểm tra HTTPS, tên miền và đường dẫn GitHub, kích thước, SHA-256, app ID, kênh.
- Secret `UPDATE_SIGNING_KEY` (khóa ECDSA P-256, dạng PEM) là tùy chọn. Có secret thì app bắt buộc chữ ký hợp lệ.
  Tạo khóa: `openssl ecparam -genkey -name prime256v1 -noout -out mod_key.pem`. Không đưa tệp khóa vào mã nguồn.
- App không tự cài: tải xong người dùng mở bằng Sileo hoặc ESign.
- `Updater.swift` của bản gốc còn trong mã (cung cấp kiểu dữ liệu và hàm xác minh), giao diện không gọi tới.

## 6. Build và phát hành

- Đẩy lên `main`: tự build bằng `macos-15` và phát hành bản dev. Chỉ sửa tệp `.md` thì không build.
- Chạy tay: Actions → “Build and release” → chọn kênh (`dev`, `stable`) và máy (`macos-15`, `macos-latest`, `macos-15-intel`). Nhánh Intel có bước `brew unlink openssl@1.1`.
- Kết quả: IPA, DEB, `update.json`, `SHA256SUMS.txt`. Log lỗi: `mochyios-build.log` ở nhánh `ci-logs`.
- `deploy-server.yml` chỉ chạy tay; không cấp secret Cloudflare cho kho mod.
- Tăng phiên bản mod: sửa `MochyModVersion` trong `app/Info.plist` và giá trị dự phòng trong `ModInfo.version` (`Sources/Custom.swift`).
- Thư mục `build/` được giữ trống trong gói bàn giao. Git không lưu thư mục trống và `.gitignore` bỏ qua `build/`; `build.sh` tự tạo khi chạy.

## 7. Lưu ý khi sửa tiếp

- `DevGate` còn `pbkdf2`, `hex`, `rounds` cho Premium. Đổi là key Premium đã cấp không còn khớp.
- Giữ đủ trường trong `CloudBlob` (kể cả `video` dù đã gỡ video nền), nếu không đồng bộ sẽ làm mất cài đặt ở Mochy Remake.
- `SpotifyCanvas.swift` vẫn cần cho Trang chủ Spotify và đăng nhập.
- `UpdateConfig.appId` được dùng cho tệp sao lưu; đổi là không nhập được sao lưu từ bản gốc.
- Chuỗi tiếng Anh nằm trong JSON ở `EnglishStrings.swift`; thêm chuỗi `L("…")` mới thì thêm bản dịch.
- Mã Material cũ đã tắt (`Mat.active` luôn `false`) nhưng chưa xóa.
- Quy tắc của chủ dự án: khi chỉnh sửa, chỉ giao các tệp đã sửa và giữ nguyên đường dẫn, trừ khi được yêu cầu giao toàn bộ.

## 8. Chưa xác minh và còn lại

Cần thử trên máy thật, ưu tiên iPhone 6 (iOS 12.5.x):

1. Build bằng GitHub Actions thành công.
2. Phát bài YouTube qua 1:30 và tua giữa bài (lỗi 0:59).
3. Đóng mở Poster khi đang phát; sóng nhạc với YouTube và SoundCloud.
4. Cử chỉ mini player, bố cục thanh tab và Poster.
5. Cài song song; trên jailbreak, thư mục dữ liệu và Keychain có tách thật không.
6. Đăng nhập, Premium, đồng bộ, sao lưu, cập nhật hai kênh.

Chưa làm so với kế hoạch ban đầu: hạ iOS tối thiểu xuống 12.0 (cần nhúng Swift runtime), đo hiệu năng trước và sau.

Kiểm tra đã chạy: `bash -n build.sh`, đọc YAML/plist, `node --check server/worker.mjs`, phân tích cú pháp Swift bằng tree-sitter (chỉ báo một điểm ở `AndroidSearch.swift`, có từ mã gốc). Không bước nào kiểm tra kiểu dữ liệu Swift.

## 9. Danh sách tệp so với mã gốc 0.20.8

**Thêm:** `Sources/Custom.swift`, `Sources/HLSSpectrum.swift`, `Sources/ModUpdater.swift`, `handoff/HANDOFF.md`.

**Xóa:** `Sources/AppLock.swift`, `BookReader.swift`, `BookSources.swift`, `Books.swift`, `BooksViewController.swift`, `IpodPlayer.swift`, `LiquidGlass.swift`, `SecretPad.swift`, `app/Resources/LiquidGlass.metal`, `tools/encrypt_dev.py`.

**Sửa:**
- Cấu hình và CI: `build.sh`, `app/Info.plist`, `deb/DEBIAN/control`, `postinst`, `tools/make_manifest.py`, `.github/workflows/build.yml`, `deploy-server.yml`, `README.md`, `NOTICE`.
- `Sources/`: `AccountBanner`, `AccountSync`, `AndroidSettingsHub`, `AppDelegate`, `AppFont`, `AudioFXSettings`, `AudioLab`, `BackupManager`, `ChunkedLoader`, `CreditsViewController`, `DevGate`, `EnglishStrings`, `FloatingTabBar`, `Glass`, `HomeViewController`, `IconScopeControl`, `ImageLoader`, `Library`, `LyricTranslator`, `Lyrics`, `Material`, `MiniPlayerView`, `NowPlayingViewController`, `Onboarding`, `PlayerComponents`, `PlayerEngine`, `PlayerStylePicker`, `PlaylistOrbit`, `PosterLyrics`, `PosterPlayer`, `PosterRing`, `Recognizer`, `RootViewController`, `SearchViewController`, `SettingsViewController`, `SkinStudioViewController`, `Splash`, `Updater`.
