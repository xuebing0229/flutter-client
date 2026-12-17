import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';
import '../../../core/user_error_message.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/account/account_transfer_service.dart';
import '../../../core/account/account_package_adoption.dart';
import '../../../core/account/qr_image_decoder.dart';
import '../../../core/portability/app_backup_data.dart';
import '../../../core/portability/full_backup_bundle_service.dart';
import '../../../core/portability/data_portability_file_bridge.dart';
import '../../shared/presentation/layout_spacing.dart';
import 'scan_account_transfer_page.dart';
import 'account_pairing_widgets.dart';

class ExistingAccountJoinPage extends StatefulWidget {
  const ExistingAccountJoinPage({required this.onAdoptBackup, super.key});

  final Future<void> Function(ImportedBackupBundle backup) onAdoptBackup;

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

  Future<void> _scanJoin() async {
    if (_busy) return;

    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const ScanAccountTransferPage(),
      ),
    );

    if (!mounted || raw == null) return;
    await _receiveFromAddDeviceCode(raw);
  }

  Future<void> _galleryJoin() async {
    if (_busy) return;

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
    if (_busy) return;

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
      final source = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          builder: (_) => _ReceiveAccountTransferPage(
            descriptor: descriptor,
          ),
        ),
      );
      if (!mounted || source == null) return;
      await _adopt(ImportedBackupBundle(backup: AppBackupData.decode(source), includesBundledAssets: false));
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error));
    } catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error, action: '加入设备失败'));
    }
  }

  Future<void> _importPackage() async {
    if (_busy) return;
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

  Future<void> _adopt(ImportedBackupBundle imported) async {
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

      if (confirmed != true || !mounted) return;

      await widget.onAdoptBackup(imported);
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error));
    } catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error, action: '加入账号失败'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _pairingCodeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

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
          if (Platform.isAndroid || Platform.isWindows) ...[
            GuildJoinOption(
              icon: Icons.qr_code_scanner_rounded,
              title: '二维码加入',
              subtitle: Platform.isAndroid
                  ? '原设备打开「账号与设备 → 添加设备」并保持页面打开。扫描后本机会显示回应二维码，再让原设备扫描一次即可确认。'
                  : '手机打开「账号与设备 → 添加设备」并保持页面打开，把二维码截图保存到电脑。选图后电脑会生成回应二维码或回应码供手机确认；不要求同一 Wi-Fi。',
              buttonText: Platform.isAndroid ? '相机扫码' : '选择二维码图片',
              secondaryButtonText: Platform.isAndroid ? '从相册选择二维码' : null,
              enabled: !_busy,
              onTap: Platform.isAndroid ? _scanJoin : _galleryJoin,
              onSecondaryTap: Platform.isAndroid ? _galleryJoin : null,
            ),
            const SizedBox(height: 14),
          ],
          GuildPairingCodeCard(controller: _pairingCodeController, busy: _busy, onJoin: _codeJoin),
          const SizedBox(height: 14),
          GuildBackupJoinOption(
            enabled: !_busy,
            onTap: _importPackage,
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            GuildPairingError(message: _error!),
          ],
          if (_busy) ...[
            const SizedBox(height: 18),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }
}

class _ReceiveAccountTransferPage extends StatefulWidget {
  const _ReceiveAccountTransferPage({required this.descriptor});

  final AccountTransferDescriptor descriptor;

  @override
  State<_ReceiveAccountTransferPage> createState() =>
      _ReceiveAccountTransferPageState();
}

