import 'package:flutter/material.dart';

import '../../../core/account/account_transfer_service.dart';
import '../../shared/presentation/guild_qr_scan_page.dart';

class ScanAccountTransferPage extends StatelessWidget {
  const ScanAccountTransferPage({super.key});

  @override
  Widget build(BuildContext context) => GuildQrScanPage(
    title: '扫码加入账号',
    heading: '扫描原设备「添加设备」页面上的二维码',
    description: '两台设备保持联网即可，无需连接同一 Wi-Fi。'
        '扫描后本机会生成回应二维码，需要再让原设备确认一次。',
    validate: (raw) {
      final transfer = AddDeviceCode.accountTransferFrom(raw);
      AccountTransferDescriptor.decode(transfer);
    },
  );
}
