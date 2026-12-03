import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/core/account/account_models.dart';
import 'package:flutter_app/core/account/account_package_adoption.dart';
import 'package:flutter_app/core/portability/app_backup_data.dart';
import 'package:flutter_app/core/portability/backup_archive_validation.dart';
import 'package:flutter_app/core/portability/backup_restore_assets.dart';
import 'package:flutter_app/core/sync/workspace_restore_transaction.dart';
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

  test('asset and history rollback preserves previous state until commit', () async {
    const retained = 'desktop-pet/presets/keep/image.png';
    const stale = 'desktop-pet/presets/stale/image.png';
    const fresh = 'desktop-pet/presets/new/image.png';
    AppBackupData withAssets(List<String> paths, String history) => backup(
      settings: {
        'desktopPetBackup': {
          'schema': 1,
          'presets': [for (final path in paths) {'imageA': path}],
        },
        'screenshotImportHistory': [history],
        'screenshotPriceMemory': [{'key': 'shop', 'price': history == 'old' ? 100 : 180, 'updatedAt': 1}],
      },
    );
    final storage = <String, Uint8List>{
      retained: Uint8List.fromList([1]),
      stale: Uint8List.fromList([2]),
    };
    var history = <String>{'old'};
    var prices = <Map<String, dynamic>>[{'key': 'shop', 'price': 100.0, 'updatedAt': 1}];
    const petManifest = 'auxiliary/desktop-pet/manifest.json';
    final assets = await BackupRestoreAssets.prepare(
      backup: withAssets([retained, fresh], 'new'),
      previousBackup: withAssets([retained, stale], 'old'),
      includesAssets: true,
      assets: {
        retained: Uint8List.fromList([3]),
        fresh: Uint8List.fromList([4]),
      },
      readAsset: (path) async => storage[path],
      writeAsset: (path, bytes) async { storage[path] = bytes; },
      deleteAssets: (paths) async {
        for (final path in paths) {
          storage.remove(path);
        }
      },
      readHistory: () async => Set<String>.of(history),
      replaceHistory: (values) async { history = values.toSet(); },
      readPrices: () async => List.of(prices),
      replacePrices: (records) async { prices = records.toList(); },
    );
    await expectLater(runWorkspaceRestoreTransaction(
      applyWorkspace: assets.apply,
      commitSyncHistory: () async => throw StateError('commit failed'),
      rollbackWorkspace: assets.rollback,
    ), throwsStateError);
    expect(storage[retained], [1]);
    expect(storage[stale], [2]);
    expect(storage[fresh], isNull);
    expect(history, {'old'});
    expect(prices.single['price'], 100.0);
    expect(storage[petManifest], isNull);

    await assets.apply();
    expect(storage[stale], [2]);
    await assets.cleanup();
    expect(storage[retained], [3]);
    expect(storage[fresh], [4]);
    expect(storage[stale], isNull);
    expect(history, {'new'});
    expect(prices.single['price'], 180.0);
    expect(storage[petManifest], isNotNull);
  });

  test('restore errors retain format-specific native wording', () {
    expect(fullBackupRestoreErrorMessage(const FormatException('错误')),
      '备份文件无效：错误');
    expect(fullBackupRestoreErrorMessage(StateError('错误')),
      startsWith('导入失败：'));
  });
}
