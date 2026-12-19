//! Windows values from SettingsBackend.systemInfo.
use serde_json::{json, Value};
use windows_sys::Win32::System::{Registry::*, SystemInformation::*};

pub(crate) fn read(key: &str, name: &str) -> String {
    let wide = |s: &str| s.encode_utf16().chain([0]).collect::<Vec<_>>();
    let mut buf = vec![0u16; 32768];
    let mut bytes = (buf.len() * 2) as u32;
    // Input keys and the output buffer are valid for this call. Read strings only.
    let code = unsafe {
        RegGetValueW(
            HKEY_LOCAL_MACHINE,
            wide(key).as_ptr(),
            wide(name).as_ptr(),
            RRF_RT_REG_SZ | RRF_RT_REG_EXPAND_SZ,
            std::ptr::null_mut(),
            buf.as_mut_ptr().cast(),
            &mut bytes,
        )
    };
    if code != 0 {
        return String::new();
    }
    String::from_utf16_lossy(&buf[..(bytes as usize / 2).saturating_sub(1)])
        .trim()
        .to_owned()
}
// UserCard.qml @ f311fd2 reads ~/.face. Windows stores the current picture
// under the user's SID, alongside pictures for other accounts on the machine.
pub(crate) fn account_picture() -> Option<std::path::PathBuf> {
    use windows_sys::Win32::{
        Foundation::{CloseHandle, LocalFree},
        Security::{Authorization::ConvertSidToStringSidW, *},
        System::Threading::{GetCurrentProcess, OpenProcessToken},
    };

    #[repr(C)]
    struct UserBuffer {
        user: TOKEN_USER,
        sid: [u8; SECURITY_MAX_SID_SIZE as usize],
    }
    // TOKEN_USER points into the same aligned buffer. Convert the SID while
    // that buffer is alive and release the string allocated by Windows.
    let sid = unsafe {
        let mut token = std::ptr::null_mut();
        if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) == 0 {
            return None;
        }
        let mut buffer = std::mem::MaybeUninit::<UserBuffer>::uninit();
        let mut bytes = 0;
        let ok = GetTokenInformation(
            token,
            TokenUser,
            buffer.as_mut_ptr().cast(),
            std::mem::size_of::<UserBuffer>() as u32,
            &mut bytes,
        );
        CloseHandle(token);
        let mut text = std::ptr::null_mut();
        if ok == 0 || ConvertSidToStringSidW((*buffer.as_ptr()).user.User.Sid, &mut text) == 0 {
            return None;
        }
        let sid = windows::core::PCWSTR(text).to_string();
        LocalFree(text.cast());
        sid.ok()?
    };
    let key = format!(r"SOFTWARE\Microsoft\Windows\CurrentVersion\AccountPicture\Users\{sid}");
    // RoundImage requests 256 px. Prefer a medium rendition when available.
    [448, 424, 240, 208, 192, 1080, 96, 64, 48, 40, 32]
        .into_iter()
        .map(|size| std::path::PathBuf::from(read(&key, &format!("Image{size}"))))
        .find(|path| path.is_file())
}

pub fn info(os: &str, kernel: &str, qt: &str) -> Value {
    let cpu = read(
        r"HARDWARE\DESCRIPTION\System\CentralProcessor\0",
        "ProcessorNameString",
    );
    let display = read(r"HARDWARE\DEVICEMAP\VIDEO", r"\Device\Video0");
    let gpu = display
        .get(r"\Registry\Machine\".len()..)
        .map(|s| read(s, "DriverDesc"))
        .unwrap_or_default();
    let mut mem = MEMORYSTATUSEX {
        dwLength: std::mem::size_of::<MEMORYSTATUSEX>() as u32,
        ..Default::default()
    };
    // The size field is set for GlobalMemoryStatusEx. GetTickCount64 takes no arguments.
    let (ok, minutes) = unsafe { (GlobalMemoryStatusEx(&mut mem), GetTickCount64() / 60000) };
    let ram = if ok != 0 {
        format!("{:.1} GB", mem.ullTotalPhys as f64 / 1073741824.)
    } else {
        String::new()
    };
    json!({"os":os,"version":env!("CARGO_PKG_VERSION"),"kernel":kernel,"qs":qt,"rust":env!("PONIE_RUSTC"),"cpu":cpu,"gpu":gpu,"mem":ram,"up":format!("{} h {} min",minutes/60,minutes%60)})
}

// rice-perf @ f311fd2. On Windows Settings shares the shell process.
// Use the resident working set (the RSS fallback), not committed bytes.
pub fn performance() -> Option<Value> {
    use windows_sys::Win32::Foundation::FILETIME;
    use windows_sys::Win32::System::{ProcessStatus::*, Threading::*};
    fn ticks() -> Option<u64> {
        let mut times = [FILETIME::default(); 4];
        let [created, exited, kernel, user] = &mut times;
        if unsafe { GetProcessTimes(GetCurrentProcess(), created, exited, kernel, user) } == 0 {
            return None;
        }
        let sum = |t: &FILETIME| (u64::from(t.dwHighDateTime) << 32) | u64::from(t.dwLowDateTime);
        Some(sum(kernel) + sum(user))
    }
    let start = std::time::Instant::now();
    let before = ticks()?;
    std::thread::sleep(std::time::Duration::from_secs(1));
    let cpu = ticks()?.saturating_sub(before) as f64 / 100_000.0 / start.elapsed().as_secs_f64();
    let mut counters = PROCESS_MEMORY_COUNTERS::default();
    let size = std::mem::size_of_val(&counters) as u32;
    if unsafe { K32GetProcessMemoryInfo(GetCurrentProcess(), &mut counters, size) } == 0 {
        return None;
    }
    let mem = counters.WorkingSetSize;
    Some(json!({"total":mem,"rows":[{"name":"PonieShell","mem":mem,"count":1,"cpu":cpu}]}))
}
