use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
pub struct PairedBtDevice {
    pub id: String,
    pub name: String,
    pub is_edifier: bool,
    pub is_connected: bool,
}

#[cfg(target_os = "windows")]
pub mod imp {
    use super::PairedBtDevice;
    use std::mem::{size_of, zeroed};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, Mutex};
    use std::thread;
    use windows_sys::core::GUID;
    use windows_sys::Win32::Devices::Bluetooth::{
        BluetoothFindDeviceClose, BluetoothFindFirstDevice, BluetoothFindNextDevice, AF_BTH,
        BLUETOOTH_DEVICE_INFO, BLUETOOTH_DEVICE_SEARCH_PARAMS, BTHPROTO_RFCOMM, SOCKADDR_BTH,
    };
    use windows_sys::Win32::Networking::WinSock::{
        closesocket, connect, recv, send, setsockopt, socket, WSACleanup, WSAStartup,
        INVALID_SOCKET, SOCKADDR, SOCKET, SOCKET_ERROR, SOCK_STREAM, SOL_SOCKET, SO_RCVTIMEO,
        WSADATA,
    };

    // mEDIFIER SPP UUID: EDF00000-EDFE-DFED-FEDF-EDFEDFEDFEDF
    const EDIFIER_SPP_GUID: GUID = GUID {
        data1: 0xEDF0_0000,
        data2: 0xEDFE,
        data3: 0xDFED,
        data4: [0xFE, 0xDF, 0xED, 0xFE, 0xDF, 0xED, 0xFE, 0xDF],
    };

    // Standard SPP fallback UUID: 00001101-0000-1000-8000-00805F9B34FB
    const STANDARD_SPP_GUID: GUID = GUID {
        data1: 0x0000_1101,
        data2: 0x0000,
        data3: 0x1000,
        data4: [0x80, 0x00, 0x00, 0x80, 0x5F, 0x9B, 0x34, 0xFB],
    };

    pub struct RfcommClient {
        sock: SOCKET,
        running: Arc<AtomicBool>,
    }

    impl RfcommClient {
        pub fn list_paired_devices() -> Vec<PairedBtDevice> {
            let mut list = Vec::new();
            unsafe {
                let mut dev_info: BLUETOOTH_DEVICE_INFO = zeroed();
                dev_info.dwSize = size_of::<BLUETOOTH_DEVICE_INFO>() as u32;

                let mut params: BLUETOOTH_DEVICE_SEARCH_PARAMS = zeroed();
                params.dwSize = size_of::<BLUETOOTH_DEVICE_SEARCH_PARAMS>() as u32;
                params.fReturnAuthenticated = 1;
                params.fReturnRemembered = 1;
                params.fReturnConnected = 1;
                params.fReturnUnknown = 0;
                params.fIssueInquiry = 0; // Instant <2ms lookup without blocking UI
                params.cTimeoutMultiplier = 1;

                let handle = BluetoothFindFirstDevice(&params, &mut dev_info);
                if handle.is_null() {
                    return list;
                }

                loop {
                    let len = dev_info
                        .szName
                        .iter()
                        .position(|&c| c == 0)
                        .unwrap_or(dev_info.szName.len());
                    let name = String::from_utf16_lossy(&dev_info.szName[..len]);
                    let raw_addr = dev_info.Address.Anonymous.ullLong;
                    let mac = format!(
                        "{:02X}:{:02X}:{:02X}:{:02X}:{:02X}:{:02X}",
                        (raw_addr >> 40) & 0xFF,
                        (raw_addr >> 32) & 0xFF,
                        (raw_addr >> 24) & 0xFF,
                        (raw_addr >> 16) & 0xFF,
                        (raw_addr >> 8) & 0xFF,
                        raw_addr & 0xFF,
                    );
                    let upper = name.to_uppercase();
                    let is_edifier = upper.contains("EDIFIER")
                        || upper.contains("W820")
                        || name.contains("漫步者");

                    if !name.is_empty() {
                        list.push(PairedBtDevice {
                            id: format!("rfcomm://{}", mac),
                            name,
                            is_edifier,
                            is_connected: dev_info.fConnected != 0,
                        });
                    }

                    if BluetoothFindNextDevice(handle, &mut dev_info) == 0 {
                        break;
                    }
                }
                let _ = BluetoothFindDeviceClose(handle);
            }

            list.sort_by(|a, b| {
                b.is_edifier
                    .cmp(&a.is_edifier)
                    .then(b.is_connected.cmp(&a.is_connected))
            });
            list
        }

        pub fn connect_mac(
            mac_str: &str,
            on_rx: Arc<dyn Fn(&[u8]) + Send + Sync + 'static>,
            on_closed: Arc<dyn Fn() + Send + Sync + 'static>,
        ) -> Result<Self, String> {
            let cleaned = mac_str
                .trim_start_matches("rfcomm://")
                .replace([':', '-'], "");
            let bt_addr = u64::from_str_radix(&cleaned, 16)
                .map_err(|_| format!("Invalid MAC address: {}", mac_str))?;

            unsafe {
                let mut wsa: WSADATA = zeroed();
                if WSAStartup(0x0202, &mut wsa) != 0 {
                    return Err("WSAStartup failed".to_string());
                }

                for guid in [EDIFIER_SPP_GUID, STANDARD_SPP_GUID] {
                    let sock = socket(AF_BTH as i32, SOCK_STREAM, BTHPROTO_RFCOMM as i32);
                    if sock == INVALID_SOCKET {
                        continue;
                    }

                    let mut addr: SOCKADDR_BTH = zeroed();
                    addr.addressFamily = AF_BTH;
                    addr.btAddr = bt_addr;
                    addr.serviceClassId = guid;
                    addr.port = 0; // Resolve RFCOMM channel via SDP

                    let rc = connect(
                        sock,
                        &addr as *const SOCKADDR_BTH as *const SOCKADDR,
                        size_of::<SOCKADDR_BTH>() as i32,
                    );

                    if rc != SOCKET_ERROR {
                        let timeout_ms: u32 = 500;
                        let _ = setsockopt(
                            sock,
                            SOL_SOCKET,
                            SO_RCVTIMEO,
                            &timeout_ms as *const u32 as *const u8,
                            size_of::<u32>() as i32,
                        );

                        let running = Arc::new(AtomicBool::new(true));
                        let thread_running = running.clone();
                        thread::spawn(move || {
                            let mut buf = [0u8; 256];
                            while thread_running.load(Ordering::Relaxed) {
                                let n = recv(sock, buf.as_mut_ptr(), buf.len() as i32, 0);
                                if n > 0 {
                                    on_rx(&buf[..n as usize]);
                                } else if n == 0 {
                                    break;
                                }
                            }
                            thread_running.store(false, Ordering::Relaxed);
                            on_closed();
                        });

                        return Ok(Self { sock, running });
                    }
                    closesocket(sock);
                }

                WSACleanup();
                Err("Unable to connect to Edifier RFCOMM SPP channel".to_string())
            }
        }

        pub fn send_bytes(&self, bytes: &[u8]) -> bool {
            if !self.running.load(Ordering::Relaxed) {
                return false;
            }
            unsafe {
                let sent = send(self.sock, bytes.as_ptr(), bytes.len() as i32, 0);
                sent != SOCKET_ERROR
            }
        }

        pub fn disconnect(&mut self) {
            self.running.store(false, Ordering::Relaxed);
            unsafe {
                if self.sock != INVALID_SOCKET {
                    closesocket(self.sock);
                    self.sock = INVALID_SOCKET;
                    WSACleanup();
                }
            }
        }
    }

    impl Drop for RfcommClient {
        fn drop(&mut self) {
            self.disconnect();
        }
    }

    pub static ACTIVE_RFCOMM: Mutex<Option<RfcommClient>> = Mutex::new(None);
}

#[cfg(not(target_os = "windows"))]
pub mod imp {
    use super::PairedBtDevice;

    pub fn list_paired_devices() -> Vec<PairedBtDevice> {
        Vec::new()
    }
}
