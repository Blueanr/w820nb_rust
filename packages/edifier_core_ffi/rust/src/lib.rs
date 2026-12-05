pub mod audio_desktop;
pub mod engine;
pub mod protocol;
pub mod rfcomm_desktop;

use engine::ENGINE;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::slice;

fn into_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("{}").unwrap())
        .into_raw()
}

fn c_str_to_string(ptr: *const c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(ptr).to_string_lossy().into_owned() }
}

#[no_mangle]
pub extern "C" fn edifier_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

#[no_mangle]
pub extern "C" fn edifier_set_config(enabled: bool, timeout_minutes: u32) {
    if let Ok(mut eng) = ENGINE.lock() {
        eng.update_config(enabled, timeout_minutes);
    }
}

#[no_mangle]
pub extern "C" fn edifier_set_mobile_audio_playing(is_playing: bool) {
    if let Ok(mut eng) = ENGINE.lock() {
        eng.mobile_audio_playing = is_playing;
    }
}

#[no_mangle]
pub extern "C" fn edifier_set_ble_connection(
    connected: bool,
    device_name: *const c_char,
    service_uuid: *const c_char,
) {
    let name = c_str_to_string(device_name);
    let svc = c_str_to_string(service_uuid);
    if let Ok(mut eng) = ENGINE.lock() {
        let resolved_name = if !name.is_empty() && name != "EDIFIER BLE" {
            name
        } else if !svc.is_empty() {
            protocol::detect_model_name(&svc).to_string()
        } else {
            "EDIFIER W820NB".to_string()
        };
        eng.set_connection(connected, "ble", &resolved_name);
    }
}

#[no_mangle]
pub extern "C" fn edifier_ingest_rx_bytes(ptr: *const u8, len: usize) {
    if ptr.is_null() || len == 0 {
        return;
    }
    let bytes = unsafe { slice::from_raw_parts(ptr, len) };
    if let Ok(mut eng) = ENGINE.lock() {
        eng.ingest_rx_bytes(bytes);
    }
}

#[no_mangle]
pub extern "C" fn edifier_reset_timer() {
    if let Ok(mut eng) = ENGINE.lock() {
        eng.reset_timer();
    }
}

#[no_mangle]
pub extern "C" fn edifier_mark_powered_off() {
    if let Ok(mut eng) = ENGINE.lock() {
        eng.mark_powered_off();
    }
}

#[no_mangle]
pub extern "C" fn edifier_tick_json() -> *mut c_char {
    if let Ok(mut eng) = ENGINE.lock() {
        let mut snap = eng.tick();
        // If connected over desktop RFCOMM and auto-poweroff triggered, dispatch 0xCE right inside Rust!
        #[cfg(target_os = "windows")]
        if snap.should_send_power_off && snap.transport == "rfcomm" {
            if let Ok(guard) = rfcomm_desktop::imp::ACTIVE_RFCOMM.lock() {
                if let Some(client) = guard.as_ref() {
                    let pkt = protocol::power_off_packet();
                    let _ = client.send_bytes(&pkt);
                    snap.should_send_power_off = false;
                }
            }
        }
        let json = serde_json::to_string(&snap).unwrap_or_else(|_| "{}".to_string());
        into_c_string(json)
    } else {
        into_c_string("{}".to_string())
    }
}

/// Encodes standard Edifier command packets and returns uppercase hex string (e.g. "AA01CE2192").
/// kind:
///   1 = Power Off (0xCE)
///   2 = Query Battery (0xD0)
///   3 = Query Noise Mode (0xCC)
///   4 = Set Noise Mode (arg = 1 Normal, 2 ANC, 3 Ambient)
///   5 = Query Game Mode (0x08)
///   6 = Set Game Mode (arg = 1 On, 0 Off)
///   7 = Query Firmware (0xC6)
///   8 = Query MAC (0xC8)
///   9 = Query Device Name (0xC9)
///  10 = Set HW Shutdown Timer (arg = minutes)
///  11 = Disable HW Shutdown Timer (0xD2)
#[no_mangle]
pub extern "C" fn edifier_build_command_hex(kind: u32, arg: u32) -> *mut c_char {
    let bytes = match kind {
        1 => protocol::power_off_packet(),
        2 => protocol::query_battery_packet(),
        3 => protocol::query_noise_mode_packet(),
        4 => {
            if let Ok(mut eng) = ENGINE.lock() {
                if let Some(m) = protocol::NoiseMode::from_byte(arg as u8) {
                    eng.noise_mode = m;
                }
            }
            protocol::set_noise_mode_packet(arg as u8)
        }
        5 => protocol::query_game_mode_packet(),
        6 => {
            let on = arg != 0;
            if let Ok(mut eng) = ENGINE.lock() {
                eng.game_mode = on;
            }
            protocol::set_game_mode_packet(on)
        }
        7 => protocol::query_firmware_packet(),
        8 => protocol::query_mac_packet(),
        9 => protocol::query_device_name_packet(),
        10 => protocol::set_hw_timer_packet(arg as u16),
        11 => protocol::disable_hw_timer_packet(),
        _ => Vec::new(),
    };
    into_c_string(protocol::to_hex(&bytes))
}

