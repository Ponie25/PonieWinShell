<p align="center">
  <img src="assets/poniewinshell-1.2.png" width="100%" alt="PonieWinShell 1.2.0 cho Windows 11 với workspace cuộn, thanh Bar, Dock, khay ghim và bộ chọn hình nền">
</p>

<p align="center">
  <b>Desktop kiểu niri cho Windows 11, dựa trên <a href="https://github.com/Ponie25/PonieShadowShell/tree/f311fd2">PonieShadowShell</a>.</b><br>
  Trượt ngang giữa các cột, trượt dọc giữa các workspace. Ghim ứng dụng lên Dock và đưa biểu tượng khay thường dùng ra Bar.
</p>

<p align="center">
  <a href="https://github.com/Ponie25/PonieWinShell/releases/latest/download/Setup.exe"><img alt="Tải Setup.exe" src="https://img.shields.io/badge/Windows_11_x64-Setup.exe-8b7bff?style=for-the-badge&amp;labelColor=11111b"></a>
  <a href="https://github.com/Ponie25/PonieWinShell/releases/latest"><img alt="Bản phát hành" src="https://img.shields.io/github/v/release/Ponie25/PonieWinShell?style=for-the-badge&amp;logo=github&amp;labelColor=11111b&amp;color=1a1b26"></a>
  <a href="#build"><img alt="Rust và Qt Quick" src="https://img.shields.io/badge/Rust-Qt_Quick-9be9b4?style=for-the-badge&amp;logo=rust&amp;labelColor=11111b"></a>
  <a href="https://github.com/LGUG2Z/komorebi"><img alt="Komorebi Scrolling" src="https://img.shields.io/badge/Komorebi-Scrolling-f4a261?style=for-the-badge&amp;labelColor=11111b"></a>
</p>

<p align="center">
  <a href="#install">Cài đặt</a> · <a href="#features">Tính năng</a> · <a href="#keys">Phím tắt</a> · <a href="#updates">Cập nhật</a> · <a href="#build">Build</a> · <a href="#credits">Nguồn</a>
</p>

<a id="install"></a>
## Cài đặt