class _ReceiveAccountTransferPageState
    extends State<_ReceiveAccountTransferPage> {
  static const SyncthingAccountTransferClient _client =
      SyncthingAccountTransferClient();

  SyncthingAccountTransferClientSession? _session;
  AccountTransferStatus? _transferStatus;
  String? _startupDiagnostics;
  String? _error;
  bool _finished = false;
  bool _folderReadyOnce = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    SyncthingAccountTransferClientSession? session;
    try {
      session = await _client.start(widget.descriptor,
        onDiagnostic: (report) {
          _startupDiagnostics = report;
        },
      );
      if (!mounted) {
        await session.close();
        return;
      }
      setState(() => _session = session);

      final source = await session.receive(
        onStatus: (status) {
          if (!mounted || !identical(_session, session)) return;
          setState(() {
            _transferStatus = status;
            if (status.folderReady) {
              _folderReadyOnce = true;
            }
          });
        },
      );
      var adoptedSource = source;
      final provisionalAppDeviceId =
          session.response.receiverAppDeviceId?.trim();
      if (provisionalAppDeviceId != null &&
          provisionalAppDeviceId.length >= 16) {
        final backup = AppBackupData.decode(source);
        adoptedSource = AppBackupData(
          exportedAt: backup.exportedAt,
          orders: backup.orders,
          products: backup.products,
          nodePresets: backup.nodePresets,
          focusSessions: backup.focusSessions,
          accountSyncState: backup.accountSyncState,
          syncRecords: backup.syncRecords,
          settings: <String, dynamic>{
            ...backup.settings,
            'joinDeviceId': provisionalAppDeviceId,
            if (!session.response.relayOnly)
              'joinTransportId': session.response.receiverDeviceId,
          },
        ).encode(pretty: false);
      }

      _finished = true;
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await session.close();

      if (!mounted) return;
      Navigator.of(context).pop(adoptedSource);
    } on FormatException catch (error) {
      _startupDiagnostics = '${_startupDiagnostics ?? '冒险者公会设备加入诊断'}\nclient.error: $error';
      await session?.close();
      if (mounted) setState(() => _error = userErrorMessage(error));
    } catch (error) {
      _startupDiagnostics = '${_startupDiagnostics ?? '冒险者公会设备加入诊断'}\nclient.error: $error';
      await session?.close();
      if (mounted) setState(() => _error = userErrorMessage(error,
        action: '设备确认失败', fallback: '设备加入初始化失败，请复制同步诊断。'));
    }
  }

  Future<void> _copyResponse() => copyPairingResponse(
    context,
    _session?.response.encode(),
    message: '回应码已复制，请粘贴到原设备',
  );

  Future<void> _copyDiagnostics() async {
    final session = _session;
    if (session == null && _startupDiagnostics == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('同步诊断还没准备好'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final report = [
      if (session != null) await session.captureDiagnosticReport(),
      if (_startupDiagnostics != null) _startupDiagnostics!,
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: report));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('新设备同步诊断已复制'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  void dispose() {
    if (!_finished) {
      unawaited(_session?.close());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final response = _session?.response.encode();
    final transferStatus = _transferStatus;
    final progress = transferStatus?.progress;
    final sourceConnected = transferStatus?.sourceConnected == true;
    final folderReady = transferStatus?.folderReady == true;
    final peerConfirmed = _folderReadyOnce || folderReady;
    final remoteFolderState = transferStatus?.remoteFolderState;
    final folderState = transferStatus?.folderState;
    final completion = ((progress?['completion'] as num?)?.toDouble() ?? 0)
        .clamp(0, 100)
        .toDouble();
    final progressBytes = (progress?['globalBytes'] as num?)?.toInt() ?? 0;
    final progressItems = (progress?['globalItems'] as num?)?.toInt() ?? 0;
    final hasMeasuredProgress = progress != null &&
        (progressBytes > 0 || progressItems > 0);

    return Scaffold(
      appBar: AppBar(title: const Text('确认新设备')),
      body: ListView(
        padding: AppLayoutSpacing.pageScrollPadding(
          context,
          left: 18,
          top: 18,
          right: 18,
        ),
        children: [
          Text(
            '第一步已经完成。现在请保持本页打开，同时让原设备继续停留在「添加设备」页面。',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  if (_error != null) ...[
                    Icon(
                      Icons.error_outline_rounded,
                      size: 42,
                      color: colors.error,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.error),
                    ),
                  ] else if (response == null) ...[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(
                      Platform.isWindows
                          ? '正在准备设备连接并生成回应码……首次使用可能需要一点时间。'
                          : '正在准备本机回应码……',
                      textAlign: TextAlign.center,
                    ),
                  ] else ...[
                    if (!peerConfirmed) ...[
                      GuildPairingResponse(response: response, onCopy: _copyResponse),
                    ] else ...[
                      Icon(
                        folderReady
                            ? Icons.check_circle_rounded
                            : Icons.sync_rounded,
                        size: 46,
                        color: folderReady
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        folderReady
                            ? '账号连接已就绪'
                            : sourceConnected
                                ? '已连接原设备，正在确认账号信息'
                                : '原设备已确认，正在建立同步连接',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 16),
                    LinearProgressIndicator(
                      value: hasMeasuredProgress ? completion / 100 : null,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _session?.response.relayOnly == true
                          ? '正在使用备用连接，等待原设备确认……'
                          : folderReady && hasMeasuredProgress
                          ? '账号连接已就绪 · 正在接收账号信息 ${completion >= 99.95 ? '100' : completion.toStringAsFixed(1)}%'
                          : folderReady
                              ? '连接已经确认，正在等待账号数据到达……'
                              : sourceConnected
                                  ? remoteFolderState == 'notSharing'
                                      ? '设备已经连接，但账号数据还没开始传输，正在自动恢复……'
                                      : remoteFolderState == 'paused'
                                          ? '设备连接暂时停住，正在等待恢复……'
                                          : '设备已经连接，正在完成账号连接……'
                                  : peerConfirmed
                                      ? '账号连接已确认，正在恢复数据同步……'
                                      : folderState == 'scanning'
                                          ? '正在连接原设备……'
                                          : '等待原设备确认并建立连接……',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _session == null && _startupDiagnostics == null ? null : _copyDiagnostics,
            icon: const Icon(Icons.bug_report_outlined),
            label: const Text('复制本次加入同步诊断'),
          ),
        ],
      ),
    );
  }
}

