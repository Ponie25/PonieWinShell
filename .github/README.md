# PonieWinShell

PonieShell chạy trên Windows 11 x64 bằng Rust, CXX-Qt và Qt Quick. Bar, Dock, Overview và Settings dùng chung một tiến trình. Giao diện dựa trên [PonieShadowShell tại f311fd2](https://github.com/Ponie25/PonieShadowShell/tree/f311fd2). Xem [giấy phép nguồn](../PonieBar/LICENSE-PonieShadowShell.txt) và [ghi chú về Qt](../native/tools/licenses/Qt.txt).

## Cài đặt

**Máy mới** · [Tải Setup.exe](https://github.com/Ponie25/PonieWinShell/releases/download/v1.1.0/Setup.exe) (Windows 11 x64). Đăng nhập bằng tài khoản quản trị, chạy Setup, xác nhận UAC bằng chính tài khoản đó, đọc giấy phép Komorebi và chọn Install. Bộ cài chưa ký Authenticode. Đối chiếu SHA-256 trên [trang phát hành](https://github.com/Ponie25/PonieWinShell/releases/tag/v1.1.0) trước khi chạy.

- Cần Internet và nên dành 8 GB trống cho lần cài đầu. Setup tải [AutoHotkey v2](https://github.com/AutoHotkey/AutoHotkey/releases/tag/v2.0.34), Rust và công cụ GNU tạm thời, kiểm tra SHA-256 rồi biên dịch Komorebi tại chỗ theo Cargo.lock. Quá trình mất vài phút hoặc lâu hơn tùy máy. Không cần cài sẵn Git, Rust, Python hay Visual Studio.
- [Giấy phép Komorebi 2.0](https://github.com/LGUG2Z/komorebi/blob/72aa4c97ade72b802a008bdba4bf59cca04df665/LICENSE.md) giới hạn mục đích sử dụng. Gói dành cho mục đích cá nhân được giấy phép cho phép. Setup nhúng [mã nguồn Komorebi tùy biến](https://github.com/Ponie25/PonieWinShell/releases/download/v1.1.0/komorebi-source.zip) dựa trên `72aa4c97`. Mã này bao gồm các bản sửa Scrolling, kéo ngang, chuyển workspace và cửa sổ nổi. Cấu hình ứng dụng lấy từ [dự án của LGUG2Z](https://github.com/LGUG2Z/komorebi-application-specific-configuration/tree/eeade178136050c3c7b5447e3644995e00446867). Bản đóng gói dùng tệp này khi build và tắt tính năng Git của shadow-rs.
- Shell ở `%LOCALAPPDATA%\Programs\PonieWinShell`. Komorebi, AutoHotkey, cấu hình và phím tắt ở `%ProgramFiles%\PonieWinShell\Komorebi`. Shell dùng mặc định tích hợp khi chưa có hồ sơ. Setup giữ nguyên `%USERPROFILE%\.config\rice` và không đổi PATH hệ thống.
- Hai tác vụ **PonieShell** và **PonieShell - Komorebi and AHK** chạy ngay và khi người cài đăng nhập, đều đặt Priority 1 (High). Chỉ tác vụ Komorebi và AHK chạy nâng quyền. Mở **PonieWinShell Settings** trong Start. Dùng `Win + ←/→` chuyển cột, `Win + ↑/↓` chuyển workspace và `Alt + T` bật tắt cửa sổ nổi.
- Dùng Setup cho máy mới. Nếu thấy PonieShell hoặc Komorebi đang chạy, tác vụ trùng tên hoặc thư mục đích đã tồn tại, bộ cài sẽ dừng. Xem nhật ký ở `%LOCALAPPDATA%\PonieWinShell-setup.log`. Gỡ qua **Settings → Apps → Installed apps** từ chính tài khoản đã cài. Update Center cập nhật riêng phần shell.

### Gói ZIP cho người đã có Komorebi

Tải gói `PonieWinShell-<phiên bản>-windows-x64.zip` từ [GitHub Releases](https://github.com/Ponie25/PonieWinShell/releases). Giải nén vào một thư mục riêng, có quyền ghi, chẳng hạn `%LOCALAPPDATA%\Programs\PonieWinShell`. Giữ nguyên toàn bộ cây thư mục. Gói này chỉ chứa shell. Komorebi và AutoHotkey được cài và quản lý riêng. Bố cục Scrolling và một số thao tác Overview cần bản Komorebi tương thích.

Chạy `PonieShell.exe shell` bằng quyền người dùng. Mở Settings bằng `PonieShell.exe ui`. Khi shell đang chạy, lệnh này mở Settings trong cùng tiến trình. Hồ sơ nằm ở `%USERPROFILE%\.config\rice`. Sao lưu trước khi đổi bản. Đừng đặt tài liệu cá nhân trong thư mục đã giải nén.

## Care và Update Center

- `PonieShell.exe ui --page care` mở **System → Care**. Bộ nhớ là working set. CPU đo trong một giây, 100% ứng với một bộ xử lý logic. Số liệu bao gồm cả Settings và được lấy lại mỗi 5 giây khi trang hiện. Komorebi và AHK chạy riêng.
- `PonieShell.exe ui --page update` mở **Update Center**. Bản mặc định kiểm tra GitHub sau 45 giây rồi mỗi ngày. Tắt **Check for updates** trong **Language & region** để chỉ kiểm tra khi bấm nút.
- **Update now** tải ZIP của bản ổn định có số phiên bản cao hơn, kiểm tra kích thước, SHA-256 do GitHub cung cấp và cấu trúc gói. SHA-256 kiểm tra tính toàn vẹn. Gói hiện chưa ký Authenticode. Cập nhật cần Windows PowerShell 5.1 và curl.exe của Windows.
- Shell khởi động lại và giữ bản trước cạnh thư mục cài trong `PonieWinShell-backup-…`. Nếu tiến trình mới thoát trong 5 giây đầu, trình cập nhật khôi phục thư mục cũ. Nhật ký nằm ở `%LOCALAPPDATA%\PonieShell\update.log`. Để quay lại thủ công, thoát shell, đổi tên thư mục hiện tại rồi trả thư mục sao lưu về tên ban đầu.

## Build

Dùng PowerShell 7 trong môi trường x64 Native Tools của Visual Studio 2022, MSVC v143, Windows SDK, Rust stable MSVC x64 và Qt 6.12.1 MSVC x64 với Qt Quick và windeployqt.

```powershell
$env:QMAKE = 'C:\Qt\6.12.1\msvc2022_64\bin\qmake.exe'
$env:Path = "$(Split-Path $env:QMAKE);$env:Path"
$crt = Join-Path $env:VCToolsRedistDir 'x64\Microsoft.VC143.CRT'
cargo test --locked --release --lib
$version = (cargo metadata --locked --no-deps --format-version 1 | ConvertFrom-Json).packages[0].version
$out = Join-Path $env:TEMP "PonieWinShell-$version-windows-x64"
.\native\tools\package.ps1 -Destination $out -CrtDirectory $crt
```

Khi phát hành, tăng phiên bản trong `native/Cargo.toml`, cập nhật `Cargo.lock` và tạo release ổn định có tag `vX.Y.Z` với tệp `PonieWinShell-X.Y.Z-windows-x64.zip`. Update Center chỉ nhận gói của repo này. Các commit chưa phát hành không kích hoạt cài đặt.

### Đóng gói Setup 1.1.0

Dùng Inno Setup 6.7.3, tải hai tệp `PonieWinShell-1.1.0-windows-x64.zip` và `komorebi-source.zip` từ bản phát hành 1.1.0 vào cùng thư mục. Script xác minh hai mã SHA-256 trước khi đóng gói. Khi nâng phiên bản, cập nhật tên và mã băm trong `package-setup.ps1`.

```powershell
.\native\tools\installer\package-setup.ps1 -Assets C:\Build\Assets
```

Thêm `-Smoke` để tạo `Smoke.exe` cài thử vào thư mục tạm, kiểm tra cấu hình và tạo định nghĩa tác vụ trong bộ nhớ. Chế độ này không đăng ký tác vụ, không chạy shell và không thêm mục vào Start. Dùng `Core\unins000.exe` trong thư mục thử để kiểm tra gỡ cài đặt.
