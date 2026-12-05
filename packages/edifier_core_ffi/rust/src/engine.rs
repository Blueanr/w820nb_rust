use crate::audio_desktop::is_desktop_audio_playing;
use crate::protocol::{extract_frames, NoiseMode, ParsedResponse};
use serde::Serialize;
use std::sync::{LazyLock, Mutex};
use std::time::{Duration, Instant};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum MonitorPhase {
    Disabled,
    Disconnected,
    AudioPlaying,
    CountingDown,
    TriggerPowerOff,
    PoweredOff,
}

#[derive(Debug, Clone, Serialize)]
pub struct EngineSnapshot {
    pub enabled: bool,
    pub timeout_minutes: u32,
    pub phase: MonitorPhase,
    pub remaining_seconds: u32,
    pub total_seconds: u32,
    pub progress: f64,
    pub is_connected: bool,
    pub transport: String,
    pub device_name: String,
    pub is_audio_playing: bool,
    pub battery_percent: Option<u8>,
    pub noise_mode: u8,
    pub game_mode: bool,
    pub firmware_version: Option<String>,
    pub mac_address: Option<String>,
    pub should_send_power_off: bool,
}

pub struct EngineState {
    pub enabled: bool,
    pub timeout_minutes: u32,
    pub is_connected: bool,
    pub transport: String,
    pub device_name: String,
    pub mobile_audio_playing: bool,
    pub is_audio_playing: bool,
    pub phase: MonitorPhase,
    pub idle_started_at: Option<Instant>,
    pub powered_off_at: Option<Instant>,
    pub pending_power_off_dispatch: bool,

    // Device telemetry parsed from Edifier protocol frames
    pub rx_buffer: Vec<u8>,
    pub battery_percent: Option<u8>,
    pub noise_mode: NoiseMode,
    pub game_mode: bool,
    pub firmware_version: Option<String>,
    pub mac_address: Option<String>,
}

impl Default for EngineState {
    fn default() -> Self {
        Self {
            enabled: true,
            timeout_minutes: 15,
            is_connected: false,
            transport: "none".to_string(),
            device_name: "EDIFIER W820NB".to_string(),
            mobile_audio_playing: false,
            is_audio_playing: false,
            phase: MonitorPhase::Disconnected,
            idle_started_at: None,
            powered_off_at: None,
            pending_power_off_dispatch: false,
            rx_buffer: Vec::with_capacity(256),
            battery_percent: None,
            noise_mode: NoiseMode::AncReduction,
            game_mode: false,
            firmware_version: None,
            mac_address: None,
        }
    }
}

impl EngineState {
    pub fn total_seconds(&self) -> u32 {
        self.timeout_minutes.clamp(1, 720) * 60
    }

    pub fn ingest_rx_bytes(&mut self, bytes: &[u8]) {
        self.rx_buffer.extend_from_slice(bytes);
        let frames = extract_frames(&mut self.rx_buffer);
        for frame in frames {
            match frame {
                ParsedResponse::BatteryLevel(pct) => self.battery_percent = Some(pct),
                ParsedResponse::NoiseMode { mode, .. } => self.noise_mode = mode,
                ParsedResponse::GameMode(on) => self.game_mode = on,
                ParsedResponse::FirmwareVersion(ver) => self.firmware_version = Some(ver),
                ParsedResponse::MacAddress(mac) => self.mac_address = Some(mac),
                ParsedResponse::DeviceName(name) => self.device_name = name,
                _ => {}
            }
        }
        if self.rx_buffer.len() > 512 {
            self.rx_buffer.clear();
        }
    }

    pub fn set_connection(&mut self, connected: bool, transport: &str, name: &str) {
        self.is_connected = connected;
        self.transport = if connected {
            transport.to_string()
        } else {
            "none".to_string()
        };
        if !name.is_empty() {
            self.device_name = name.to_string();
        }
        if connected && self.phase == MonitorPhase::PoweredOff {
            self.phase = MonitorPhase::Disconnected;
            self.powered_off_at = None;
        }
        if !connected {
            self.idle_started_at = None;
        }
    }

