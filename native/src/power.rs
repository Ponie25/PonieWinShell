//! Windows Power Mode, following backend/power.py::_power_mode.
use windows_sys::{
    core::{s, w, GUID},
    Win32::{
        Foundation::LocalFree,
        System::{LibraryLoader::*, Power::*},
    },
};

const BALANCED: GUID = GUID::from_u128(0x381b4222_f694_41f0_9685_ff5bb260df2e);
pub const MODES: [(&str, GUID); 3] = [
    (
        "power-saver",
        GUID::from_u128(0x961cc777_2547_4f9d_8174_7d86181b8a7a),
    ),
    ("balanced", GUID::from_u128(0)),
    (
        "performance",
        GUID::from_u128(0xded574b5_45a0_4f42_8737_46345c09c238),
    ),
];
fn same(a: GUID, b: GUID) -> bool {
    (a.data1, a.data2, a.data3, a.data4) == (b.data1, b.data2, b.data3, b.data4)
}

pub fn mode(target: &str) -> Option<&'static str> {
    // PowerGetActiveScheme loads powrprof, and returns a LocalFree-owned GUID.
    // The AC/DC exports are optional. Signatures follow SDK um/powrprof.h.
    unsafe {
        let mut status = SYSTEM_POWER_STATUS::default();
        let mut plan = std::ptr::null_mut();
        if GetSystemPowerStatus(&mut status) == 0
            || status.ACLineStatus > 1
            || PowerGetActiveScheme(std::ptr::null_mut(), &mut plan) != 0
            || plan.is_null()
        {
            return None;
        }
        let active = *plan;
        LocalFree(plan.cast());
        if !same(active, BALANCED) {
            return None;
        }
        let module = GetModuleHandleW(w!("powrprof.dll"));
        if module.is_null() {
            return None;
        }
        let ac = status.ACLineStatus == 1;
        let read: unsafe extern "system" fn(*mut GUID) -> u32 =
            std::mem::transmute(GetProcAddress(
                module,
                if ac {
                    s!("PowerGetUserConfiguredACPowerMode")
                } else {
                    s!("PowerGetUserConfiguredDCPowerMode")
                },
            )?);
        let write: unsafe extern "system" fn(*const GUID) -> u32 =
            std::mem::transmute(GetProcAddress(
                module,
                if ac {
                    s!("PowerSetUserConfiguredACPowerMode")
                } else {
                    s!("PowerSetUserConfiguredDCPowerMode")
                },
            )?);
        let mut guid = GUID::default();
        if read(&mut guid) != 0 || !MODES.iter().any(|m| same(m.1, guid)) {
            return None;
        }
        if let Some((_, desired)) = MODES.iter().find(|m| m.0 == target) {
            let code = write(desired);
            if code != 0 {
                eprintln!("Power mode change rejected ({code})")
            }
            if read(&mut guid) != 0 {
                return None;
            }
        }
        MODES.iter().find(|m| same(m.1, guid)).map(|m| m.0)
    }
}
