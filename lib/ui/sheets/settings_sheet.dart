import 'package:flutter/material.dart';

import '../../services/app_controller.dart';

class SettingsSheet extends StatelessWidget {
  final AppController controller;

  const SettingsSheet({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final snap = controller.snapshot;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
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
                Text(
                  '偏好设置',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                _SettingTile(
                  title: '启动时自动重连耳机',
                  subtitle: '记忆上次绑定的漫步者耳机并静默连接',
                  value: controller.autoReconnect,
                  onChanged: controller.setAutoReconnect,
                ),
                _SettingTile(
                  title: '同步耳机硬件定时兜底 (0xD1)',
                  subtitle: '静音时同步写入耳机内置定时寄存器，断连仍可关机',
                  value: controller.hwTimerSync,
                  onChanged: controller.setHwTimerSync,
                ),
                if (snap.isConnected)
                  _SettingTile(
                    title: '游戏低延迟模式',
                    subtitle: '切换漫步者耳机 0x09 低延迟音频通道',
                    value: snap.gameMode,
                    onChanged: controller.setGameMode,
                  ),
                if (snap.firmwareVersion != null || snap.macAddress != null) ...[
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (snap.firmwareVersion != null)
                        Text(
                          '固件 v${snap.firmwareVersion}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      if (snap.macAddress != null)
                        Text(
                          'MAC ${snap.macAddress}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SettingTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch.adaptive(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