**Máy mới** · [Tải Setup.exe](https://github.com/Ponie25/PonieWinShell/releases/latest/download/Setup.exe) cho Windows 11 x64. Bộ cài chưa ký Authenticode. Đối chiếu SHA-256 với [trang phát hành](https://github.com/Ponie25/PonieWinShell/releases/latest) trước khi chạy.

1. Đăng nhập bằng tài khoản quản trị, dành khoảng 8 GB trống và giữ kết nối Internet. Xác nhận UAC bằng chính tài khoản đó.
2. Đọc [giấy phép Komorebi](https://github.com/LGUG2Z/komorebi/blob/72aa4c97ade72b802a008bdba4bf59cca04df665/LICENSE.md) rồi chọn **Install** nếu mục đích sử dụng của bạn phù hợp. Setup tải AutoHotkey v2 và công cụ build, kiểm tra SHA-256 và biên dịch Komorebi tại máy. Quá trình này có thể mất vài phút. Không cần cài trước Rust, Git, Python hay Visual Studio.
3. Khi Bar xuất hiện, nhấn **Ctrl + Esc** và tìm **PonieWinShell Settings**. Mở hai ứng dụng rồi dùng **Win + ← / →** để thử chuyển cột.

**Đã cài bằng Setup** · Mở **Settings → Update Center**, lưu công việc và dừng quay hoặc xuất video. Bấm **Update now** rồi xác nhận UAC bằng tài khoản đã cài. Setup cập nhật cả PonieShell, FFmpeg, Komorebi và AutoHotkey. Quá trình build có thể mất vài phút.

- Setup kiểm tra chủ sở hữu, thư mục cài và hai tác vụ khởi động. Sau khi build thành công, Setup sao lưu bản cũ cạnh hai thư mục cài, giữ `komorebi.json` đã tùy chỉnh, hồ sơ rice và tác vụ High, rồi cập nhật shell, Komorebi và AHK. Setup giữ nguyên script phím tắt đã tùy chỉnh. Nếu đã sửa script, hãy đối chiếu các phím mới trong `tools/niri-hotkeys.ahk` ở thư mục shell.
- Từ 1.1.0, 1.2.0 và 1.3.0, lần chuyển tiếp tải ZIP trước. Hãy để Update Center tự mở lại và tải tiếp Setup cùng phiên bản. Nếu hủy UAC hoặc mất mạng, hãy bấm **Check for updates** rồi **Update now** để hoàn tất phần còn thiếu.
- Từ 1.3.1, bản cài bằng Setup tải thẳng bộ cài. Nếu kiểm tra chủ sở hữu hoặc tác vụ thất bại, xem nhật ký ở bên dưới. Có thể [tải Setup mới nhất](https://github.com/Ponie25/PonieWinShell/releases/latest/download/Setup.exe) để chạy thủ công.

**Máy cài bằng bản r3 cũ** · Từ 1.5.0, Setup hỗ trợ chuyển bản `%ProgramFiles%\PonieShell\r3-horizontal-v2\Komorebi` có đúng hai tác vụ gốc và shell ở `%LOCALAPPDATA%\Programs\PonieWinShell`. Chạy Setup trực tiếp hoặc để Update Center cập nhật ZIP rồi chuyển tiếp sang Setup. Nếu cần, mở lại Update Center và bấm **Check for updates**. Khi Windows hỏi, xác nhận bằng tài khoản ban đầu. Những bản ZIP độc lập tiếp tục cập nhật riêng.

- Setup giữ thư mục Komorebi cũ, sao lưu định nghĩa hai tác vụ và thư mục shell. Cấu hình đi theo sang thư mục mới, chỉ đổi đường dẫn nội bộ đến `applications.json`. Bộ cài không ghi đè hồ sơ rice.
- Khi nâng cấp, Setup dừng shell trước Komorebi. Sau khi cài, Setup đợi Komorebi trả lời giao thức workspace v1 rồi mới mở shell và kiểm tra giao diện phản hồi. Nếu khởi động thất bại, Setup thử khôi phục phiên bản trước.

<details>
<summary>Thư mục, quyền khởi động và cách gỡ</summary>

- Shell ở `%LOCALAPPDATA%\Programs\PonieWinShell`. Komorebi, AutoHotkey và cấu hình phím ở `%ProgramFiles%\PonieWinShell\Komorebi`. Setup giữ hồ sơ `%USERPROFILE%\.config\rice` và không đổi PATH hệ thống.
- Hai tác vụ **PonieShell** và **PonieShell - Komorebi and AHK** chạy khi cài và khi đăng nhập, cùng mức ưu tiên High. Shell chạy bằng quyền thường. Komorebi và AHK chạy bằng quyền quản trị.
- Setup dừng nếu có tiến trình, tác vụ hoặc thư mục cài đặt xung đột. Xem `%LOCALAPPDATA%\PonieWinShell-setup.log`. Gỡ từ **Settings → Apps → Installed apps** bằng tài khoản đã cài.

</details>

<details>
<summary>Gói ZIP cho người đã có Komorebi</summary>

Tải `PonieWinShell-X.Y.Z-windows-x64.zip` từ [Releases](https://github.com/Ponie25/PonieWinShell/releases). Giải nén vào thư mục riêng có quyền ghi. Chạy `PonieShell.exe shell` bằng quyền thường và `PonieShell.exe ui` để mở Settings. ZIP gồm shell và FFmpeg. Bạn cần bản Komorebi tương thích cho Scrolling và các thao tác trong Overview.

</details>

### Điểm mới trong 1.6.0

- Vào **Settings → Appearance → Themes** để chọn DarkShadow hoặc Golden Gate. Golden Gate có Light, Dark và Auto theo chế độ ứng dụng Windows. Nút mặt trời hoặc mặt trăng ở Control Center chuyển nhanh giữa hai chế độ thủ công.
- **Win + W** mở trình chọn hình nền kể cả khi script Komorebi đang giữ phím Win. Golden Gate lấy màu nhấn từ ảnh nền theo Matugen 4.2.0. Khi bật màu bìa trong Vibe, màu bìa được ưu tiên lúc phát nhạc.
- **Live Glass** là tùy chọn trong Golden Gate. Khi bật, hiệu ứng lấy khung hình bằng Windows Graphics Capture trên GPU. Các cửa sổ dùng hiệu ứng có thể bị ẩn khi chụp hoặc chia sẻ màn hình. Tắt Live Glass trước khi chia sẻ giao diện shell.
- Có thể kéo nút từ Control Center lên bar và kéo để sắp xếp Dock. Bản này cũng sửa chiều rộng tối thiểu trong Komorebi và thao tác đóng cửa sổ ở Overview.

### Điểm mới trong 1.5.0

- **DarkShadow Settings → Desktop → Komorebi → Workspaces** cho phép ghim workspace và chỉnh bố cục theo từng workspace. Xem thêm phím tắt trong **System → Keybinds**.
- Cập nhật viền khi cuộn ngang và khi ngắt chuyển động. Overview kiểm tra lại cửa sổ và workspace trước khi áp dụng thao tác.
- Nên dùng Setup để cập nhật cùng lúc shell, Komorebi và phím tắt. Nếu quản lý Komorebi riêng, hãy dùng fork tương ứng trong thư mục [komorebi](../komorebi).

### Điểm mới trong 1.4.1

- Lời bài hát tiếp tục chạy theo tốc độ phát khi ứng dụng gửi mốc thời gian thưa. Khi phát lại sau lúc tạm dừng, đồng hồ lời bỏ qua thời gian nghỉ. Đổi bài sẽ xóa ngay lời cũ.
- Settings tải trang đang mở trước. Overview chuẩn bị hình nền và lớp tìm kiếm trước khi zoom. Visualizer đánh thức cửa sổ trong suốt khi có phổ âm thanh mới.
- Recorder cho chọn độ phân giải trong Settings. Shell giữ kích thước con trỏ khi kết thúc quay và có thêm trang chọn con trỏ.
- Widget Profile lấy ảnh tài khoản Windows. Thanh workspace mặc định có bốn ô. Overview thêm một ô trống sau workspace cuối có cửa sổ.
- Bản Setup cập nhật cách xử lý phím Win khi mở Overview. Bản ZIP giữ nguyên bộ phím tắt riêng của bạn.

### Điểm mới trong 1.4.0

- **Settings → Desktop → Komorebi** có 5 nhóm chỉnh bố cục, viền, màu viền, thanh thẻ và chuyển động. Số cột chỉ áp dụng cho workspace Scrolling đang chọn. Các thay đổi khác lưu trong `windows-tools.json` thuộc hồ sơ rice.
- **Win + kéo chuột trái** trên cửa sổ xếp ô để xem vị trí thả. Đưa con trỏ tới giữa mép trên hoặc dưới của cửa sổ đích để xếp chung cột, hoặc mép trái và phải để tách cột.
- **Gaming** dùng workspace nổi tạm thời cho HoYoPlay và Genshin. Setup cập nhật quy tắc của cấu hình mặc định cũ. Nếu đã sửa cấu hình, hãy đối chiếu các quy tắc trong [preset mới](../native/tools/installer/komorebi.json). Giữ đường dẫn ứng dụng của máy.
- Thao tác kéo mới cần cả Komorebi và AutoHotkey đi kèm Setup 1.4.0. Bản ZIP chỉ cập nhật shell và công cụ đi kèm, giữ nguyên trình quản lý cửa sổ riêng.

<a id="features"></a>
## Tính năng

| Khu vực | Cách dùng |
| --- | --- |
| **Workspaces** | Xếp cửa sổ theo cột cuộn ngang. Dùng hết workspace cuối, bạn có thêm một workspace trống. Khi rời workspace trống, các workspace phía sau dồn lên cùng cột và cửa sổ nổi. Workspace có tên riêng được giữ lại. |
| **Overview** | Xem cửa sổ theo workspace, chọn cửa sổ để chuyển tới hoặc kéo sang workspace khác. |
| **Bar & Dynamic Island** | Theo dõi workspace, ứng dụng đang chọn, đồng hồ và trình phát nhạc. Đổi bố cục trong DarkShadow Settings. |
| **Tray** | Bấm mũi tên để mở khay. Chọn biểu tượng cần ghim trong **Settings → Bar → Tray icons**. Chuột phải hiện menu của shell với ứng dụng tương thích, các ứng dụng khác giữ menu gốc. |
| **Gaming** | Mở bảng theo dõi CPU, GPU, RAM, chỉnh âm lượng từng ứng dụng, bật Gaming mode hoặc quay màn hình. |
| **Record** | Bắt đầu từ Control Center hoặc Gaming. Dynamic Island hiện thời gian, mic và nút dừng. Sau khi lưu, dùng RecCard để xem trước, cắt video, xuất GIF hoặc bấm Copy. |
| **Desktop & Komorebi** | Chuột phải trên nền mở menu desktop. Giữ Shift để dùng menu Windows. Chỉnh khoảng cách và đặt quy tắc cửa sổ trong Settings. |
| **Dock** | Mở, ghim và chuyển ứng dụng. **End task** trong menu chuột phải kết thúc ngay tiến trình, có thể đóng nhiều cửa sổ và làm mất dữ liệu chưa lưu. |
| **Launcher & Control Center** | Tìm ứng dụng, chỉnh âm lượng, điều khiển nhạc, xem thông báo và mở menu nguồn. |
| **Wallpaper & Capture** | Thêm hình vào `Pictures\Wallpapers` rồi mở bộ chọn để đổi nền với hiệu ứng vòng tròn. Ảnh chụp mới được lưu ở `Pictures\PonieShell\Captures`. |
| **DarkShadow Settings** | Chỉnh màu, chuyển động, widget desktop, Bar, Dock và phím tắt. Xem RAM, CPU của shell trong Care và kiểm tra bản mới trong Update Center. |

### Quay màn hình

Setup và ZIP đã kèm FFmpeg 9.0.2 trong `tools`. Cần GPU NVIDIA có bộ mã hóa H.264 NVENC và driver tương thích. Trên máy không có NVENC, các tính năng khác của shell vẫn dùng được. Không có chế độ quay bằng CPU.

Nhấn **Win + Shift + R** để bắt đầu hoặc dừng. Video mặc định lưu trong `Videos\PonieShell\Recordings`. FFmpeg chạy khi quay hoặc xử lý video. Xuất GIF không tự thay nội dung clipboard.

<a id="keys"></a>
## Phím tắt

| Phím mặc định | Thao tác |
| --- | --- |
| `Ctrl + Esc` hoặc `Alt + Space` | Mở Launcher |
| `Win + ← / →` | Chọn cột hoặc cửa sổ nổi trong cùng lớp |
| `Win + ↑ / ↓` | Chuyển workspace |
| `Win + Shift + 1…9 / 0` | Chuyển cửa sổ và đi theo tới workspace 1–10, tối đa đến workspace trống kế tiếp |
| `Alt + T` · `Win + Ctrl + V` | Bật/tắt chế độ nổi · Đổi lớp nổi và lớp xếp cột |
| `Win + W` · `Win + Shift + W` | Chọn hình nền · Gom hoặc tách cột |
| `Win + A` · `Win + N` | Mở Control Center · Xem thông báo khi có quyền truy cập |
| `Win + G` · `Win + Shift + G` | Mở Gaming · Mở Xbox Game Bar nếu có |
| `Win + Shift + R` | Bắt đầu hoặc dừng quay màn hình |
| `Print Screen` · `Shift + Print Screen` | Chụp vùng · Chụp toàn màn hình |
| `Win + Ctrl + Shift + F11` | Tạm trả taskbar và phím Win cho Explorer, bấm lại để khôi phục |

Bấm riêng **Win trái hoặc phải** không mở menu khi PonieShell quản lý desktop. Để dùng lại Win mở Launcher, đổi `standaloneWinLauncher` thành `true` trong [niri-hotkeys.ahk](../native/tools/installer/niri-hotkeys.ahk) của bản cài và nạp lại AHK. Explorer vẫn chạy nền. Nếu shell ngừng phản hồi, AHK sẽ hiện lại taskbar.

<a id="updates"></a>
## Care và Update Center

- `PonieShell.exe ui --page care` mở **System → Care**. Bộ nhớ là working set. CPU đo trong một giây, 100% ứng với một bộ xử lý logic. Số liệu bao gồm cả Settings và được lấy lại mỗi 5 giây khi trang hiện. Komorebi và AHK chạy riêng.
- `PonieShell.exe ui --page update` mở **Update Center**. Bản mặc định kiểm tra GitHub sau 45 giây rồi mỗi ngày. Tắt **Check for updates** trong **Language & region** để chỉ kiểm tra khi bấm nút.
- **Update now** kiểm tra kích thước và SHA-256 của tệp từ bản phát hành ổn định trên GitHub. Chỉ bộ cài đã qua kiểm tra mới yêu cầu UAC. Bộ cài chưa ký Authenticode. Cập nhật cần Windows PowerShell 5.1 và curl.exe của Windows.
- **Cập nhật nhanh cho bản ZIP** · Từ phiên bản đang chạy 1.3.2, Update Center ưu tiên gói delta nếu dung lượng nhỏ hơn ZIP đầy đủ. Trình cập nhật tải tệp thay đổi, sao chép tệp dùng lại vào thư mục tạm và kiểm tra SHA-256 trước khi khởi động lại. Nếu thiếu tệp, sai mã băm hoặc không tải được delta, trình cập nhật tự dùng ZIP đầy đủ. Khi cài thủ công, luôn chọn ZIP có đuôi `-windows-x64.zip`.
- **Bản ZIP và cài thủ công** chỉ cập nhật shell và FFmpeg, giữ nguyên Komorebi, AutoHotkey và startup riêng. Shell khởi động lại và giữ bản trước cạnh thư mục cài trong `PonieWinShell-backup-…`. Nếu tiến trình mới thoát trong 5 giây đầu, trình cập nhật khôi phục thư mục cũ. Nhật ký nằm ở `%LOCALAPPDATA%\PonieShell\update.log`. Để quay lại thủ công, thoát shell, đổi tên thư mục hiện tại rồi trả thư mục sao lưu về tên ban đầu.

<a id="build"></a>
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

Script tải và kiểm tra FFmpeg tự động. Có thể truyền `-FFmpegArchive` với đường dẫn đến `ffmpeg-9.0.2-essentials_build.zip` đã tải sẵn.

Để tạo thêm gói `PonieWinShell-X.Y.Z-delta-x64.zip`, truyền `-DeltaBase $base0,$base1` cho `package.ps1` với các thư mục giải nén từ ZIP chính thức đã kiểm tra. Gói chỉ dùng lại các tệp giống hệt nhau ở mọi thư mục gốc và bản mới. Đăng gói delta cùng ZIP đầy đủ. Kiểm tra các tệp sau khi dựng lại có SHA-256 khớp ZIP đầy đủ và thử trường hợp tệp cũ bị sửa.

### Đóng gói Setup

Fork [Komorebi](../komorebi) có Cargo workspace và lockfile riêng trong cùng repo. Build từ checkout Git của đúng phiên bản. Bộ cài dùng Inno Setup 6.7.4 và ZIP shell kèm tệp `.zip.sha256` do `package.ps1` vừa tạo. Script đóng gói sẽ tạo `komorebi-source.zip` từ các tệp được Git theo dõi trong `komorebi/` và đưa mã nguồn vào Setup để build trên máy đích.

```powershell
cargo test --locked --manifest-path komorebi/Cargo.toml -p komorebi -p komorebic -p komorebi-layouts -p komorebi-scrolling -- --test-threads=1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\native\tests\installer.ps1
.\native\tools\installer\package-setup.ps1 -Assets (Split-Path -Parent $out)
```

Thêm `-Smoke` để tạo `Smoke.exe` cài thử vào thư mục tạm, kiểm tra cấu hình và tạo định nghĩa tác vụ trong bộ nhớ. Chế độ này không đăng ký tác vụ, không chạy shell và không thêm mục vào Start. Dùng `Core\unins000.exe` trong thư mục thử để kiểm tra gỡ cài đặt.

<a id="credits"></a>
## Nguồn và giấy phép

- Golden Gate dùng phong cách và bộ dựng kính từ [RustyMacOS của ndhuy05](https://github.com/ndhuy05/RustyMacOS/tree/1b5ebe57fdeaf15b4d54139ca11832b4332127ba), bao gồm shader [lens.hlsl](../native/src/lens.hlsl). Xem [cách tích hợp trên Windows](../ponieshell/qml/LiquidGlass/PONIESHELL.md).
- Màu hình nền dùng quy trình của [Matugen 4.2.0](https://github.com/InioX/matugen/tree/v4.2.0) với [material-colors 0.4.2](https://crates.io/crates/material-colors/0.4.2) và [image 0.25.10](https://crates.io/crates/image/0.25.10).

- [PonieShadowShell](https://github.com/Ponie25/PonieShadowShell/tree/f311fd2) của Ponie25 dựa trên [DarkShadowShell](https://github.com/shadowww-dev/DarkShadowShell). Xem [giấy phép nguồn](../PonieBar/LICENSE-PonieShadowShell.txt) và [ghi chú về Qt](../native/tools/licenses/Qt.txt).
- [Komorebi tùy chỉnh](../komorebi) dựa trên [72aa4c97](https://github.com/LGUG2Z/komorebi/tree/72aa4c97ade72b802a008bdba4bf59cca04df665), dùng [cấu hình ứng dụng](https://github.com/LGUG2Z/komorebi-application-specific-configuration/tree/eeade178136050c3c7b5447e3644995e00446867) của LGUG2Z và tắt tính năng Git của shadow-rs khi build. [Giấy phép Komorebi](https://github.com/LGUG2Z/komorebi/blob/72aa4c97ade72b802a008bdba4bf59cca04df665/LICENSE.md) áp dụng riêng cho thành phần này.
- [FFmpeg 9.0.2](https://www.gyan.dev/ffmpeg/builds/) chạy riêng theo GPLv3. Xem [thông tin bản build](../native/tools/licenses/FFmpeg.txt) và [mã nguồn FFmpeg](https://github.com/Ponie25/PonieWinShell/releases/download/v1.4.0/ffmpeg-9.0.2.tar.xz).
- Phím tắt dùng [AutoHotkey v2.0.34](https://github.com/AutoHotkey/AutoHotkey/releases/tag/v2.0.34). Ảnh bìa là minh họa dựa trên giao diện Windows của PonieWinShell.
