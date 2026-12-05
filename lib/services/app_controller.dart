import 'dart:async';
import 'dart:io';

import 'package:edifier_core_ffi/edifier_core_ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:universal_ble/universal_ble.dart';

class DiscoveredHeadphone {
  final String id;
  final String name;
  final bool isRfcomm;
  final bool isEdifier;
  final int? rssi;

  const DiscoveredHeadphone({
    required this.id,
    required this.name,
    required this.isRfcomm,
    required this.isEdifier,
    this.rssi,
  });
}

class AppController extends ChangeNotifier {
  AppController({EdifierRustCore? rustOverride})
      : _rust = rustOverride ?? EdifierRustCore.instance;

  final EdifierRustCore _rust;
  static const _platformChannel = MethodChannel('com.blueanr.w820nb/platform');

  static const _kEnabled = 'pref.enabled';
  static const _kTimeoutMinutes = 'pref.timeoutMinutes';
  static const _kAutoReconnect = 'pref.autoReconnect';
  static const _kHwTimerSync = 'pref.hwTimerSync';
  static const _kSavedId = 'pref.savedDeviceId';
  static const _kSavedName = 'pref.savedDeviceName';
  static const _kSavedTransport = 'pref.savedTransport';

  static const List<int> presetMinutes = [10, 15, 30, 60];

  EngineSnapshot snapshot = EngineSnapshot.initial();
  bool isScanning = false;
  bool isConnecting = false;
  bool autoReconnect = true;
  bool hwTimerSync = false;
  bool showAllBleDevices = false;
  String? savedDeviceId;
  String? savedDeviceName;
  String? savedTransport;

  final Map<String, DiscoveredHeadphone> _discovered = {};
  List<DiscoveredHeadphone> get discoveredDevices {
    final list = _discovered.values.where((d) {
      return d.isRfcomm || d.isEdifier || showAllBleDevices;
    }).toList();
    list.sort((a, b) {
      if (a.isEdifier != b.isEdifier) return a.isEdifier ? -1 : 1;
      if (a.isRfcomm != b.isRfcomm) return a.isRfcomm ? -1 : 1;
      return (b.rssi ?? -99).compareTo(a.rssi ?? -99);
    });
    return list;
  }

  String? _bleDeviceId;
  String? _bleServiceUuid;
  String? _bleTxUuid;
  bool _bleTxWithoutResponse = false;
  bool? _lastSyncedHwIdleState;

