import '../../shared/presentation/spotlight_guide.dart';

import 'package:flutter/material.dart';
import '../../../core/portability/storage_byte_format.dart';

import '../../../core/sync/sync_coordinator.dart';
import '../../../core/cloud_sync/workspace_peer_sync_session.dart';
import '../../../core/theme/app_theme_store.dart';
import 'sync_page_common.dart';
import 'sync_conflict_section.dart';

class DeviceSyncPage extends StatefulWidget {
  const DeviceSyncPage({
    required this.coordinator,
    this.peerSession,
    this.themeStore,
    this.guideTargets,
    super.key,
  });

  final SyncCoordinator coordinator;
  final WorkspacePeerSyncSession? peerSession;
  final AppThemeStore? themeStore;
  final QuickStartGuideTargets? guideTargets;

  @override
  State<DeviceSyncPage> createState() => _DeviceSyncPageState();
}

class _DeviceSyncPageState extends State<DeviceSyncPage> {
  String? _activationError;

  @override
  void initState() {
    super.initState();
    _activateTransport();
  }

  Future<void> _activateTransport() async {
    try {
      await widget.coordinator.activateTransport();
    } catch (e) {
      if (mounted) {
        setState(() => _activationError = '同步启动失败：${syncErrorMessage(e)}');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final coordinator = widget.coordinator;

    return AnimatedBuilder(
      animation: Listenable.merge([
        coordinator, widget.peerSession, widget.themeStore,
      ]),
      builder: (context, _) {
        final status = coordinator.transportStatus;
        final colors = Theme.of(context).colorScheme;
        final online = widget.peerSession?.service;
        final nativeError = coordinator.lastError;
        final onlineError = online?.lastError;
        final error = nativeError ?? onlineError;
        final hasPendingData = hasVisibleSyncProgress(status.syncProgress);
        final backgroundPending = widget.themeStore?.workspaceBackgroundPath != null &&
            widget.themeStore?.hasImageBackground == false;
        final hasWebPeer = coordinator.accountStore.syncSnapshot?.activeDevices
                .any((device) => device.platform == 'web') ?? false;

        return GuildDeviceSyncPageLayout(
          activationError: _activationError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.error_outline, size: 48, color: colors.error),
                        const SizedBox(height: 16),
                        Text(
                          _activationError!,
                          style: TextStyle(color: colors.error),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          onPressed: () {
                            setState(() => _activationError = null);
                            _activateTransport();
                          },
                          icon: const Icon(Icons.refresh),
                          label: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : null,
          controls: SpotlightTarget(
                targetKey: widget.guideTargets?.syncKey,
                child: SyncSectionCard(
                title: '同步控制',
                icon: coordinator.syncPaused
                    ? Icons.pause_circle_outline_rounded
                    : Icons.sync_rounded,
                child: GuildSyncAutoControl(
                  paused: coordinator.syncPaused,
                  busy: coordinator.syncBusy,
                  onChanged: (enabled) async {
                    if (enabled) {
                      await coordinator.resumeTransport();
                    } else {
                      await coordinator.pauseTransport();
                    }
                  },
                ),
                ),
              ),
          action: SyncPrimaryAction(
                  busy: coordinator.syncBusy || online?.syncing == true,
                  onPressed: coordinator.syncBusy || coordinator.syncPaused ||
                      online?.syncing == true
                      ? null
                      : () async {
                          try {
                            online?.requestReconciliation();
                            await coordinator.refreshNow();
                            if (context.mounted) {
                              _message(context, '已发起同步');
                            }
                          } catch (error) {
                            if (context.mounted) {
                              _message(context, '同步失败：${syncErrorMessage(error)}');
                            }
                          }
                        },
                  label: coordinator.syncPaused
                      ? '同步已暂停'
                      : coordinator.syncBusy || online?.syncing == true
                          ? '同步中…'
                          : '同步',
              ),
          status: SyncSectionCard(
                title: '同步状态',
                icon: Icons.sync_alt_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SyncStatusRow(
                      label: '同步服务',
                      value: coordinator.syncPaused
                          ? '已暂停'
                          : status.available
                              ? status.running
                                  ? '运行中'
                                  : '正在启动'
                              : '不可用',
                      good: !coordinator.syncPaused &&
                          status.available &&
                          status.running,
                    ),
                    const SizedBox(height: 8),
                    SyncStatusRow(
                      label: '传输状态',
                      value: coordinator.syncPaused
                          ? '已暂停'
                          : !status.available
                              ? '尚未建立'
                              : !status.running
                                  ? '等待同步服务启动'
                                  : status.connectedDeviceIds.isNotEmpty
                                      ? '已连接 ${status.connectedDeviceIds.length} 台设备'
                                      : '等待其他设备',
                      good: !coordinator.syncPaused &&
                          status.running &&
                          status.connectedDeviceIds.isNotEmpty,
                    ),
                    if (hasWebPeer) ...[
                      const SizedBox(height: 8),
                      SyncStatusRow(
                        label: '网页同步通道',
                        value: coordinator.syncPaused
                            ? '已暂停'
                            : onlineError != null
                                ? '数据交换异常'
                                : online?.connected != true
                                    ? '等待连接'
                                    : online?.lastPeerResponseAt == null
                                        ? '已连接，等待设备响应'
                                        : '已收到设备响应',
                        good: !coordinator.syncPaused && onlineError == null &&
                            online?.connected == true && online?.lastPeerResponseAt != null,
                      ),
                    ],
                    if (status.folderState != null) ...[
                      const SizedBox(height: 8),
                      SyncStatusRow(
                        label: '数据状态',
                        value: coordinator.syncPaused
                            ? '已暂停'
                            : error != null
                                ? '同步异常'
                                : backgroundPending
                                    ? '等待背景图片'
                                    : hasPendingData
                                    ? status.connectedDeviceIds.isEmpty
                                        ? '等待其他设备'
                                        : '正在同步'
                                    : _folderStateLabel(status.folderState!),
                        good: !coordinator.syncPaused &&
                            error == null &&
                            !hasPendingData &&
                            !backgroundPending &&
                            status.folderState == 'idle',
                      ),
                    ],
                    if (!coordinator.syncPaused && hasPendingData) ...[
                      const SizedBox(height: 14),
                      _SyncTransferProgress(
                        progress: status.syncProgress!,
                        waiting: error != null || status.connectedDeviceIds.isEmpty,
                      ),
                    ],
                    const SizedBox(height: 8),
                    SyncStatusRow(
                      label: '数据冲突',
                      value: coordinator.conflictCount == 0
                          ? '无'
                          : '${coordinator.conflictCount} 项待确认',
                      good: coordinator.conflictCount == 0,
                    ),
                    if (nativeError != null) ...[
                      const SizedBox(height: 12),
                      Text('原生设备同步：${syncErrorMessage(nativeError)}',
                        style: TextStyle(color: colors.error)),
                    ],
                    if (onlineError != null) ...[
                      const SizedBox(height: 12),
                      Text('网页同步：${syncErrorMessage(onlineError)}',
                        style: TextStyle(color: colors.error)),
                    ],
                  ],
                ),
              ),
          extraSections: [
              if (coordinator.conflicts.isNotEmpty)
                SyncConflictSection(
                  coordinator: SyncConflictContext(
                    accountState: coordinator.accountStore.syncSnapshot,
                    deviceId: coordinator.deviceId,
                    nodePresetStore: coordinator.nodePresetStore,
                    orderStore: coordinator.orderStore,
                    productStore: coordinator.productStore,
                    focusStore: coordinator.focusStore,
                  ),
                  conflicts: coordinator.conflicts,
                  onResolve: coordinator.resolveConflict,
                ),
          ],
        );
      },
    );
  }

