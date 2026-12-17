# PonieWinShell

PonieShell chạy trên Windows 11 x64 bằng Rust, CXX-Qt và Qt Quick. Bar, Dock, Overview và Settings dùng chung một tiến trình. Giao diện dựa trên [PonieShadowShell tại f311fd2](https://github.com/Ponie25/PonieShadowShell/tree/f311fd2). Xem [giấy phép nguồn](../PonieBar/LICENSE-PonieShadowShell.txt) và [ghi chú về Qt](../native/tools/licenses/Qt.txt).

## Cài đặt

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