/// Checks BLE GATT UUID roles using mEDIFIER rules:
/// role: 1 = Service, 2 = RX (Notify), 3 = TX (Write)
#[no_mangle]
pub extern "C" fn edifier_match_ble_uuid(role: u32, uuid: *const c_char) -> bool {
    let s = c_str_to_string(uuid);
    match role {
        1 => protocol::is_edifier_service_uuid(&s),
        2 => protocol::is_edifier_rx_uuid(&s),
        3 => protocol::is_edifier_tx_uuid(&s),
        _ => false,
    }
}

#[no_mangle]
pub extern "C" fn edifier_rfcomm_list_paired_json() -> *mut c_char {
    #[cfg(target_os = "windows")]
    let devices = rfcomm_desktop::imp::RfcommClient::list_paired_devices();
    #[cfg(not(target_os = "windows"))]
    let devices = rfcomm_desktop::imp::list_paired_devices();

    into_c_string(serde_json::to_string(&devices).unwrap_or_else(|_| "[]".to_string()))
}

#[no_mangle]
pub extern "C" fn edifier_rfcomm_connect(mac_addr: *const c_char, name: *const c_char) -> bool {
    #[cfg(target_os = "windows")]
    {
        use std::sync::Arc;
        let mac = c_str_to_string(mac_addr);
        let dev_name = c_str_to_string(name);

        if let Ok(mut guard) = rfcomm_desktop::imp::ACTIVE_RFCOMM.lock() {
            if let Some(mut old) = guard.take() {
                old.disconnect();
            }
            let on_rx = Arc::new(|chunk: &[u8]| {
                if let Ok(mut eng) = ENGINE.lock() {
                    eng.ingest_rx_bytes(chunk);
                }
            });
            let on_closed = Arc::new(|| {
                if let Ok(mut eng) = ENGINE.lock() {
                    if eng.transport == "rfcomm" {
                        eng.set_connection(false, "none", "");
                    }
                }
            });

            if let Ok(client) =
                rfcomm_desktop::imp::RfcommClient::connect_mac(&mac, on_rx, on_closed)
            {
                if let Ok(mut eng) = ENGINE.lock() {
                    eng.set_connection(
                        true,
                        "rfcomm",
                        if dev_name.is_empty() {
                            "EDIFIER W820NB"
                        } else {
                            &dev_name
                        },
                    );
                }
                // Queue initial battery, noise mode, game mode, firmware queries
                for pkt in [
                    protocol::query_battery_packet(),
                    protocol::query_noise_mode_packet(),
                    protocol::query_game_mode_packet(),
                    protocol::query_firmware_packet(),
                ] {
                    let _ = client.send_bytes(&pkt);
                    std::thread::sleep(std::time::Duration::from_millis(80));
                }
                *guard = Some(client);
                return true;
            }
        }
        false
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = (mac_addr, name);
        false
    }
}

#[no_mangle]
pub extern "C" fn edifier_rfcomm_send_command(kind: u32, arg: u32) -> bool {
    #[cfg(target_os = "windows")]
    {
        let hex_ptr = edifier_build_command_hex(kind, arg);
        let hex = c_str_to_string(hex_ptr);
        edifier_free_string(hex_ptr);
        let mut bytes = Vec::with_capacity(hex.len() / 2);
        let mut idx = 0;
        while idx + 2 <= hex.len() {
            if let Ok(b) = u8::from_str_radix(&hex[idx..idx + 2], 16) {
                bytes.push(b);
            }
            idx += 2;
        }
        if let Ok(guard) = rfcomm_desktop::imp::ACTIVE_RFCOMM.lock() {
            if let Some(client) = guard.as_ref() {
                return client.send_bytes(&bytes);
            }
        }
        false
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = (kind, arg);
        false
    }
}

#[no_mangle]
pub extern "C" fn edifier_rfcomm_disconnect() {
    #[cfg(target_os = "windows")]
    {
        if let Ok(mut guard) = rfcomm_desktop::imp::ACTIVE_RFCOMM.lock() {
            if let Some(mut client) = guard.take() {
                client.disconnect();
            }
        }
        if let Ok(mut eng) = ENGINE.lock() {
            if eng.transport == "rfcomm" {
                eng.set_connection(false, "none", "");
            }
        }
    }
}