  StreamSubscription<BleDevice>? _scanSub;
  StreamSubscription<bool>? _connSub;
  StreamSubscription<Uint8List>? _rxSub;
  Timer? _tickTimer;
  int _tickCount = 0;

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_kEnabled) ?? true;
    final mins = (prefs.getInt(_kTimeoutMinutes) ?? 15).clamp(1, 720);
    autoReconnect = prefs.getBool(_kAutoReconnect) ?? true;
    hwTimerSync = prefs.getBool(_kHwTimerSync) ?? false;
    savedDeviceId = prefs.getString(_kSavedId);
    savedDeviceName = prefs.getString(_kSavedName);
    savedTransport = prefs.getString(_kSavedTransport);

    _rust.setConfig(enabled: enabled, timeoutMinutes: mins);
    snapshot = _rust.tick();

    _scanSub = UniversalBle.scanStream.listen(_onBleScanResult);

    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());

    if (autoReconnect && savedDeviceId != null) {
      unawaited(reconnectSavedDevice());
    }
    notifyListeners();
  }

  Future<void> _onTick() async {
    _tickCount++;

    // On Android, poll AudioManager smoothly every 2 seconds (Windows/macOS/Linux/iOS run directly inside Rust)
    if (!kIsWeb && Platform.isAndroid && _tickCount % 2 == 0) {
      try {
        final playing = await _platformChannel
                .invokeMethod<bool>('isSystemAudioPlaying') ??
            false;
        _rust.setMobileAudioPlaying(playing);
      } catch (_) {}
    }

    // Periodic battery query every 45s while connected
    if (snapshot.isConnected && _tickCount % 45 == 0) {
      unawaited(sendCommand(EdifierCommandKind.queryBattery));
    }

    final prevPhase = snapshot.phase;
    snapshot = _rust.tick();

    // Sync optional hardware shutdown timer (0xD1 / 0xD2) on idle transitions
    if (hwTimerSync && snapshot.isConnected) {
      if (snapshot.phase == MonitorPhase.countingDown &&
          _lastSyncedHwIdleState != true) {
        _lastSyncedHwIdleState = true;
        unawaited(
          sendCommand(
              EdifierCommandKind.setHwTimer, snapshot.timeoutMinutes + 1),
        );
      } else if (snapshot.phase == MonitorPhase.audioPlaying &&
          _lastSyncedHwIdleState != false) {
        _lastSyncedHwIdleState = false;
        unawaited(sendCommand(EdifierCommandKind.disableHwTimer));
      }
    }

    // Dispatch BLE 0xCE power-off when Rust countdown reaches zero (Windows RFCOMM already dispatches in Rust)
    if (snapshot.shouldSendPowerOff) {
      await powerOffNow();
    } else if (prevPhase != snapshot.phase ||
        snapshot.phase == MonitorPhase.countingDown) {
      notifyListeners();
    } else if (_tickCount % 2 == 0) {
      notifyListeners();
    }
  }

  Future<void> setEnabled(bool value) async {
    _rust.setConfig(enabled: value, timeoutMinutes: snapshot.timeoutMinutes);
    snapshot = _rust.tick();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, value);
  }

  Future<void> setTimeoutMinutes(int minutes) async {
    final clamped = minutes.clamp(1, 720);
    _rust.setConfig(enabled: snapshot.enabled, timeoutMinutes: clamped);
    snapshot = _rust.tick();
    if (hwTimerSync && snapshot.phase == MonitorPhase.countingDown) {
      final remMins = (snapshot.remainingSeconds / 60).ceil().clamp(1, 720);
      unawaited(sendCommand(EdifierCommandKind.setHwTimer, remMins));
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kTimeoutMinutes, clamped);
  }

  Future<void> setAutoReconnect(bool value) async {
    autoReconnect = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAutoReconnect, value);
  }

  Future<void> setHwTimerSync(bool value) async {
    hwTimerSync = value;
    _lastSyncedHwIdleState = null;
    if (!value && snapshot.isConnected) {
      unawaited(sendCommand(EdifierCommandKind.disableHwTimer));
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kHwTimerSync, value);
  }

  void setShowAllBleDevices(bool value) {
    showAllBleDevices = value;
    notifyListeners();
  }

  void resetCountdown() {
    _rust.resetTimer();
    snapshot = _rust.tick();
    notifyListeners();
  }

  Future<void> setNoiseMode(int mode) async {
    await sendCommand(EdifierCommandKind.setNoiseMode, mode);
    snapshot = _rust.tick();
    notifyListeners();
  }

  Future<void> setGameMode(bool enabled) async {
    await sendCommand(EdifierCommandKind.setGameMode, enabled ? 1 : 0);
    snapshot = _rust.tick();
    notifyListeners();
  }

  Future<void> powerOffNow() async {
    if (!snapshot.isConnected && savedDeviceId != null) {
      await reconnectSavedDevice();
    }
    await sendCommand(EdifierCommandKind.powerOff);
    // Confirmation resend after 600ms if BLE packet dropped
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (snapshot.isConnected) {
        unawaited(sendCommand(EdifierCommandKind.powerOff));
      }
    });
    _rust.markPoweredOff();
    snapshot = _rust.tick();
    notifyListeners();
  }

  Future<void> sendCommand(EdifierCommandKind kind, [int arg = 0]) async {
    if (snapshot.transport == 'rfcomm') {
      _rust.sendRfcommCommand(kind, arg);
      return;
    }

    final devId = _bleDeviceId;
    final svc = _bleServiceUuid;
    final tx = _bleTxUuid;
    if (devId == null || svc == null || tx == null) return;

    final packet = _rust.buildCommandPacket(kind, arg);
    if (packet.isEmpty) return;

    try {
      await UniversalBle.write(
        devId,
        svc,
        tx,
        packet,
        withoutResponse: _bleTxWithoutResponse,
      );
    } catch (_) {}
  }

  // MARK: - Device Discovery & Connection (Unified RFCOMM + BLE)

  Future<void> startScan() async {
    _discovered.clear();

    // 1. Instant paired Classic Bluetooth RFCOMM enumeration on Windows
    if (!kIsWeb && Platform.isWindows) {
      for (final d in _rust.listPairedRfcommDevices()) {
        _discovered[d.id] = DiscoveredHeadphone(
          id: d.id,
          name: d.name,
          isRfcomm: true,
          isEdifier: d.isEdifier,
        );
      }
    }

    isScanning = true;
    notifyListeners();

    try {
      await UniversalBle.requestPermissions();

      // Check system-connected BLE peripherals first (vital on iOS/macOS)
      final sysDevices = await UniversalBle.getSystemDevices(
        withServices: const [
          '48093801-1a48-11e9-ab14-d663bd873d93',
          '48097901-1a48-11e9-ab14-d663bd873d93',
          '48090000-1a48-11e9-ab14-d663bd873d93',
          '0000180f-0000-1000-8000-00805f9b34fb',
        ],
      );
      for (final d in sysDevices) {
        _onBleScanResult(d);
      }

      await UniversalBle.startScan();
      Future<void>.delayed(const Duration(seconds: 12), () {
        if (isScanning) {
          unawaited(stopScan());
        }
      });
    } catch (_) {
      isScanning = false;
      notifyListeners();
    }
  }

  Future<void> stopScan() async {
    isScanning = false;
    try {
      await UniversalBle.stopScan();
    } catch (_) {}
    notifyListeners();
  }

  void _onBleScanResult(BleDevice d) {
    final rawName = (d.rawName ?? d.name ?? '').trim();
    final upper = rawName.toUpperCase();
    final hasEdifierName = upper.contains('EDIFIER') ||
        upper.contains('W820') ||
        rawName.contains('漫步者');
    final hasEdifierService =
        d.services.any((u) => _rust.isEdifierServiceUuid(u));
    final hasEdifierMfg =
        d.manufacturerDataList.any((m) => m.companyId == 0x07E0);
    final isCandidate = hasEdifierName || hasEdifierService || hasEdifierMfg;

    if (!isCandidate && rawName.isEmpty) return;

    _discovered[d.deviceId] = DiscoveredHeadphone(
      id: d.deviceId,
      name: rawName.isEmpty ? 'EDIFIER BLE' : rawName,
      isRfcomm: false,
      isEdifier: isCandidate,
      rssi: d.rssi,
    );
    notifyListeners();
  }

  Future<bool> connectDevice(DiscoveredHeadphone target) async {
    await stopScan();
    isConnecting = true;
    notifyListeners();

    try {
      if (target.isRfcomm) {
        final ok = _rust.connectRfcomm(macId: target.id, name: target.name);
        if (ok) {
          await _saveBoundDevice(target.id, target.name, 'rfcomm');
          snapshot = _rust.tick();
          return true;
        }
        return false;
      } else {
        return await _connectBleById(target.id, fallbackName: target.name);
      }
    } finally {
      isConnecting = false;
      snapshot = _rust.tick();
      notifyListeners();
    }
  }

  Future<bool> reconnectSavedDevice() async {
    final id = savedDeviceId;
    if (id == null || isConnecting || snapshot.isConnected) return false;

    isConnecting = true;
    notifyListeners();
    try {
      if (savedTransport == 'rfcomm' && !kIsWeb && Platform.isWindows) {
        final ok = _rust.connectRfcomm(
          macId: id,
          name: savedDeviceName ?? 'EDIFIER W820NB',
        );
        snapshot = _rust.tick();
        return ok;
      }
      return await _connectBleById(
        id,
        fallbackName: savedDeviceName ?? 'EDIFIER W820NB',
      );
    } finally {
      isConnecting = false;
      snapshot = _rust.tick();
      notifyListeners();
    }
  }

  Future<bool> _connectBleById(
    String deviceId, {
    required String fallbackName,
  }) async {
    try {
      await UniversalBle.requestPermissions();
      await UniversalBle.connect(
        deviceId,
        timeout: const Duration(seconds: 15),
      );

      final services = await UniversalBle.discoverServices(deviceId);
      BleService? matchedService;
      BleCharacteristic? rxChar;
      BleCharacteristic? txChar;

      for (final svc in services) {
        if (!_rust.isEdifierServiceUuid(svc.uuid)) continue;
        for (final ch in svc.characteristics) {
          final canNotify =
              ch.properties.contains(CharacteristicProperty.notify) ||
                  ch.properties.contains(CharacteristicProperty.indicate);
          final canWrite =
              ch.properties.contains(CharacteristicProperty.write) ||
                  ch.properties
                      .contains(CharacteristicProperty.writeWithoutResponse);

          if (rxChar == null && canNotify && _rust.isEdifierRxUuid(ch.uuid)) {
            rxChar = ch;
          }
          if (txChar == null && canWrite && _rust.isEdifierTxUuid(ch.uuid)) {
            txChar = ch;
          }
        }
        rxChar ??= svc.characteristics.where((c) {
          return c.properties.contains(CharacteristicProperty.notify) ||
              c.properties.contains(CharacteristicProperty.indicate);
        }).firstOrNull;
        txChar ??= svc.characteristics.where((c) {
          return c.properties.contains(CharacteristicProperty.write) ||
              c.properties
                  .contains(CharacteristicProperty.writeWithoutResponse);
        }).firstOrNull;

        if (rxChar != null && txChar != null) {
          matchedService = svc;
          break;
        }
      }

      if (matchedService == null || rxChar == null || txChar == null) {
        await UniversalBle.disconnect(deviceId);
        return false;
      }

      _bleDeviceId = deviceId;
      _bleServiceUuid = matchedService.uuid;
      _bleTxUuid = txChar.uuid;
      _bleTxWithoutResponse =
          !txChar.properties.contains(CharacteristicProperty.write);

      await _rxSub?.cancel();
      _rxSub = UniversalBle.characteristicValueStream(
        deviceId,
        rxChar.uuid,
        serviceId: matchedService.uuid,
      ).listen((bytes) {
        _rust.ingestRxBytes(bytes);
        snapshot = _rust.tick();
        notifyListeners();
      });

      await UniversalBle.subscribeNotifications(
        deviceId,
        matchedService.uuid,
        rxChar.uuid,
      );

      await _connSub?.cancel();
      _connSub = UniversalBle.connectionStream(deviceId).listen((connected) {
        if (!connected) {
          _clearBleSession();
          _rust.setBleConnection(connected: false);
          snapshot = _rust.tick();
          notifyListeners();
        }
      });

      _rust.setBleConnection(
        connected: true,
        deviceName: fallbackName,
        serviceUuid: matchedService.uuid,
      );
      await _saveBoundDevice(deviceId, fallbackName, 'ble');
      snapshot = _rust.tick();
      notifyListeners();

      // Query initial headphone telemetry (battery, ANC mode, game mode, firmware, custom name)
      for (final kind in [
        EdifierCommandKind.queryBattery,
        EdifierCommandKind.queryNoiseMode,
        EdifierCommandKind.queryGameMode,
        EdifierCommandKind.queryFirmware,
        EdifierCommandKind.queryDeviceName,
      ]) {
        await Future<void>.delayed(const Duration(milliseconds: 140));
        await sendCommand(kind);
      }
      return true;
    } catch (_) {
      _clearBleSession();
      return false;
    }
  }

  Future<void> disconnect() async {
    if (snapshot.transport == 'rfcomm') {
      _rust.disconnectRfcomm();
    } else if (_bleDeviceId != null) {
      final id = _bleDeviceId!;
      _clearBleSession();
      try {
        await UniversalBle.disconnect(id);
      } catch (_) {}
      _rust.setBleConnection(connected: false);
    }
    snapshot = _rust.tick();
    notifyListeners();
  }

  Future<void> _saveBoundDevice(
    String id,
    String name,
    String transport,
  ) async {
    savedDeviceId = id;
    savedDeviceName = name;
    savedTransport = transport;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSavedId, id);
    await prefs.setString(_kSavedName, name);
    await prefs.setString(_kSavedTransport, transport);
  }

  void _clearBleSession() {
    _rxSub?.cancel();
    _rxSub = null;
    _bleDeviceId = null;
    _bleServiceUuid = null;
    _bleTxUuid = null;
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _scanSub?.cancel();
    _connSub?.cancel();
    _rxSub?.cancel();
    super.dispose();
  }
}