    pub fn update_config(&mut self, enabled: bool, timeout_minutes: u32) {
        let clamped = timeout_minutes.clamp(1, 720);
        if self.enabled != enabled {
            self.enabled = enabled;
            self.idle_started_at = None;
        }
        if self.timeout_minutes != clamped {
            self.timeout_minutes = clamped;
            if let Some(started) = self.idle_started_at {
                let elapsed = started.elapsed().as_secs() as u32;
                if clamped * 60 <= elapsed + 10 {
                    // Grace reset when user drags slider down below already-elapsed time
                    self.idle_started_at = Some(Instant::now());
                }
            }
        }
    }

    pub fn reset_timer(&mut self) {
        if self.is_connected && !self.is_audio_playing && self.enabled {
            self.idle_started_at = Some(Instant::now());
            self.phase = MonitorPhase::CountingDown;
        } else {
            self.idle_started_at = None;
        }
    }

    pub fn mark_powered_off(&mut self) {
        self.phase = MonitorPhase::PoweredOff;
        self.powered_off_at = Some(Instant::now());
        self.idle_started_at = None;
        self.pending_power_off_dispatch = false;
    }

    pub fn tick(&mut self) -> EngineSnapshot {
        // Sample desktop audio in Rust if running on Windows/macOS/Linux; otherwise use mobile feed
        self.is_audio_playing =
            is_desktop_audio_playing().unwrap_or(self.mobile_audio_playing);

        let total_secs = self.total_seconds();
        let mut remaining_secs = total_secs;

        if !self.enabled {
            self.phase = MonitorPhase::Disabled;
            self.idle_started_at = None;
        } else if !self.is_connected {
            if self.phase == MonitorPhase::PoweredOff {
                if let Some(t) = self.powered_off_at {
                    if t.elapsed() > Duration::from_secs(12) {
                        self.phase = MonitorPhase::Disconnected;
                    }
                }
            } else {
                self.phase = MonitorPhase::Disconnected;
            }
            self.idle_started_at = None;
        } else if self.is_audio_playing {
            self.phase = MonitorPhase::AudioPlaying;
            self.idle_started_at = None;
        } else if self.phase != MonitorPhase::PoweredOff {
            let start = *self.idle_started_at.get_or_insert_with(Instant::now);
            let elapsed = start.elapsed().as_secs() as u32;
            if elapsed >= total_secs {
                self.phase = MonitorPhase::TriggerPowerOff;
                self.pending_power_off_dispatch = true;
                remaining_secs = 0;
            } else {
                self.phase = MonitorPhase::CountingDown;
                remaining_secs = total_secs - elapsed;
            }
        } else {
            remaining_secs = 0;
        }

        let should_fire = std::mem::replace(&mut self.pending_power_off_dispatch, false);
        if should_fire {
            self.phase = MonitorPhase::PoweredOff;
            self.powered_off_at = Some(Instant::now());
            self.idle_started_at = None;
        }

        let progress = match self.phase {
            MonitorPhase::CountingDown => (remaining_secs as f64 / total_secs as f64).clamp(0.0, 1.0),
            MonitorPhase::TriggerPowerOff | MonitorPhase::PoweredOff => 0.0,
            _ => 1.0,
        };

        EngineSnapshot {
            enabled: self.enabled,
            timeout_minutes: self.timeout_minutes,
            phase: self.phase,
            remaining_seconds: remaining_secs,
            total_seconds: total_secs,
            progress,
            is_connected: self.is_connected,
            transport: self.transport.clone(),
            device_name: self.device_name.clone(),
            is_audio_playing: self.is_audio_playing,
            battery_percent: self.battery_percent,
            noise_mode: self.noise_mode as u8,
            game_mode: self.game_mode,
            firmware_version: self.firmware_version.clone(),
            mac_address: self.mac_address.clone(),
            should_send_power_off: should_fire,
        }
    }
}

pub static ENGINE: LazyLock<Mutex<EngineState>> =
    LazyLock::new(|| Mutex::new(EngineState::default()));
