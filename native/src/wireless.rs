//! backend/wireless.py. Never act on a stale list item without re-enumeration.
use crate::win;
use serde_json::{json, Value};
use std::{
    io,
    ptr::{null, null_mut},
};
use windows_sys::{
    core::GUID,
    Win32::{Devices::Bluetooth::*, Foundation::*, NetworkManagement::WiFi::*},
};

fn check(code: u32) -> io::Result<()> {
    if code != 0 {
        Err(io::Error::from_raw_os_error(code as i32))
    } else {
        Ok(())
    }
}
fn missing() -> io::Error {
    io::Error::from_raw_os_error(ERROR_NOT_FOUND as i32)
}
struct Client(HANDLE);
impl Drop for Client {
    fn drop(&mut self) {
        unsafe {
            WlanCloseHandle(self.0, null());
        }
    }
}
struct List<T>(*mut T);
impl<T> Drop for List<T> {
    fn drop(&mut self) {
        unsafe {
            WlanFreeMemory(self.0.cast());
        }
    }
}
fn identity(guid: &GUID, raw: &[u8], profile: &str) -> String {
    let bytes = unsafe {
        std::slice::from_raw_parts((guid as *const GUID).cast::<u8>(), size_of::<GUID>())
    };
    format!("{}/{}/{profile}", win::hex(bytes), win::hex(raw))
}
fn change(action: &str, active: bool, known: bool) -> io::Result<bool> {
    match action {
        "disconnect" if active => Ok(false),
        "connect" if known && !active => Ok(true),
        _ => Err(missing()),
    }
}
pub fn wifi(action: &str, key: &str) -> io::Result<Vec<Value>> {
    unsafe {
        let mut h = null_mut();
        check(WlanOpenHandle(2, null(), &mut 0, &mut h))?;
        let client = Client(h);
        let mut p = null_mut();
        check(WlanEnumInterfaces(client.0, null(), &mut p))?;
        let _interfaces = List(p);
        if p.is_null() || (*p).dwNumberOfItems == 0 {
            return Err(missing());
        }
        let mut rows = vec![];
        let modifying = matches!(action, "connect" | "disconnect");
        for adapter in std::slice::from_raw_parts(
            std::ptr::addr_of!((*p).InterfaceInfo).cast::<WLAN_INTERFACE_INFO>(),
            (*p).dwNumberOfItems as usize,
        ) {
            let guid = &adapter.InterfaceGuid;
            if action == "scan" {
                check(WlanScan(h, guid, null(), null(), null()))?
            }
            let mut networks = null_mut();
            check(WlanGetAvailableNetworkList(
                h,
                guid,
                0,
                null(),
                &mut networks,
            ))?;
            if networks.is_null() {
                continue;
            }
            let _networks = List(networks);
            for n in std::slice::from_raw_parts(
                std::ptr::addr_of!((*networks).Network).cast::<WLAN_AVAILABLE_NETWORK>(),
                (*networks).dwNumberOfItems as usize,
            ) {
                let Some(raw) = n
                    .dot11Ssid
                    .ucSSID
                    .get(..n.dot11Ssid.uSSIDLength as usize)
                    .filter(|s| !s.is_empty())
                else {
                    continue;
                };
                let profile = win::from_buf(&n.strProfileName);
                let id = identity(guid, raw, &profile);
                let active = n.dwFlags & 1 != 0;
                let known = n.dwFlags & 2 != 0 && !profile.is_empty();
                if modifying && key == id {
                    if change(action, active, known)? {
                        let name = win::wide(&profile);
                        let params = WLAN_CONNECTION_PARAMETERS {
                            wlanConnectionMode: wlan_connection_mode_profile,
                            strProfile: name.as_ptr(),
                            dot11BssType: n.dot11BssType,
                            ..Default::default()
                        };
                        check(WlanConnect(h, guid, &params, null()))?;
                    } else {
                        check(WlanDisconnect(h, guid, null()))?
                    }
                    return Ok(vec![]);
                }
                rows.push(json!({"key":id,"ssid":String::from_utf8_lossy(raw),"active":active,"known":known,"secure":n.bSecurityEnabled!=0,"signal":n.wlanSignalQuality}));
            }
        }
        if modifying {
            Err(missing())
        } else {
            Ok(rows)
        }
    }
}
fn device(info: &BLUETOOTH_DEVICE_INFO) -> Option<Value> {
    let bytes = unsafe { info.Address.Anonymous.ullLong }.to_be_bytes();
    let mac = bytes[2..]
        .iter()
        .map(|b| format!("{b:02X}"))
        .collect::<Vec<_>>()
        .join(":");
    let name = win::from_buf(&info.szName);
    let paired = info.fAuthenticated != 0 || info.fRemembered != 0;
    if !paired
        && info.fConnected == 0
        && (name.is_empty() || name.replace('-', ":").to_uppercase() == mac)
    {
        return None;
    }
    let icon = match (info.ulClassofDevice >> 8) & 31 {
        1 => "computer",
        2 => "phone",
        4 => "audio",
        _ => "",
    };
    Some(
        json!({"mac":mac,"name":if name.is_empty(){&mac}else{&name},"paired":paired,"active":info.fConnected!=0,"icon":icon}),
    )
}
pub fn bluetooth(scan: bool) -> io::Result<Vec<Value>> {
    let search = BLUETOOTH_DEVICE_SEARCH_PARAMS {
        dwSize: size_of::<BLUETOOTH_DEVICE_SEARCH_PARAMS>() as _,
        fReturnAuthenticated: 1,
        fReturnRemembered: 1,
        fReturnUnknown: 1,
        fReturnConnected: 1,
        fIssueInquiry: scan.into(),
        cTimeoutMultiplier: if scan { 9 } else { 0 },
        hRadio: null_mut(),
    };
    let mut info = BLUETOOTH_DEVICE_INFO {
        dwSize: size_of::<BLUETOOTH_DEVICE_INFO>() as _,
        ..Default::default()
    };
    let mut rows = vec![];
    unsafe {
        let h = BluetoothFindFirstDevice(&search, &mut info);
        if h.is_null() {
            let code = GetLastError();
            if code != ERROR_NO_MORE_ITEMS {
                check(code)?
            }
            return Ok(rows);
        }
        loop {
            if let Some(d) = device(&info) {
                rows.push(d)
            }
            if BluetoothFindNextDevice(h, &mut info) == 0 {
                break;
            }
        }
        BluetoothFindDeviceClose(h);
    }
    Ok(rows)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn stale_network_and_device_filter() {
        let guid = GUID::from_u128(0x12345678_0123_4567_89ab_cdef01234567);
        assert_eq!(
            identity(&guid, b"abc", "saved"),
            "785634122301674589abcdef01234567/616263/saved"
        );
        assert!(change("connect", true, true).is_err());
        assert!(change("connect", false, false).is_err());
        assert!(change("disconnect", false, true).is_err());
        assert!(change("connect", false, true).unwrap());
        assert!(!change("disconnect", true, true).unwrap());
        let mut d = BLUETOOTH_DEVICE_INFO::default();
        d.Address.Anonymous.ullLong = 0x112233445566;
        assert!(device(&d).is_none());
        d.fRemembered = 1;
        d.ulClassofDevice = 4 << 8;
        let v = device(&d).unwrap();
        assert_eq!(v["mac"], "11:22:33:44:55:66");
        assert_eq!(v["icon"], "audio");
    }
}