  static void _message(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

class _SyncTransferProgress extends StatelessWidget {
  const _SyncTransferProgress({
    required this.progress,
    required this.waiting,
  });

  final Map<String, dynamic> progress;
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (:completion, percent: percentText, :direction, :remoteState,
      :repairingHandshake, :peerLabel) = readSyncProgress(progress);
    final globalBytes = (progress['globalBytes'] as num?)?.toInt() ?? 0;
    final needBytes = (progress['needBytes'] as num?)?.toInt() ?? 0;
    final completedBytes = globalBytes > needBytes
        ? globalBytes - needBytes
        : 0;
    final completed = !hasVisibleSyncProgress(progress);
    final title = waiting
        ? '尚有数据未同步'
        : repairingHandshake
        ? remoteState == 'paused'
            ? '$peerLabel 同步目录已暂停，正在恢复'
            : '$peerLabel 已连接，正在确认双向共享目录'
        : completed
        ? '数据已同步'
        : direction == 'sending'
        ? '正在同步到$peerLabel'
        : '本机正在接收数据';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                percentText,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: repairingHandshake && !waiting ? null : completion / 100,
          ),
          if (globalBytes > 0) ...[
            const SizedBox(height: 8),
            Text(
              '${formatStorageBytes(completedBytes)} / ${formatStorageBytes(globalBytes)}'
              '${needBytes > 0 ? ' · 剩余 ${formatStorageBytes(needBytes)}' : ''}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}




String _folderStateLabel(String value) {
  return switch (value) {
    'idle' => '已同步',
    'syncing' => '正在同步',
    'scanning' => '正在检查改动',
    'error' => '同步异常',
    _ => '等待同步',
  };
}
