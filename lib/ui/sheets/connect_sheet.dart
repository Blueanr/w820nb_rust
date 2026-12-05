import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/app_controller.dart';

class ConnectSheet extends StatefulWidget {
  final AppController controller;

  const ConnectSheet({super.key, required this.controller});

  @override
  State<ConnectSheet> createState() => _ConnectSheetState();
}

class _ConnectSheetState extends State<ConnectSheet> {
  @override
  void initState() {
    super.initState();
    if (!widget.controller.snapshot.isConnected &&
        !widget.controller.isScanning) {
      widget.controller.startScan();
    }
  }

  @override
  void dispose() {
    widget.controller.stopScan();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final snap = ctrl.snapshot;
        final devices = ctrl.discoveredDevices;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: cs.onSurfaceVariant.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text(
                      '连接耳机',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    if (snap.isConnected)
                      TextButton(
                        onPressed: () => ctrl.disconnect(),
                        child: Text(
                          '断开连接',
                          style: TextStyle(color: cs.error),
                        ),
                      )
                    else
                      TextButton.icon(
                        onPressed:
                            ctrl.isConnecting ? null : () => ctrl.startScan(),
                        icon: ctrl.isScanning
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(ctrl.isScanning ? '搜索中' : '刷新'),
                      ),
                  ],
                ),
                if (!kIsWeb && Platform.isWindows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Windows 支持直接连接系统已配对的经典蓝牙 (RFCOMM) 或低功耗 BLE',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                Flexible(
                  child: devices.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.headphones_rounded,
                                size: 36,
                                color:
                                    cs.onSurfaceVariant.withValues(alpha: 0.5),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                ctrl.isScanning
                                    ? '正在搜索漫步者 W820NB...'
                                    : '未发现耳机，请确认耳机已开机且未被手机 App 占用',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 320),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: devices.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final item = devices[index];
                              return Material(
                                color: cs.surfaceContainerHighest
                                    .withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(14),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: ctrl.isConnecting
                                      ? null
                                      : () async {
                                          final nav = Navigator.of(context);
                                          final messenger =
                                              ScaffoldMessenger.of(context);
                                          final ok =
                                              await ctrl.connectDevice(item);
                                          if (!mounted) return;
                                          if (ok) {
                                            nav.pop();
                                          } else {
                                            messenger.showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                    '连接失败，请确认耳机开机且未被其他客户端独占'),
                                              ),
                                            );
                                          }
                                        },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.headphones_rounded,
                                          size: 20,
                                          color: item.isEdifier
                                              ? cs.primary
                                              : cs.onSurfaceVariant,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme.textTheme.bodyMedium
                                                    ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              Text(
                                                item.isRfcomm
                                                    ? '系统已配对 · RFCOMM'
                                                    : 'BLE${item.rssi != null ? ' · ${item.rssi} dBm' : ''}',
                                                style: theme.textTheme.labelSmall
                                                    ?.copyWith(
                                                  color: cs.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (ctrl.isConnecting)
                                          const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2),
                                          )
                                        else
                                          Text(
                                            '连接',
                                            style: theme.textTheme.labelLarge
                                                ?.copyWith(
                                              color: cs.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      '显示非漫步者 BLE 设备',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    Switch.adaptive(
                      value: ctrl.showAllBleDevices,
                      onChanged: ctrl.setShowAllBleDevices,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
