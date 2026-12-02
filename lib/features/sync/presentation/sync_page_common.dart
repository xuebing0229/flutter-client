import 'package:flutter/material.dart';

import '../../../core/theme/guild_visual_theme.dart';
import '../../shared/presentation/workspace_stats_card.dart';

/// The same page shell and section order on native and browser clients.
class GuildDeviceSyncPageLayout extends StatelessWidget {
  const GuildDeviceSyncPageLayout({
    required this.controls,
    required this.action,
    required this.status,
    this.extraSections = const [],
    this.activationError,
    super.key,
  });

  final Widget controls;
  final Widget action;
  final Widget status;
  final List<Widget> extraSections;
  final Widget? activationError;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '设备同步',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: activationError ??
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              controls,
              const SizedBox(height: 14),
              action,
              const SizedBox(height: 14),
              status,
              for (final section in extraSections) ...[
                const SizedBox(height: 14),
                section,
              ],
            ],
          ),
    );
  }
}

class SyncSectionCard extends StatelessWidget {
  const SyncSectionCard({
    required this.title,
    required this.icon,
    required this.child,
    super.key,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GuildContentPanel(
      child: buildSectionCardContent(
        context,
        title: title,
        icon: icon,
        child: child,
      ),
    );
  }
}

class SyncStatusRow extends StatelessWidget {
  const SyncStatusRow({
    required this.label,
    required this.value,
    required this.good,
    super.key,
  });

  final String label;
  final String value;
  final bool good;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(
          good ? Icons.check_circle_rounded : Icons.circle_outlined,
          size: 18,
          color: good ? colors.primary : colors.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Text('$label：'),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class SyncPrimaryAction extends StatelessWidget {
  const SyncPrimaryAction({
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.icon = Icons.sync_rounded,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: busy ? null : onPressed,
        icon: busy
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(icon),
        label: Text(label),
      ),
    );
  }
}

/// The native auto-sync switch, shared with browser transports.
class GuildSyncAutoControl extends StatelessWidget {
  const GuildSyncAutoControl({
    required this.paused, required this.busy, required this.onChanged,
    this.activeSubtitle = '前台和后台都自动同步设备数据。',
    this.pausedSubtitle = '前台和后台都不会交换设备数据；本地编辑会保留。',
    super.key,
  });
  final bool paused;
  final bool busy;
  final Future<void> Function(bool) onChanged;
  final String activeSubtitle;
  final String pausedSubtitle;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: Text(paused ? '同步已暂停' : '允许自动同步'),
      subtitle: Text(paused ? pausedSubtitle : activeSubtitle),
      value: !paused,
      onChanged: busy ? null : (enabled) async {
        try {
          await onChanged(enabled);
        } catch (error) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('切换同步状态失败：${syncErrorMessage(error)}'),
              behavior: SnackBarBehavior.floating,
            ));
          }
        }
      },
    );
  }
}

/// Keep the foreground overlay and the detailed status page in agreement.
bool hasVisibleSyncProgress(Map<String, dynamic>? progress) {
  if (progress == null) return false;
  final completion = ((progress['completion'] as num?)?.toDouble() ?? 100)
      .clamp(0, 100)
      .toDouble();
  final globalBytes = (progress['globalBytes'] as num?)?.toInt() ?? 0;
  final needBytes = (progress['needBytes'] as num?)?.toInt() ?? 0;
  final globalItems = (progress['globalItems'] as num?)?.toInt() ?? 0;
  final needItems = (progress['needItems'] as num?)?.toInt() ?? 0;
  final hasData = globalBytes > 0 || globalItems > 0;
  final unfinished = completion < 99.95 || needBytes > 0 || needItems > 0;
  return hasData && unfinished;
}

({double completion, String percent, String? direction, String? remoteState,
  bool repairingHandshake, String peerLabel}) readSyncProgress(
    Map<String, dynamic> progress,
) {
  final completion = ((progress['completion'] as num?)?.toDouble() ?? 0)
      .clamp(0, 100).toDouble();
  final deviceName = progress['deviceName']?.toString().trim() ?? '';
  final remoteState = progress['remoteState']?.toString().trim();
  return (
    completion: completion,
    percent: completion >= 99.95 ? '100%' : '${completion.toStringAsFixed(1)}%',
    direction: progress['direction']?.toString(),
    remoteState: remoteState,
    repairingHandshake: remoteState == 'notSharing' || remoteState == 'paused',
    peerLabel: deviceName.isEmpty ? '另一台设备' : '「$deviceName」',
  );
}

 
/// Translate transport diagnostics at the shared user-facing boundary.
/// The coordinator retains the original diagnostic for troubleshooting.
String syncErrorMessage(Object error) {
  final raw = error.toString().trim();
  final lower = raw.toLowerCase();
  if (lower.contains('no connected device has the required version of this file')) {
    return '暂无在线设备持有所需的数据版本。请打开最近同步过的设备并保持同步开启。';
  }
  if (lower.contains('no space left on device') ||
      lower.contains('disk full')) {
    return '设备存储空间不足，请清理空间后重试。';
  }
  if (lower.contains('permission denied') || lower.contains('access is denied')) {
    return '无法访问同步文件，请检查设备存储权限。';
  }
  if (lower.contains('timed out') || lower.contains('timeoutexception') ||
      lower.contains('connection refused') || lower.contains('network is unreachable') ||
      lower.contains('failed host lookup') || lower.contains('connection reset')) {
    return '同步连接失败，请检查网络后重试。';
  }
  final message = raw.replaceFirst(
    RegExp(r'^(?:Bad state|FormatException|StateError|Exception):\s*'),
    '',
  );
  if (RegExp(r'^[\u3400-\u9fff]').hasMatch(message)) {
    final separator = message.indexOf(RegExp(r'[:：]'));
    if (separator >= 0 &&
        RegExp(r'[A-Za-z]{3,}').hasMatch(message.substring(separator + 1))) {
      return '${message.substring(0, separator)}。请稍后重试。';
    }
    return message;
  }
  return '同步遇到异常，请稍后重试。';
}
