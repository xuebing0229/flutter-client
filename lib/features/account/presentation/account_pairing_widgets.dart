import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

class GuildPairingCodeCard extends StatelessWidget {
  const GuildPairingCodeCard({required this.controller, required this.busy,
    required this.onJoin, super.key});
  final TextEditingController controller;
  final bool busy;
  final VoidCallback onJoin;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.link_rounded, size: 34, color: colors.primary),
                  const SizedBox(height: 10),
                  Text(
                    '配对码加入',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '无法扫码时，在原设备「账号与设备 → 添加设备」里复制配对码。'
                    '粘贴后本机会生成一枚回应码，需要再填回原设备确认。',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    enabled: !busy,
                    minLines: 3,
                    maxLines: 6,
                    keyboardType: TextInputType.multiline,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: '配对码',
                      hintText: '在这里粘贴原设备复制的配对码',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: '粘贴',
                        onPressed: busy
                            ? null
                            : () async {
                                final data = await Clipboard.getData(
                                  'text/plain',
                                );
                                final value = data?.text?.trim();
                                if (value == null || value.isEmpty) return;
                                controller.text = value;
                              },
                        icon: const Icon(Icons.content_paste_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonal(
                      onPressed: busy ? null : onJoin,
                      child: const Text('开始连接'),
                    ),
                  ),
                ],
              ),
            ),
          );
  }
}

class GuildJoinOption extends StatelessWidget {
  const GuildJoinOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonText,
    required this.enabled,
    required this.onTap,
    this.secondaryButtonText,
    this.onSecondaryTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonText;
  final String? secondaryButtonText;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 34, color: colors.primary),
            const SizedBox(height: 10),
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(subtitle, style: TextStyle(color: colors.onSurfaceVariant)),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                onPressed: enabled ? onTap : null,
                child: Text(buttonText),
              ),
            ),
            if (secondaryButtonText != null && onSecondaryTap != null) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: enabled ? onSecondaryTap : null,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(secondaryButtonText!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class GuildPairingResponse extends StatelessWidget {
  const GuildPairingResponse({required this.response, required this.onCopy, super.key});
  final String response;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(children: [
      const Text(
        '请让原设备扫描下面的回应二维码',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: QrImageView(
          data: response,
          size: 250,
          backgroundColor: Colors.white,
        ),
      ),
      const SizedBox(height: 14),
      Text(
        '如果不方便扫码，也可以复制回应码，在原设备「添加设备」页面粘贴确认。',
        textAlign: TextAlign.center,
        style: TextStyle(color: colors.onSurfaceVariant),
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: onCopy,
          icon: const Icon(Icons.copy_rounded),
          label: const Text('复制回应码'),
        ),
      ),
    ]);
  }
}

class GuildBackupJoinOption extends StatelessWidget {
  const GuildBackupJoinOption({
    required this.enabled, required this.onTap, super.key,
  });

  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GuildJoinOption(
    icon: Icons.upload_file_rounded,
    title: '导入完整数据包',
    subtitle: '适合原设备不在身边但已经保存过完整备份的情况。',
    buttonText: '选择数据包',
    enabled: enabled,
    onTap: onTap,
  );
}

class GuildPairingError extends StatelessWidget {
  const GuildPairingError({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(message, style: TextStyle(color: colors.onErrorContainer)),
    );
  }
}

Future<void> copyPairingResponse(
  BuildContext context,
  String? response, {
  required String message,
}) async {
  if (response == null) return;
  await Clipboard.setData(ClipboardData(text: response));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
  );
}

class GuildConnectionStatus extends StatelessWidget {
  const GuildConnectionStatus({
    required this.status, this.onStart, this.onStop, super.key,
  });

  final String status;
  final VoidCallback? onStart;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('连接状态：$status',
              style: Theme.of(context).textTheme.titleMedium),
            if (onStart != null || onStop != null) ...[
              const SizedBox(height: 12),
              if (onStart != null)
                FilledButton.tonal(
                  onPressed: onStart, child: const Text('开始连接'),
                ),
              if (onStop != null)
                OutlinedButton(
                  onPressed: onStop, child: const Text('停止连接'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
