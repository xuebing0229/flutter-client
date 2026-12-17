import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';
import '../../../core/user_error_message.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/account/account_transfer_service.dart';
import '../../../core/account/account_join_connection.dart';
import '../../../core/build/build_channel.dart';
import '../../../core/account/account_package_adoption.dart';
import '../../../core/account/qr_image_decoder.dart';
import '../../../core/portability/full_backup_bundle_service.dart';
import '../../../core/portability/data_portability_file_bridge.dart';
import '../../shared/presentation/layout_spacing.dart';
import 'scan_account_transfer_page.dart';
import 'account_pairing_widgets.dart';

class ExistingAccountJoinPage extends StatefulWidget {
  const ExistingAccountJoinPage({required this.onAdoptBackup, required this.connection, super.key});

  final Future<void> Function(ImportedBackupBundle backup) onAdoptBackup;
  final AccountJoinConnection connection;

  @override
  State<ExistingAccountJoinPage> createState() =>
      _ExistingAccountJoinPageState();
}

class _ExistingAccountJoinPageState extends State<ExistingAccountJoinPage> {
  static const DataPortabilityFileBridge _fileBridge =
      DataPortabilityFileBridge();

  final TextEditingController _pairingCodeController =
      TextEditingController();

  bool _busy = false;
  String? _error;
  bool _autoAttempted = false;
  AccountJoinConnection get _connection => widget.connection;
  bool get _joinBusy => _busy || _connection.busy || _connection.received != null;

  @override
  void initState() {
    super.initState();
    _connection.addListener(_onConnectionChanged);
    _scheduleAutoFinish();
  }

  void _onConnectionChanged() {
    if (!mounted) return;
    setState(() {});
    _scheduleAutoFinish();
  }

