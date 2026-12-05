use serde::{Deserialize, Serialize};

pub const REQUEST_HEADER: u8 = 0xAA;
pub const RESPONSE_HEADER_BB: u8 = 0xBB;
pub const RESPONSE_HEADER_CC: u8 = 0xCC;
pub const CHECKSUM_MAGIC: u16 = 0x2019;

pub const EDIFIER_SERVICE_SUFFIX: &str = "-1A48-11E9-AB14-D663BD873D93";
pub const LEGACY_SERVICE_UUID: &str = "00001000-0000-1000-8991-00805F9B34FB";

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[repr(u8)]
pub enum NoiseMode {
    Normal = 1,
    AncReduction = 2,
    AmbientSound = 3,
}

impl NoiseMode {
    pub fn from_byte(b: u8) -> Option<Self> {
        match b {
            1 => Some(Self::Normal),
            2 => Some(Self::AncReduction),
            3 => Some(Self::AmbientSound),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ParsedResponse {
    BatteryLevel(u8),
    NoiseMode { mode: NoiseMode, ambient_volume: i8 },
    GameMode(bool),
    FirmwareVersion(String),
    MacAddress(String),
    DeviceName(String),
    ShutdownTimerMinutes(Option<u16>),
    ShutdownTimerAck(bool),
}

pub fn compute_checksum(bytes: &[u8]) -> u16 {
    let mut sum: u16 = CHECKSUM_MAGIC;
    for &b in bytes {
        sum = sum.wrapping_add(b as u16);
    }
    sum
}

pub fn build_packet(cmd_and_payload: &[u8]) -> Vec<u8> {
    let mut pkt = Vec::with_capacity(cmd_and_payload.len() + 4);
    pkt.push(REQUEST_HEADER);
    pkt.push(cmd_and_payload.len().min(255) as u8);
    pkt.extend_from_slice(cmd_and_payload);
    let crc = compute_checksum(&pkt);
    pkt.push(((crc >> 8) & 0xFF) as u8);
    pkt.push((crc & 0xFF) as u8);
    pkt
}

pub fn power_off_packet() -> Vec<u8> {
    build_packet(&[0xCE])
}

pub fn disconnect_bt_packet() -> Vec<u8> {
    build_packet(&[0xCD])
}

pub fn query_battery_packet() -> Vec<u8> {
    build_packet(&[0xD0])
}

pub fn query_noise_mode_packet() -> Vec<u8> {
    build_packet(&[0xCC])
}

pub fn set_noise_mode_packet(mode: u8) -> Vec<u8> {
    let clamped = match mode {
        1 | 2 | 3 => mode,
        _ => 1,
    };
    build_packet(&[0xC1, clamped])
}

pub fn query_game_mode_packet() -> Vec<u8> {
    build_packet(&[0x08])
}

pub fn set_game_mode_packet(enabled: bool) -> Vec<u8> {
    build_packet(&[0x09, if enabled { 0x01 } else { 0x00 }])
}

pub fn query_firmware_packet() -> Vec<u8> {
    build_packet(&[0xC6])
}

pub fn query_mac_packet() -> Vec<u8> {
    build_packet(&[0xC8])
}

pub fn query_device_name_packet() -> Vec<u8> {
    build_packet(&[0xC9])
}

pub fn set_hw_timer_packet(minutes: u16) -> Vec<u8> {
    let mins = minutes.clamp(1, 1440);
    build_packet(&[0xD1, ((mins >> 8) & 0xFF) as u8, (mins & 0xFF) as u8])
}

pub fn disable_hw_timer_packet() -> Vec<u8> {
    build_packet(&[0xD2])
}

pub fn query_hw_timer_packet() -> Vec<u8> {
    build_packet(&[0xD3])
}

pub fn extract_frames(buffer: &mut Vec<u8>) -> Vec<ParsedResponse> {
    let mut results = Vec::new();

    while !buffer.is_empty() {
        let head = buffer[0];
        if head != RESPONSE_HEADER_BB && head != RESPONSE_HEADER_CC {
            buffer.remove(0);
            continue;
        }
        if buffer.len() < 2 {
            break;
        }
        let len_byte = buffer[1] as usize;
        if !(1..=128).contains(&len_byte) {
            buffer.remove(0);
            continue;
        }
        let total_len = len_byte + 4;
        if buffer.len() < total_len {
            break;
        }

        let frame: Vec<u8> = buffer.drain(0..total_len).collect();
        let body = &frame[..total_len - 2];
        let expected_crc = compute_checksum(body);
        let received_crc = ((frame[total_len - 2] as u16) << 8) | (frame[total_len - 1] as u16);

        if expected_crc != received_crc || body.len() < 3 {
            continue;
        }

        if let Some(parsed) = parse_verified_body(body) {
            results.push(parsed);
        }
    }

    results
}

fn parse_verified_body(body: &[u8]) -> Option<ParsedResponse> {
    let head = body[0];
    let len = body[1] as usize;
    let cmd = body[2];
    let payload = if body.len() > 3 { &body[3..] } else { &[] };

    if head == RESPONSE_HEADER_BB {
        match cmd {
            0xD0 if !payload.is_empty() => {
                return Some(ParsedResponse::BatteryLevel(payload[0].min(100)));
            }
            0xCC | 0xC1 if payload.len() >= 2 => {
                if let Some(mode) = NoiseMode::from_byte(payload[0]) {
                    let amb_vol = (payload[1] as i16 - 6).clamp(-10, 10) as i8;
                    return Some(ParsedResponse::NoiseMode {
                        mode,
                        ambient_volume: amb_vol,
                    });
                }
            }
            0x08 | 0x09 if !payload.is_empty() => {
                return Some(ParsedResponse::GameMode(payload[0] == 0x01));
            }
            0xC6 if payload.len() >= 3 => {
                return Some(ParsedResponse::FirmwareVersion(format!(
                    "{}.{}.{}",
                    payload[0], payload[1], payload[2]
                )));
            }
            0xC8 if payload.len() >= 6 => {
                let mac = payload[..6]
                    .iter()
                    .map(|b| format!("{:02X}", b))
                    .collect::<Vec<_>>()
                    .join(":");
                return Some(ParsedResponse::MacAddress(mac));
            }
            0xC9 if !payload.is_empty() => {
                if let Ok(s) = std::str::from_utf8(payload) {
                    let trimmed = s.trim_matches(|c: char| c.is_control() || c.is_whitespace());
                    if !trimmed.is_empty() {
                        return Some(ParsedResponse::DeviceName(trimmed.to_string()));
                    }
                }
            }
            0xD3 => {
                if len == 2 && !payload.is_empty() && payload[0] == 0x00 {
                    return Some(ParsedResponse::ShutdownTimerMinutes(None));
                } else if payload.len() >= 2 {
                    let mins = ((payload[0] as u16) << 8) | (payload[1] as u16);
                    return Some(ParsedResponse::ShutdownTimerMinutes(if mins > 0 {
                        Some(mins)
                    } else {
                        None
                    }));
                }
            }
            _ => {}
        }
    } else if head == RESPONSE_HEADER_CC && (cmd == 0xD1 || cmd == 0xD2) && !payload.is_empty() {
        return Some(ParsedResponse::ShutdownTimerAck(payload[0] == 0x01));
    }

    None
}

pub fn is_edifier_service_uuid(uuid: &str) -> bool {
    let u = uuid.to_ascii_uppercase();
    u == LEGACY_SERVICE_UUID || u == "1000" || u.contains(EDIFIER_SERVICE_SUFFIX)
}

pub fn is_edifier_rx_uuid(uuid: &str) -> bool {
    let u = uuid.to_ascii_uppercase();
    let is_special_tx = u == "00001000-0000-1000-8993-00805F9B34FB"
        || u == "48090002-1A48-11E9-AB14-D663BD873D93";
    let is_special_rx = u == "00001000-0000-1000-8992-00805F9B34FB"
        || u == "48090001-1A48-11E9-AB14-D663BD873D93";
    is_special_rx || (u.contains("2-1A48-11E9-AB14-D663BD873D93") && !is_special_tx)
}

pub fn is_edifier_tx_uuid(uuid: &str) -> bool {
    let u = uuid.to_ascii_uppercase();
    let is_special_tx = u == "00001000-0000-1000-8993-00805F9B34FB"
        || u == "48090002-1A48-11E9-AB14-D663BD873D93";
    let is_special_rx = u == "00001000-0000-1000-8992-00805F9B34FB"
        || u == "48090001-1A48-11E9-AB14-D663BD873D93";
    is_special_tx || (u.contains("3-1A48-11E9-AB14-D663BD873D93") && !is_special_rx)
}

pub fn detect_model_name(service_uuid: &str) -> &'static str {
    match service_uuid.to_ascii_uppercase().as_str() {
        "48093801-1A48-11E9-AB14-D663BD873D93" => "EDIFIER W820NB",
        "48097901-1A48-11E9-AB14-D663BD873D93" => "EDIFIER W820NB 双金标版",
        "48092801-1A48-11E9-AB14-D663BD873D93" => "EDIFIER W200BT Plus",
        _ => "EDIFIER Headphones",
    }
}

pub fn to_hex(bytes: &[u8]) -> String {
    bytes
        .iter()
        .map(|b| format!("{:02X}", b))
        .collect::<Vec<_>>()
        .join("")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_known_medifier_vectors() {
        assert_eq!(to_hex(&power_off_packet()), "AA01CE2192");
        assert_eq!(to_hex(&disconnect_bt_packet()), "AA01CD2191");
        assert_eq!(to_hex(&query_battery_packet()), "AA01D02194");
        assert_eq!(to_hex(&query_noise_mode_packet()), "AA01CC2190");
        assert_eq!(to_hex(&set_noise_mode_packet(1)), "AA02C1012187");
        assert_eq!(to_hex(&set_noise_mode_packet(2)), "AA02C1022188");
        assert_eq!(to_hex(&set_noise_mode_packet(3)), "AA02C1032189");
        assert_eq!(to_hex(&set_game_mode_packet(true)), "AA02090120CF");
        assert_eq!(to_hex(&set_game_mode_packet(false)), "AA02090020CE");
        assert_eq!(to_hex(&disable_hw_timer_packet()), "AA01D22196");
        assert_eq!(to_hex(&set_hw_timer_packet(5)), "AA03D10005219C");
        assert_eq!(to_hex(&set_hw_timer_packet(180)), "AA03D100B4224B");
    }

    #[test]
    fn test_rx_stream_frame_extraction() {
        let mut buf = vec![
            0xFF, 0xBB, 0x02, 0xD0, 0x57, 0x21, 0xFD, // 87% battery (0x2019 + BB + 02 + D0 + 57 = 0x21FD)
            0xBB, 0x03, 0xCC, 0x02, 0x06, 0x21, 0xAB, // ANC mode
        ];
        let parsed = extract_frames(&mut buf);
        assert_eq!(
            parsed,
            vec![
                ParsedResponse::BatteryLevel(87),
                ParsedResponse::NoiseMode {
                    mode: NoiseMode::AncReduction,
                    ambient_volume: 0
                }
            ]
        );
        assert!(buf.is_empty());
    }
}
