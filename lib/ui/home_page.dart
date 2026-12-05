import 'package:edifier_core_ffi/edifier_core_ffi.dart';
import 'package:flutter/material.dart';

import '../services/app_controller.dart';
import 'sheets/connect_sheet.dart';
import 'sheets/settings_sheet.dart';

class HomePage extends StatelessWidget {
  final AppController controller;

  const HomePage({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final cs = theme.colorScheme;
        final snap = controller.snapshot;

        return Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 360;
                final ringSize = isCompact ? 164.0 : 200.0;

                return Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: isCompact ? 14 : 24,
                      vertical: isCompact ? 12 : 24,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTopBar(context, snap, cs, isCompact),
                          SizedBox(height: isCompact ? 16 : 24),
                          _buildCountdownCard(
                              context, snap, cs, ringSize, isCompact),
                          SizedBox(height: isCompact ? 12 : 16),
                          _buildDurationCard(context, snap, cs, isCompact),
                          if (snap.isConnected) ...[
                            SizedBox(height: isCompact ? 12 : 16),
                            _buildNoiseModeBar(context, snap, cs),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    EngineSnapshot snap,
    ColorScheme cs,
    bool isCompact,
  ) {
    final theme = Theme.of(context);
    final statusColor =
        snap.isConnected ? const Color(0xFF10B981) : cs.onSurfaceVariant;

    return Row(
      children: [
        Flexible(
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => _openConnectSheet(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: statusColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      snap.isConnected ? snap.deviceName : '未连接耳机 · 点击连接',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (snap.isConnected && snap.batteryPercent != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${snap.batteryPercent}%',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: '设置',
          onPressed: () => _openSettingsSheet(context),
          icon: const Icon(Icons.tune_rounded, size: 20),
        ),
      ],
    );
  }

  Widget _buildCountdownCard(
    BuildContext context,
    EngineSnapshot snap,
    ColorScheme cs,
    double ringSize,
    bool isCompact,
  ) {
    final theme = Theme.of(context);
    final ringColor = _phaseAccentColor(snap.phase, cs);

    return Container(
      padding: EdgeInsets.all(isCompact ? 18 : 24),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        children: [
          SizedBox(
            width: ringSize,
            height: ringSize,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: snap.progress,
                    strokeWidth: 5.5,
                    strokeCap: StrokeCap.round,
                    backgroundColor: cs.outlineVariant.withValues(alpha: 0.2),
                    valueColor: AlwaysStoppedAnimation<Color>(ringColor),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      snap.phase == MonitorPhase.poweredOff
                          ? 'OFF'
                          : snap.formattedCountdown,
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontSize: isCompact ? 34 : 42,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _phaseStatusLabel(snap),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: ringColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: isCompact ? 16 : 22),
          Row(
            children: [
              Text(
                '无音频自动关机',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 8),
              Switch.adaptive(
                value: snap.enabled,
                onChanged: controller.setEnabled,
              ),
              const Spacer(),
              if (snap.phase == MonitorPhase.countingDown)
                TextButton(
                  onPressed: controller.resetCountdown,
                  child: const Text('重置'),
                ),
              TextButton(
                onPressed: snap.isConnected
                    ? () => _confirmPowerOff(context)
                    : null,
                style: TextButton.styleFrom(
                  foregroundColor: cs.error,
                ),
                child: const Text('立即关机'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDurationCard(
    BuildContext context,
    EngineSnapshot snap,
    ColorScheme cs,
    bool isCompact,
  ) {
    final theme = Theme.of(context);
    final isPreset = AppController.presetMinutes.contains(snap.timeoutMinutes);

    return Container(
      padding: EdgeInsets.all(isCompact ? 14 : 18),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '关机时长',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Text(
                '${snap.timeoutMinutes} 分钟',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mins in AppController.presetMinutes)
                _DurationChip(
                  label: '${mins}m',
                  selected: snap.timeoutMinutes == mins,
                  onTap: () => controller.setTimeoutMinutes(mins),
                ),
              _DurationChip(
                label: isPreset ? '自定义' : '${snap.timeoutMinutes}m',
                selected: !isPreset,
                onTap: () =>
                    _showCustomMinutesDialog(context, snap.timeoutMinutes),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(
              value: snap.timeoutMinutes.clamp(1, 180).toDouble(),
              min: 1,
              max: 180,
              onChanged: (v) => controller.setTimeoutMinutes(v.round()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoiseModeBar(
    BuildContext context,
    EngineSnapshot snap,
    ColorScheme cs,
  ) {
    return SegmentedButton<int>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: 2, label: Text('降噪')),
        ButtonSegment(value: 3, label: Text('通透')),
        ButtonSegment(value: 1, label: Text('标准')),
      ],
      selected: {snap.noiseMode.clamp(1, 3)},
      onSelectionChanged: (set) {
        if (set.isNotEmpty) {
          controller.setNoiseMode(set.first);
        }
      },
    );
  }

  Color _phaseAccentColor(MonitorPhase phase, ColorScheme cs) {
    switch (phase) {
      case MonitorPhase.audioPlaying:
        return const Color(0xFF10B981);
      case MonitorPhase.countingDown:
        return cs.primary;
      case MonitorPhase.triggerPowerOff:
      case MonitorPhase.poweredOff:
        return cs.error;
      case MonitorPhase.disabled:
      case MonitorPhase.disconnected:
        return cs.onSurfaceVariant.withValues(alpha: 0.65);
    }
  }

  String _phaseStatusLabel(EngineSnapshot snap) {
    switch (snap.phase) {
      case MonitorPhase.disabled:
        return '自动关机已暂停';
      case MonitorPhase.disconnected:
        return '等待连接耳机';
      case MonitorPhase.audioPlaying:
        return '正在播放音频 · 计时已暂停';
      case MonitorPhase.countingDown:
        return '无音频输出 · 倒计时中';
      case MonitorPhase.triggerPowerOff:
        return '正在发送关机指令...';
      case MonitorPhase.poweredOff:
        return '已发送 0xCE 自动关机';
    }
  }

  void _openConnectSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (_) => ConnectSheet(controller: controller),
    );
  }

  void _openSettingsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (_) => SettingsSheet(controller: controller),
    );
  }

  Future<void> _confirmPowerOff(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('立即关闭耳机？'),
        content: const Text('将发送 0xCE 指令立即关闭漫步者 W820NB 电源。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('关机'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await controller.powerOffNow();
    }
  }

  Future<void> _showCustomMinutesDialog(
      BuildContext context, int current) async {
    final textCtrl = TextEditingController(text: '$current');
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自定义关机分钟数'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            hintText: '1 ~ 720 分钟',
            suffixText: '分钟',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final v = int.tryParse(textCtrl.text.trim());
              if (v != null && v >= 1 && v <= 720) {
                Navigator.of(ctx).pop(v);
              }
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (result != null) {
      await controller.setTimeoutMinutes(result);
    }
  }
}

class _DurationChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DurationChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? cs.primary
              : cs.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: selected ? cs.onPrimary : cs.onSurface,
                fontWeight: FontWeight.w600,
              ),
        ),
      ),
    );
  }
}
