# W820NB Auto-Off (Rust + Flutter)

极简跨平台漫步者 **Edifier W820NB** 无音频输出自动关机工具，基于 **Rust 核心状态机与协议栈 + Flutter 极简自适应界面** 构建，原生支持 **Windows、macOS、Linux、Android、iOS/iPadOS (TrollStore)** 五大平台。

协议帧格式与校验算法参考 [wh201906/mEDIFIER](https://github.com/wh201906/mEDIFIER)。

---

## 核心特性

- **极简无干扰 UI**：单栏居中呼吸圆环与大号等宽倒计时，支持深浅色系统自适应，从 `300px` 窄悬浮窗（iPad Slide Over）到 4K 桌面显示器均无溢出。
- **Rust 原生核心 (`edifier_core_ffi`)**：
  - **协议编解码**：完整实现 `mEDIFIER` 协议帧（`0xAA` 帧头 + Big-Endian `0x2019` 校验和），支持软关机（`0xCE` -> `AA 01 CE 21 92`）、电量查询（`0xD0`）、降噪/环境音切换（`0xCC`/`0xC1`）、游戏低延迟模式（`0x08`/`0x09`）及固件定时关机同步（`0xD1`/`0xD2`）。
  - **零干扰系统音频监测**：绝不播放无声保活音频流，纯被动读取各操作系统音频硬件运行状态：
    - **Windows**：WASAPI `IAudioMeterInformation::get_peak_value()` 实时峰值检测
    - **macOS**：CoreAudio `kAudioDevicePropertyDeviceIsRunningSomewhere`
    - **Linux**：ALSA `/proc/asound/card*/pcm*p/sub*/status` (`RUNNING`) + PipeWire/PulseAudio `pactl` 回退
    - **iOS / iPadOS**：`AVAudioSession.secondaryAudioShouldBeSilencedHint` + `MediaRemote` 播放状态 + TrollStore 无限后台断言
    - **Android**：`AudioManager.isMusicActive` + 通信/通话音频模式检测
  - **双通道传输**：支持跨五端 **BLE GATT**（`48090001-1A48-...` / `AE00` / `FF00`）以及 **Windows 原生经典蓝牙 RFCOMM SPP**（自动发现系统已配对的 W820NB，直连 `EDF00000-...` 服务）。
- **单调时钟倒计时状态机**：以 `std::time::Instant` 计算静音时长，恢复播放瞬间清零倒计时，超时自动下发 `0xCE` 关机指令。

---

## 下载与安装

前往 [**Releases**](../../releases) 下载对应平台安装包（每次更改 `pubspec.yaml` 中的 `version` 均会自动按版本号独立发布）：

| 平台 | 产物文件 | 说明 |
| :--- | :--- | :--- |
| **Windows (x64)** | `W820NB-AutoOff-Windows-x64-v*.zip` | 解压后运行 `w820nb_poweroff.exe`，支持已配对经典蓝牙直连或 BLE |
| **macOS (Universal)** | `W820NB-AutoOff-macOS-v*.zip` | 解压得到 `.app`（如遇未知开发者提示，执行 `xattr -cr w820nb_poweroff.app`） |
| **Linux (x64)** | `W820NB-AutoOff-Linux-x64-v*.tar.gz` | 解压后运行 `./w820nb_poweroff`（依赖系统 BlueZ 蓝牙服务） |
| **Android** | `W820NB-AutoOff-Android-v*.apk` | Android 7.0+ 直接安装并授予附近蓝牙设备权限 |
| **iOS / iPadOS 15.0+** | `W820NB-AutoOff-iOS-TrollStore-v*.tipa` | 通过 **TrollStore** 打开直接侧载，内置后台驻留权限 |

---

## 目录结构

```text
w820nb_flutter/
├── lib/
│   ├── main.dart                     # 极简 Material 3 主题与入口
│   ├── services/app_controller.dart  # BLE / RFCOMM 双模连接与 1Hz 状态调度
│   └── ui/
│       ├── home_page.dart            # 单栏极简倒计时与声学模式主页
│       └── sheets/                   # 设备选择与高级设置底部面板
├── packages/edifier_core_ffi/
│   ├── lib/edifier_core_ffi.dart     # Dart FFI 类型安全封装
│   ├── cargokit/                     # 五端自动化 Cargo 构建桥接
│   └── rust/src/
│       ├── protocol.rs               # mEDIFIER 协议帧编解码与流式解析
│       ├── engine.rs                 # 单调时钟静音计时状态机
│       ├── audio_desktop.rs          # Win / macOS / Linux / iOS 音频输出探针
│       ├── rfcomm_desktop.rs         # Windows Winsock AF_BTH RFCOMM 客户端
│       └── lib.rs                    # C-ABI FFI 导出层
└── .github/workflows/release.yml     # 五端并行编译与按版本号自动发布工作流
```

---

## 本地开发与构建

确保已安装 **Flutter Stable** 与 **Rust Stable**：

```bash
# 1. 运行 Rust 协议与状态机单元测试
cargo test --manifest-path packages/edifier_core_ffi/rust/Cargo.toml

# 2. 获取依赖并执行静态检查
flutter pub get
flutter analyze

# 3. 按目标平台构建 Release 包
flutter build windows --release
flutter build macos --release
flutter build linux --release
flutter build apk --release
flutter build ios --release --no-codesign
```
