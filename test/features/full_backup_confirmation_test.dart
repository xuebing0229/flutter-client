import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/core/account/account_models.dart';
import 'package:flutter_app/core/account/account_package_adoption.dart';
import 'package:flutter_app/core/portability/app_backup_data.dart';
import 'package:flutter_app/core/portability/backup_archive_validation.dart';
import 'package:flutter_app/features/home/presentation/full_backup_confirmation.dart';

AppBackupData backup({Map<String, dynamic> settings = const {}}) {
  final now = DateTime.utc(2026, 12, 1);
  return AppBackupData(
    exportedAt: now,
    orders: const [],
    products: const [],
    nodePresets: const [],
    syncRecords: const [],
    accountSyncState: AccountSyncState(
      accountId: 'account-a',
      accountName: 'test',
      password: 'test',
      accountNameUpdatedAt: now,
      passwordUpdatedAt: now,
      devices: const {},
      revocations: const {},
    ),
    settings: settings,
  );
}

void main() {
  test('active local account with readable workspace cannot be rejoined', () async {
    await expectLater(ensureAccountPackageCanAdopt(
      hasActiveLocalAccount: true,
      hasReadableWorkspace: () async => true,
    ), throwsFormatException);
  });

  test('missing or damaged workspace is recoverable', () async {
    await ensureAccountPackageCanAdopt(
      hasActiveLocalAccount: true,
      hasReadableWorkspace: () async => false,
    );
    await ensureAccountPackageCanAdopt(
      hasActiveLocalAccount: true,
      hasReadableWorkspace: () async => throw const FormatException('damaged'),
    );
    await ensureAccountPackageCanAdopt(
      hasActiveLocalAccount: false,
      hasReadableWorkspace: () async => throw StateError('must not read'),
    );
  });

  test('account package uses the native full-history validation', () {
    expect(validateAccountPackage(backup()).accountId, 'account-a');
    final source = backup();
    final incomplete = AppBackupData(
      exportedAt: source.exportedAt,
      orders: const [], products: const [], nodePresets: const [],
      accountSyncState: source.accountSyncState,
    );
    expect(() => validateAccountPackage(incomplete), throwsFormatException);
  });

  testWidgets('wrong account and invalid metadata never open confirmation',
      (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (value) {
      context = value;
      return const Scaffold();
    })));
    await expectLater(
      confirmValidatedFullBackupRestore(context,
        backup: backup(), currentAccountId: 'account-b', includesAssets: true),
      throwsFormatException,
    );
    await expectLater(
      confirmValidatedFullBackupRestore(context,
        backup: backup(settings: {'screenshotImportHistory': [42]}),
        currentAccountId: 'account-a', includesAssets: true),
      throwsFormatException,
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('valid backup uses the existing confirmation and respects cancel',
      (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (value) {
      context = value;
      return const Scaffold();
    })));
    final result = confirmValidatedFullBackupRestore(context,
      backup: backup(), currentAccountId: 'account-a', includesAssets: true);
    await tester.pumpAndSettle();
    expect(find.text('导入完整备份？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
  });

  test('desktop pet archive must contain every manifest asset', () {
    const path = 'desktop-pet/presets/test/image.png';
    final snapshot = backup(settings: {
      'desktopPetBackup': {
        'schema': 1,
        'presets': [{'imageA': path}],
      },
    });
    expect(() => validateBackupDesktopPetAssets(
      backup: snapshot, archivedFilePaths: const {},
    ), throwsFormatException);
    expect(validateBackupDesktopPetAssets(
      backup: snapshot, archivedFilePaths: const {path},
    ), {path});
  });

  test('restore errors retain format-specific native wording', () {
    expect(fullBackupRestoreErrorMessage(const FormatException('错误')),
      '备份文件无效：错误');
    expect(fullBackupRestoreErrorMessage(StateError('错误')),
      startsWith('导入失败：'));
  });
}
