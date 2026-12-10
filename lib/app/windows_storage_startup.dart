import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../core/build/build_channel.dart';
import '../core/storage/windows_legacy_storage.dart';

Future<Widget> prepareWindowsStorage(Widget app) async {
  if (!Platform.isWindows || !(isInternalBuild || isBetaBuild)) return app;
  try {
    final current = await getApplicationSupportDirectory();
    final channel = isInternalBuild ? 'internal' : 'beta';
    final normalized = current.path.replaceAll('\\', '/').toLowerCase();
    if (!normalized.endsWith('/com.workspace.client.$channel/adventurers guild $channel')) {
      throw StateError('当前版本的个人数据目录未正确隔离，请重新下载安装包。');
    }
    final legacy = Directory(
      '${current.parent.parent.path}/com.workspace.client/Adventurers Guild',
    );
    final storage = WindowsLegacyStorage(legacy: legacy, current: current);
    await storage.recoverInterruptedTransfer();
    if (await storage.choiceFile.exists()) return app;
    if (!await storage.hasData(legacy)) {
      await storage.keepIndependent();
      return app;
    }
    return _StorageGate(
      app: app,
      storage: storage,
      hasCurrentData: await storage.hasData(current),
    );
  } catch (error) {
    return MaterialApp(
      title: '冒险者公会',
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('无法安全打开个人数据'),
            Text('$error'),
            FilledButton(onPressed: () => exit(0), child: const Text('退出')),
          ]),
        )),
      ),
    );
  }
}

class _StorageGate extends StatefulWidget {
  const _StorageGate({
    required this.app,
    required this.storage,
    required this.hasCurrentData,
  });

  final Widget app;
  final WindowsLegacyStorage storage;
  final bool hasCurrentData;

  @override
  State<_StorageGate> createState() => _StorageGateState();
}

class _StorageGateState extends State<_StorageGate> {
  bool _busy = false;
  bool _done = false;
  String? _error;

  String get _channelLabel => isInternalBuild ? '内测版' : '测试版';

  Future<void> _ensureIdle() async {
    final profile = widget.storage.legacy.absolute.path
        .replaceAll('/', '\\')
        .replaceAll("'", "''");
    final script =
        "\$ErrorActionPreference='Stop'; "
        "\$p = @(Get-CimInstance Win32_Process | Where-Object { "
        "(\$_.Name -eq 'adventurers_guild.exe' -and \$_.ProcessId -ne $pid) -or "
        "\$_.Name -eq 'AdventurersGuild.DesktopPet.exe' -or "
        "(\$_.Name -eq 'syncthing.exe' -and \$_.CommandLine -and "
        "\$_.CommandLine.Replace('/', '\\').IndexOf('$profile', "
        "[StringComparison]::OrdinalIgnoreCase) -ge 0) "
        "}); if (\$p.Count -gt 0) { exit 1 }";
    final result = await Process.run('powershell.exe', [
      '-NoProfile', '-NonInteractive', '-Command', script,
    ]);
    if (result.exitCode != 0) {
      throw StateError('请先关闭旧版公会、桌宠及其同步进程，再迁移数据。');
    }
  }

  Future<void> _choose(bool transfer) async {
    setState(() { _busy = true; _error = null; });
    try {
      if (transfer) {
        await widget.storage.transfer(
          ensureIdle: _ensureIdle,
          internal: isInternalBuild,
        );
      } else {
        await widget.storage.keepIndependent();
      }
      if (mounted) setState(() { _done = true; });
    } catch (error) {
      if (mounted) setState(() { _error = '$error'; });
    } finally {
      if (mounted) setState(() { _busy = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.app;
    return MaterialApp(
      title: '冒险者公会',
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('旧版个人数据', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 16),
                  Text(widget.hasCurrentData
                    ? '检测到旧版共用数据和已有$_channelLabel数据。为避免覆盖，两份数据都会保留。可以继续使用已有数据，或先从旧版导出完整备份后再导入。'
                    : '旧版本的测试版与内测版可能共用个人数据。迁移会将旧数据交给当前$_channelLabel，另一版本将不再使用这份数据。原始备份会保留。若两边有不同数据，请先备份并确认归属。'),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 20),
                  if (_busy) const LinearProgressIndicator(),
                  if (!widget.hasCurrentData)
                    FilledButton(
                      onPressed: _busy ? null : () => _choose(true),
                      child: Text('迁移旧数据到$_channelLabel'),
                    ),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _choose(false),
                    child: Text(widget.hasCurrentData
                        ? '使用已有$_channelLabel数据'
                        : '保留旧数据，独立使用$_channelLabel'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => exit(0),
                    child: const Text('退出'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
