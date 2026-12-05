import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

enum MonitorPhase {
  disabled,
  disconnected,
  audioPlaying,
  countingDown,
  triggerPowerOff,
  poweredOff;

  static MonitorPhase fromJson(String? raw) {
    switch (raw) {
      case 'disabled':
        return MonitorPhase.disabled;
      case 'audio_playing':
        return MonitorPhase.audioPlaying;
      case 'counting_down':
        return MonitorPhase.countingDown;
      case 'trigger_power_off':
        return MonitorPhase.triggerPowerOff;
      case 'powered_off':
        return MonitorPhase.poweredOff;
      default:
        return MonitorPhase.disconnected;
    }
  }
}

class EngineSnapshot {
  final bool enabled;
  final int timeoutMinutes;
  final MonitorPhase phase;
  final int remainingSeconds;
  final int totalSeconds;
  final double progress;
  final bool isConnected;
  final String transport;
  final String deviceName;
  final bool isAudioPlaying;
  final int? batteryPercent;
  final int noiseMode; // 1=Normal, 2=ANC, 3=Ambient
  final bool gameMode;
  final String? firmwareVersion;
  final String? macAddress;
  final bool shouldSendPowerOff;

  const EngineSnapshot({
    required this.enabled,
    required this.timeoutMinutes,
    required this.phase,
    required this.remainingSeconds,
    required this.totalSeconds,
    required this.progress,
    required this.isConnected,
    required this.transport,
    required this.deviceName,
    required this.isAudioPlaying,
    required this.batteryPercent,
    required this.noiseMode,
    required this.gameMode,
    required this.firmwareVersion,
    required this.macAddress,
    required this.shouldSendPowerOff,
  });

  factory EngineSnapshot.initial() => const EngineSnapshot(
        enabled: true,
        timeoutMinutes: 15,
        phase: MonitorPhase.disconnected,
        remainingSeconds: 900,
        totalSeconds: 900,
        progress: 1.0,
        isConnected: false,
        transport: 'none',
        deviceName: 'EDIFIER W820NB',
        isAudioPlaying: false,
        batteryPercent: null,
        noiseMode: 2,
        gameMode: false,
        firmwareVersion: null,
        macAddress: null,
        shouldSendPowerOff: false,
      );

  factory EngineSnapshot.fromJson(Map<String, dynamic> map) {
    return EngineSnapshot(
      enabled: map['enabled'] as bool? ?? true,
      timeoutMinutes: (map['timeout_minutes'] as num?)?.toInt() ?? 15,
      phase: MonitorPhase.fromJson(map['phase'] as String?),
      remainingSeconds: (map['remaining_seconds'] as num?)?.toInt() ?? 900,
      totalSeconds: (map['total_seconds'] as num?)?.toInt() ?? 900,
      progress: (map['progress'] as num?)?.toDouble() ?? 1.0,
      isConnected: map['is_connected'] as bool? ?? false,
      transport: map['transport'] as String? ?? 'none',
      deviceName: map['device_name'] as String? ?? 'EDIFIER W820NB',
      isAudioPlaying: map['is_audio_playing'] as bool? ?? false,
      batteryPercent: (map['battery_percent'] as num?)?.toInt(),
      noiseMode: (map['noise_mode'] as num?)?.toInt() ?? 2,
      gameMode: map['game_mode'] as bool? ?? false,
      firmwareVersion: map['firmware_version'] as String?,
      macAddress: map['mac_address'] as String?,
      shouldSendPowerOff: map['should_send_power_off'] as bool? ?? false,
    );
  }