  void _scheduleAutoFinish() {
    if (_autoAttempted || _connection.received == null || _connection.busy) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true ||
          _autoAttempted || _connection.received == null || _connection.busy) return;
      _autoAttempted = true;
      unawaited(_finishConnection());
    });
  }

  Future<void> _scanJoin() async {
    if (_joinBusy) return;

    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const ScanAccountTransferPage(),
      ),
    );

    if (!mounted || raw == null) return;
    await _receiveFromAddDeviceCode(raw);
  }

  Future<void> _galleryJoin() async {
    if (_joinBusy) return;

    final controller = Platform.isAndroid
        ? MobileScannerController(
            autoStart: false,
            formats: const [BarcodeFormat.qrCode],
          )
        : null;
    String? temporaryPath;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      temporaryPath = await _fileBridge.pickQrImage();
      if (!mounted || temporaryPath == null) return;

      String? raw;
      if (Platform.isWindows) {
        raw = decodeQrImage(await File(temporaryPath).readAsBytes());
      } else {
        final capture = await controller!.analyzeImage(
          temporaryPath,
          formats: const [BarcodeFormat.qrCode],
        );

        for (final barcode in capture?.barcodes ?? const <Barcode>[]) {
          final value = barcode.rawValue?.trim();
          if (value != null && value.isNotEmpty) {
            raw = value;
            break;
          }
        }
      }

      if (raw == null || raw.trim().isEmpty) {
        throw const FormatException('所选图片中没有识别到二维码。');
      }

      if (mounted) setState(() => _busy = false);
      await _receiveFromAddDeviceCode(raw);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error));
    } catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error, action: '相册二维码识别失败'));
    } finally {
      await controller?.dispose();
      if (Platform.isAndroid && temporaryPath != null) {
        try {
          final file = File(temporaryPath);
          if (await file.exists()) await file.delete();
        } catch (_) {
          // Temporary cache cleanup failure does not affect joining.
        }
      }
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  Future<void> _codeJoin() async {
    if (_joinBusy) return;

    final raw = _pairingCodeController.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = '请先输入或粘贴配对码。');
      return;
    }
    await _receiveFromAddDeviceCode(raw);
  }

  Future<void> _receiveFromAddDeviceCode(String raw) async {
    try {
      final descriptor = AccountTransferDescriptor.decode(
        AddDeviceCode.accountTransferFrom(raw),
      );
      setState(() {
        _error = null;
        _autoAttempted = false;
      });
      unawaited(_connection.start((onDiagnostic) =>
          const SyncthingAccountTransferClient().start(
            descriptor, onDiagnostic: onDiagnostic,
          )));
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error));
    } catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error, action: '加入设备失败'));
    }
  }

  Future<void> _importPackage() async {
    if (_joinBusy) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    ImportedBackupBundle? imported;
    try {
      imported = await FullBackupBundleService(fileBridge: _fileBridge).pickAndReadBackup();
      if (!mounted || imported == null) return;
      await _adopt(imported);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = userErrorMessage(error, action: '读取数据包失败'));
    } finally {
      await imported?.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishConnection() async {
    if (!_connection.beginCommit()) return;
    var success = false;
    try {
      success = await _adopt(ImportedBackupBundle(
        backup: _connection.received!, includesBundledAssets: false,
      ));
    } finally {
      _connection.finishCommit(success: success);
    }
  }

  Future<bool> _adopt(ImportedBackupBundle imported) async {
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final backup = imported.backup;
      final account = validateAccountPackage(backup);

      final bootstrapOnly = backup.settings['bootstrapOnly'] == true;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => GuildAlertDialog(
          title: const Text('加入这个账号？'),
          content: Text(
            '账号：${account.accountName}\n\n'
            '${bootstrapOnly ? '账号信息已经接收完成。确认后先登录账号，排单、成品等工作数据会通过正式设备同步继续自动传入。' : '这份完整数据包会写入当前设备。'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('确认加入'),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return false;

      await widget.onAdoptBackup(imported);
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
      return true;
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error));
      return false;
    } catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error, action: '加入账号失败'));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _connection.removeListener(_onConnectionChanged);
    _pairingCodeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final connection = _connection;
    final response = connection.response;
    final status = connection.status;
    final progress = (status?.progress?['completion'] as num?)?.toDouble();
    final folderReady = status?.folderReady == true;

    return Scaffold(
      appBar: AppBar(title: const Text('加入已有账号')),
      body: ListView(
        padding: AppLayoutSpacing.pageScrollPadding(
          context,
          left: 18,
          top: 18,
          right: 18,
        ),
        children: [
          Text(
            '新设备第一次加入时，需要和原设备完成一次双向确认。'
            '先传账号信息用于登录，排单、成品等工作数据会在登录后通过正式同步通道继续传输。',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          GuildConnectionStatus(
            status: connection.stopping ? '正在停止'
                : connection.committing ? '正在加入账号'
                : connection.received != null ? '连接完成 · 等待确认加入'
                : connection.starting ? '正在准备连接'
                : folderReady ? '连接中 · 正在接收账号信息'
                : connection.active ? '连接中 · 等待原设备确认'
                : '未连接',
            onStop: !connection.stopping && !connection.committing &&
                (connection.active || connection.received != null)
                ? () => unawaited(connection.stop()) : null,
          ),
          const SizedBox(height: 14),
          if (connection.active && response != null) ...[
            Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    if (!folderReady) GuildPairingResponse(
                      response: response,
                      onCopy: () => copyPairingResponse(context, response,
                        message: '回应码已复制，请粘贴到原设备'),
                    ),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: folderReady && progress != null
                          ? progress.clamp(0.0, 100.0).toDouble() / 100 : null,
                    ),
                    const SizedBox(height: 10),
                    const Text('可以离开本页，连接将继续。'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (connection.received != null) ...[
            FilledButton(
              onPressed: connection.busy ? null : _finishConnection,
              child: const Text('确认加入'),
            ),
            const SizedBox(height: 14),
          ],
          if (!_joinBusy && (Platform.isAndroid || Platform.isWindows)) ...[
            GuildJoinOption(
              icon: Icons.qr_code_scanner_rounded,
              title: '二维码加入',
              subtitle: Platform.isAndroid
                  ? '原设备打开「账号与设备 → 添加设备」并开始连接。扫描后本机会显示回应二维码，再让原设备扫描一次即可确认。'
                  : '手机打开「账号与设备 → 添加设备」并开始连接，把二维码截图保存到电脑。选图后电脑会生成回应二维码或回应码供手机确认；不要求同一 Wi-Fi。',
              buttonText: Platform.isAndroid ? '相机扫码' : '选择二维码图片',
              secondaryButtonText: Platform.isAndroid ? '从相册选择二维码' : null,
              enabled: !_busy,
              onTap: Platform.isAndroid ? _scanJoin : _galleryJoin,
              onSecondaryTap: Platform.isAndroid ? _galleryJoin : null,
            ),
            const SizedBox(height: 14),
          ],
          if (!_joinBusy) ...[
            GuildPairingCodeCard(controller: _pairingCodeController, busy: _busy, onJoin: _codeJoin),
            const SizedBox(height: 14),
            GuildBackupJoinOption(enabled: !_busy, onTap: _importPackage),
          ],
          if (_error != null || connection.error != null) ...[
            const SizedBox(height: 16),
            GuildPairingError(message: _error ?? connection.error!),
          ],
          if (isBetaBuild && (connection.diagnostics != null || connection.response != null))
            OutlinedButton.icon(
              onPressed: () async {
                final report = await connection.captureDiagnosticReport();
                await Clipboard.setData(ClipboardData(text: report));
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('新设备同步诊断已复制')),
                );
              },
              icon: const Icon(Icons.bug_report_outlined),
              label: const Text('复制本次加入同步诊断'),
            ),
          if (_busy) ...[
            const SizedBox(height: 18),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }
}

