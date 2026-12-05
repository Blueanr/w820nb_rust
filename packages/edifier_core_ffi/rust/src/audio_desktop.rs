/// Cross-platform desktop system audio activity detection:
/// - Windows: WASAPI default render endpoint peak meter (`IAudioMeterInformation::GetPeakValue`)
/// - macOS: CoreAudio `kAudioDevicePropertyDeviceIsRunningSomewhere` on default output device
/// - Linux: ALSA `/proc/asound/card*/pcm*p/sub*/status` (`state: RUNNING`) + `pactl` fallback
/// - Android / iOS: returns `None` (fed via native platform channel)

#[cfg(target_os = "windows")]
pub fn is_desktop_audio_playing() -> Option<bool> {
    use wasapi::Direction;

    let _ = wasapi::initialize_mta();
    let enumerator = wasapi::DeviceEnumerator::new().ok()?;
    let device = enumerator.get_default_device(&Direction::Render).ok()?;
    let meter = device.get_audiometerinformation().ok()?;
    let peak = meter.get_peak_value().ok()?;
    Some(peak > 1e-6)
}

#[cfg(target_os = "macos")]
pub fn is_desktop_audio_playing() -> Option<bool> {
    use std::ffi::c_void;
    use std::mem::size_of;
    use std::ptr;

    #[repr(C)]
    struct AudioObjectPropertyAddress {
        m_selector: u32,
        m_scope: u32,
        m_element: u32,
    }

    const K_AUDIO_OBJECT_SYSTEM_OBJECT: u32 = 1;
    const K_AUDIO_HARDWARE_PROPERTY_DEFAULT_OUTPUT_DEVICE: u32 = 0x644F_7574; // 'dOut'
    const K_AUDIO_DEVICE_PROPERTY_DEVICE_IS_RUNNING_SOMEWHERE: u32 = 0x676F_6E65; // 'gone'
    const K_AUDIO_OBJECT_PROPERTY_SCOPE_GLOBAL: u32 = 0x676C_6F62; // 'glob'
    const K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN: u32 = 0;

    #[link(name = "CoreAudio", kind = "framework")]
    extern "C" {
        fn AudioObjectGetPropertyData(
            in_object_id: u32,
            in_address: *const AudioObjectPropertyAddress,
            in_qualifier_data_size: u32,
            in_qualifier_data: *const c_void,
            io_data_size: *mut u32,
            out_data: *mut c_void,
        ) -> i32;
    }

    unsafe {
        let mut device_id: u32 = 0;
        let mut size = size_of::<u32>() as u32;
        let default_out_addr = AudioObjectPropertyAddress {
            m_selector: K_AUDIO_HARDWARE_PROPERTY_DEFAULT_OUTPUT_DEVICE,
            m_scope: K_AUDIO_OBJECT_PROPERTY_SCOPE_GLOBAL,
            m_element: K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN,
        };

        let status = AudioObjectGetPropertyData(
            K_AUDIO_OBJECT_SYSTEM_OBJECT,
            &default_out_addr,
            0,
            ptr::null(),
            &mut size,
            &mut device_id as *mut u32 as *mut c_void,
        );
        if status != 0 || device_id == 0 {
            return Some(false);
        }

        let mut is_running: u32 = 0;
        let mut run_size = size_of::<u32>() as u32;
        let running_addr = AudioObjectPropertyAddress {
            m_selector: K_AUDIO_DEVICE_PROPERTY_DEVICE_IS_RUNNING_SOMEWHERE,
            m_scope: K_AUDIO_OBJECT_PROPERTY_SCOPE_GLOBAL,
            m_element: K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN,
        };

        let run_status = AudioObjectGetPropertyData(
            device_id,
            &running_addr,
            0,
            ptr::null(),
            &mut run_size,
            &mut is_running as *mut u32 as *mut c_void,
        );
        if run_status == 0 {
            Some(is_running != 0)
        } else {
            Some(false)
        }
    }
}

#[cfg(target_os = "linux")]
pub fn is_desktop_audio_playing() -> Option<bool> {
    use std::fs;
    use std::path::Path;
    use std::process::Command;

    // 1. Fast zero-allocation kernel check via /proc/asound/card*/pcm*p/sub*/status
    let asound = Path::new("/proc/asound");
    if let Ok(cards) = fs::read_dir(asound) {
        for card in cards.flatten() {
            let name = card.file_name();
            let name_str = name.to_string_lossy();
            if !name_str.starts_with("card") {
                continue;
            }
            if let Ok(entries) = fs::read_dir(card.path()) {
                for pcm in entries.flatten() {
                    let pcm_name = pcm.file_name();
                    let pcm_str = pcm_name.to_string_lossy();
                    if !pcm_str.starts_with("pcm") || !pcm_str.ends_with('p') {
                        continue;
                    }
                    if let Ok(subs) = fs::read_dir(pcm.path()) {
                        for sub in subs.flatten() {
                            let status_path = sub.path().join("status");
                            if let Ok(content) = fs::read_to_string(status_path) {
                                if content.contains("state: RUNNING") {
                                    return Some(true);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // 2. Fallback for pure PipeWire / PulseAudio Bluetooth A2DP sinks (which don't always expose /proc/asound pcm*p)
    if let Ok(output) = Command::new("pactl").args(["list", "sinks"]).output() {
        if output.status.success() {
            let stdout = String::from_utf8_lossy(&output.stdout);
            if stdout.contains("State: RUNNING") {
                return Some(true);
            }
        }
    }

    Some(false)
}

use std::sync::atomic::{AtomicUsize, Ordering};

static IOS_AUDIO_CB: AtomicUsize = AtomicUsize::new(0);

#[no_mangle]
pub extern "C" fn w820_register_ios_audio_cb(cb: extern "C" fn() -> bool) {
    IOS_AUDIO_CB.store(cb as usize, Ordering::Relaxed);
}

#[cfg(target_os = "ios")]
pub fn is_desktop_audio_playing() -> Option<bool> {
    let raw = IOS_AUDIO_CB.load(Ordering::Relaxed);
    if raw == 0 {
        return None;
    }
    let cb: extern "C" fn() -> bool = unsafe { std::mem::transmute(raw) };
    Some(cb())
}

#[cfg(not(any(
    target_os = "windows",
    target_os = "macos",
    target_os = "linux",
    target_os = "ios"
)))]
pub fn is_desktop_audio_playing() -> Option<bool> {
    None
}
