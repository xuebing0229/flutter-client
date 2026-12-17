import 'package:flutter/material.dart';
import '../../../core/user_error_message.dart';

import '../../../core/account/account_store.dart';
import '../../../core/portability/full_backup_bundle_service.dart';
import 'account_common_views.dart';
import 'existing_account_join_page.dart';

class RevokedDevicePage extends StatelessWidget {
  const RevokedDevicePage({
    required this.store,
    required this.onAdoptBackup,
    required this.onRemoveLocalAccount,
    required this.onAcknowledgeRevocation,
    super.key,
  });

  final AccountStore store;
  final Future<void> Function(ImportedBackupBundle backup) onAdoptBackup;
  final Future<void> Function(String accountId) onRemoveLocalAccount;
  final Future<void> Function() onAcknowledgeRevocation;

  @override
  Widget build(BuildContext context) {
    return RevokedAccountView(
      onRejoin: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ExistingAccountJoinPage(
            onAdoptBackup: onAdoptBackup,
            connection: store.joinConnection,
          ),
        ),
      ),
      onChooseOther: store.returnToAccountChooser,
      onRetryAcknowledgement: () => _retryAcknowledgement(context),
      onRemove: () => _removeLocalAccount(context),
    );
  }

  Future<void> _retryAcknowledgement(BuildContext context) async {
    try {
      await onAcknowledgeRevocation();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('解绑确认已重新写入同步目录。')),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(userErrorMessage(error, action: '解绑确认写入失败'))),
      );
    }
  }

  Future<void> _removeLocalAccount(BuildContext context) async {
    final accountId = store.accountId;
    if (accountId == null) return;

    await removeLocalAccountWithConfirmation(
      context,
      title: '从本机移除这个账号？',
      message: '会删除这台设备保存的账号记录、工作数据和同步目录，'
          '不会删除其他设备上的账号或数据。之后可以重新从其他设备加入。',
      remove: () => onRemoveLocalAccount(accountId),
    );
  }
}
