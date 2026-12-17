use std::{
    ffi::c_void,
    ptr::{null, null_mut},
};
use windows::Win32::System::Com::*;
use windows_sys::Win32::{
    Networking::WinHttp::*,
    UI::{Shell::ShellExecuteW, WindowsAndMessaging::*},
};
pub fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain([0]).collect()
}
pub fn quote(s: &str) -> String {
    use std::fmt::Write;
    let mut out = String::new();
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || b"-_.~/".contains(&b) {
            out.push(b as char)
        } else {
            write!(out, "%{b:02X}").unwrap()
        }
    }
    out
}
pub fn from_buf(s: &[u16]) -> String {
    String::from_utf16_lossy(&s[..s.iter().position(|&u| u == 0).unwrap_or(s.len())])
}
pub fn open(s: &str) -> bool {
    if s.is_empty() || s.contains('\0') {
        return false;
    }
    unsafe {
        ShellExecuteW(
            null_mut(),
            null(),
            wide(s).as_ptr(),
            null(),
            null(),
            SW_SHOWNORMAL,
        ) as usize
            > 32
    }
}
pub fn pid(id: usize) -> u32 {
    let mut pid = 0;
    unsafe {
        GetWindowThreadProcessId(id as _, &mut pid);
    }
    pid
}
pub fn foreground() -> Option<(usize, u32)> {
    let id = unsafe { GetForegroundWindow() } as usize;
    let p = pid(id);
    (p != 0 && p != std::process::id()).then_some((id, p))
}
pub struct Apartment(bool, std::marker::PhantomData<*mut ()>);
impl Apartment {
    pub fn mta() -> Self {
        Self(
            unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) }.is_ok(),
            Default::default(),
        )
    }
    pub fn sta() -> Self {
        Self(
            unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) }.is_ok(),
            Default::default(),
        )
    }
}
impl Drop for Apartment {
    fn drop(&mut self) {
        if self.0 {
            unsafe { CoUninitialize() }
        }
    }
}

struct Internet(*mut c_void);
impl Internet {
    fn new(p: *mut c_void) -> Option<Self> {
        (!p.is_null()).then(|| Self(p))
    }
}
impl Drop for Internet {
    fn drop(&mut self) {
        unsafe {
            WinHttpCloseHandle(self.0);
        }
    }
}
pub fn https(host: &str, path: &str, agent: &str, timeout: i32) -> Option<Vec<u8>> {
    https_bounded(host, path, agent, timeout, usize::MAX)
}
pub fn https_bounded(
    host: &str,
    path: &str,
    agent: &str,
    timeout: i32,
    limit: usize,
) -> Option<Vec<u8>> {
    unsafe {
        let session = Internet::new(WinHttpOpen(
            wide(agent).as_ptr(),
            WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
            null(),
            null(),
            0,
        ))?;
        if WinHttpSetTimeouts(session.0, timeout, timeout, timeout, timeout) == 0 {
            return None;
        }
        let server = Internet::new(WinHttpConnect(session.0, wide(host).as_ptr(), 443, 0))?;
        let req = Internet::new(WinHttpOpenRequest(
            server.0,
            null(),
            wide(path).as_ptr(),
            null(),
            null(),
            null(),
            WINHTTP_FLAG_SECURE,
        ))?;
        if WinHttpSendRequest(req.0, null(), 0, null(), 0, 0, 0) == 0
            || WinHttpReceiveResponse(req.0, null_mut()) == 0
        {
            return None;
        }
        let mut status = 0u32;
        let mut size = 4;
        if WinHttpQueryHeaders(
            req.0,
            WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
            null(),
            (&mut status as *mut u32).cast(),
            &mut size,
            null_mut(),
        ) == 0
            || !(200..300).contains(&status)
        {
            return None;
        }
        let mut buf = [0u8; 8192];
        let mut data = Vec::new();
        loop {
            let mut n = 0;
            if WinHttpReadData(req.0, buf.as_mut_ptr().cast(), buf.len() as _, &mut n) == 0 {
                return None;
            }
            if n == 0 {
                return Some(data);
            }
            if n as usize > limit.saturating_sub(data.len()) {
                return None;
            }
            data.extend_from_slice(&buf[..n as usize]);
        }
    }
}
pub fn hex(bytes: &[u8]) -> String {
    use std::fmt::Write;
    let mut text = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        write!(&mut text, "{byte:02x}").unwrap()
    }
    text
}