  String get formattedCountdown {
    final hours = remainingSeconds ~/ 3600;
    final mins = (remainingSeconds % 3600) ~/ 60;
    final secs = remainingSeconds % 60;
    if (hours > 0) {
      return '$hours:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }
}

class PairedClassicDevice {
  final String id;
  final String name;
  final bool isEdifier;
  final bool isConnected;

  const PairedClassicDevice({
    required this.id,
    required this.name,
    required this.isEdifier,
    required this.isConnected,
  });

  factory PairedClassicDevice.fromJson(Map<String, dynamic> map) {
    return PairedClassicDevice(
      id: map['id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      isEdifier: map['is_edifier'] as bool? ?? false,
      isConnected: map['is_connected'] as bool? ?? false,
    );
  }
}

enum EdifierCommandKind {
  powerOff(1),
  queryBattery(2),
  queryNoiseMode(3),
  setNoiseMode(4),
  queryGameMode(5),
  setGameMode(6),
  queryFirmware(7),
  queryMac(8),
  queryDeviceName(9),
  setHwTimer(10),
  disableHwTimer(11);

  final int code;
  const EdifierCommandKind(this.code);
}

// Native C-ABI signatures
typedef _FreeStringC = ffi.Void Function(ffi.Pointer<Utf8>);
typedef _FreeStringDart = void Function(ffi.Pointer<Utf8>);

typedef _SetConfigC = ffi.Void Function(ffi.Bool, ffi.Uint32);
typedef _SetConfigDart = void Function(bool, int);

typedef _SetMobileAudioC = ffi.Void Function(ffi.Bool);
typedef _SetMobileAudioDart = void Function(bool);

typedef _SetBleConnC = ffi.Void Function(
    ffi.Bool, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);
typedef _SetBleConnDart = void Function(
    bool, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);

typedef _IngestRxC = ffi.Void Function(ffi.Pointer<ffi.Uint8>, ffi.Size);
typedef _IngestRxDart = void Function(ffi.Pointer<ffi.Uint8>, int);

typedef _VoidC = ffi.Void Function();
typedef _VoidDart = void Function();

typedef _JsonCallC = ffi.Pointer<Utf8> Function();
typedef _JsonCallDart = ffi.Pointer<Utf8> Function();

typedef _BuildCmdC = ffi.Pointer<Utf8> Function(ffi.Uint32, ffi.Uint32);
typedef _BuildCmdDart = ffi.Pointer<Utf8> Function(int, int);

typedef _MatchUuidC = ffi.Bool Function(ffi.Uint32, ffi.Pointer<Utf8>);
typedef _MatchUuidDart = bool Function(int, ffi.Pointer<Utf8>);

typedef _RfcommConnectC = ffi.Bool Function(
    ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);
typedef _RfcommConnectDart = bool Function(
    ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);

typedef _RfcommSendC = ffi.Bool Function(ffi.Uint32, ffi.Uint32);
typedef _RfcommSendDart = bool Function(int, int);

class EdifierRustCore {
  EdifierRustCore._([ffi.DynamicLibrary? overrideLib])
      : _lib = overrideLib ?? _openPlatformLibrary() {
    _freeString = _lib
        .lookupFunction<_FreeStringC, _FreeStringDart>('edifier_free_string');
    _setConfig =
        _lib.lookupFunction<_SetConfigC, _SetConfigDart>('edifier_set_config');
    _setMobileAudio = _lib.lookupFunction<_SetMobileAudioC, _SetMobileAudioDart>(
        'edifier_set_mobile_audio_playing');
    _setBleConn = _lib.lookupFunction<_SetBleConnC, _SetBleConnDart>(
        'edifier_set_ble_connection');
    _ingestRx = _lib
        .lookupFunction<_IngestRxC, _IngestRxDart>('edifier_ingest_rx_bytes');
    _resetTimer =
        _lib.lookupFunction<_VoidC, _VoidDart>('edifier_reset_timer');
    _markPoweredOff =
        _lib.lookupFunction<_VoidC, _VoidDart>('edifier_mark_powered_off');
    _tickJson =
        _lib.lookupFunction<_JsonCallC, _JsonCallDart>('edifier_tick_json');
    _buildCmdHex = _lib.lookupFunction<_BuildCmdC, _BuildCmdDart>(
        'edifier_build_command_hex');
    _matchUuid = _lib
        .lookupFunction<_MatchUuidC, _MatchUuidDart>('edifier_match_ble_uuid');
    _rfcommListJson = _lib.lookupFunction<_JsonCallC, _JsonCallDart>(
        'edifier_rfcomm_list_paired_json');
    _rfcommConnect = _lib.lookupFunction<_RfcommConnectC, _RfcommConnectDart>(
        'edifier_rfcomm_connect');
    _rfcommSend = _lib.lookupFunction<_RfcommSendC, _RfcommSendDart>(
        'edifier_rfcomm_send_command');
    _rfcommDisconnect =
        _lib.lookupFunction<_VoidC, _VoidDart>('edifier_rfcomm_disconnect');
  }

  static EdifierRustCore? _instance;
  static EdifierRustCore get instance => _instance ??= EdifierRustCore._();

  /// Allows tests to open a compiled Rust DLL/SO/DYLIB directly from Cargo target directory.
  static EdifierRustCore forTesting(String libraryPath) =>
      EdifierRustCore._(ffi.DynamicLibrary.open(libraryPath));

  final ffi.DynamicLibrary _lib;
  late final _FreeStringDart _freeString;
  late final _SetConfigDart _setConfig;
  late final _SetMobileAudioDart _setMobileAudio;
  late final _SetBleConnDart _setBleConn;
  late final _IngestRxDart _ingestRx;
  late final _VoidDart _resetTimer;
  late final _VoidDart _markPoweredOff;
  late final _JsonCallDart _tickJson;
  late final _BuildCmdDart _buildCmdHex;
  late final _MatchUuidDart _matchUuid;
  late final _JsonCallDart _rfcommListJson;
  late final _RfcommConnectDart _rfcommConnect;
  late final _RfcommSendDart _rfcommSend;
  late final _VoidDart _rfcommDisconnect;

  static ffi.DynamicLibrary _openPlatformLibrary() {
    const name = 'edifier_core_ffi';
    if (Platform.isIOS || Platform.isMacOS) {
      try {
        return ffi.DynamicLibrary.open('$name.framework/$name');
      } catch (_) {
        return ffi.DynamicLibrary.process();
      }
    }
    if (Platform.isAndroid || Platform.isLinux) {
      return ffi.DynamicLibrary.open('lib$name.so');
    }
    if (Platform.isWindows) {
      return ffi.DynamicLibrary.open('$name.dll');
    }
    throw UnsupportedError('Unsupported platform: ${Platform.operatingSystem}');
  }

  String _consumeOwnedString(ffi.Pointer<Utf8> ptr) {
    if (ptr == ffi.nullptr) return '';
    try {
      return ptr.toDartString();
    } finally {
      _freeString(ptr);
    }
  }

  void setConfig({required bool enabled, required int timeoutMinutes}) {
    _setConfig(enabled, timeoutMinutes);
  }

  void setMobileAudioPlaying(bool isPlaying) {
    _setMobileAudio(isPlaying);
  }

  void setBleConnection({
    required bool connected,
    String deviceName = '',
    String serviceUuid = '',
  }) {
    final namePtr = deviceName.toNativeUtf8();
    final svcPtr = serviceUuid.toNativeUtf8();
    try {
      _setBleConn(connected, namePtr, svcPtr);
    } finally {
      calloc.free(namePtr);
      calloc.free(svcPtr);
    }
  }

  void ingestRxBytes(List<int> bytes) {
    if (bytes.isEmpty) return;
    final ptr = calloc<ffi.Uint8>(bytes.length);
    try {
      ptr.asTypedList(bytes.length).setAll(0, bytes);
      _ingestRx(ptr, bytes.length);
    } finally {
      calloc.free(ptr);
    }
  }

  void resetTimer() => _resetTimer();
  void markPoweredOff() => _markPoweredOff();

  EngineSnapshot tick() {
    final raw = _consumeOwnedString(_tickJson());
    if (raw.isEmpty) return EngineSnapshot.initial();
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return EngineSnapshot.fromJson(decoded);
  }

  Uint8List buildCommandPacket(EdifierCommandKind kind, [int arg = 0]) {
    final hex = _consumeOwnedString(_buildCmdHex(kind.code, arg));
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i + 2 <= hex.length; i += 2) {
      out[i ~/ 2] = int.parse(hex.substring(i, i + 2), radix: 16);
    }
    return out;
  }

  bool isEdifierServiceUuid(String uuid) => _matchRole(1, uuid);
  bool isEdifierRxUuid(String uuid) => _matchRole(2, uuid);
  bool isEdifierTxUuid(String uuid) => _matchRole(3, uuid);

  bool _matchRole(int role, String uuid) {
    final ptr = uuid.toNativeUtf8();
    try {
      return _matchUuid(role, ptr);
    } finally {
      calloc.free(ptr);
    }
  }

  List<PairedClassicDevice> listPairedRfcommDevices() {
    final raw = _consumeOwnedString(_rfcommListJson());
    if (raw.isEmpty) return const [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => PairedClassicDevice.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  bool connectRfcomm({required String macId, required String name}) {
    final macPtr = macId.toNativeUtf8();
    final namePtr = name.toNativeUtf8();
    try {
      return _rfcommConnect(macPtr, namePtr);
    } finally {
      calloc.free(macPtr);
      calloc.free(namePtr);
    }
  }

  bool sendRfcommCommand(EdifierCommandKind kind, [int arg = 0]) {
    return _rfcommSend(kind.code, arg);
  }

  void disconnectRfcomm() => _rfcommDisconnect();
}
