import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_app/core/portability/app_backup_data.dart';
import 'package:flutter_app/core/portability/full_backup_logic.dart';
import 'package:flutter_app/features/focus/presentation/focus_recovery_dialog.dart';
import 'package:flutter_app/features/focus/state/focus_store.dart';
import 'package:flutter_app/features/home/presentation/full_backup_confirmation.dart';
import 'package:flutter_app/features/home/presentation/workspace_shell.dart';
import 'package:flutter_app/features/imports/data/screenshot_import_history_common.dart';
import 'package:flutter_app/features/orders/data/reference_image_store_common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared startup policy distinguishes new, legacy and joining workspaces', () async {
    AppBackupData backup(Map<String, dynamic> settings) => AppBackupData(
      exportedAt: DateTime(2026), orders: const [], products: const [],
      nodePresets: const [], settings: settings,
    );
    final fresh = WorkspaceStartupPlan(null);
    final legacy = WorkspaceStartupPlan(backup({}));
    final existing = WorkspaceStartupPlan(backup({'themeMode': 'dark'}));
    final joining = WorkspaceStartupPlan(backup({
      'bootstrapOnly': true, 'themeMode': 'dark',
    }));
    expect(fresh.seedLocalSettings, isTrue);
    expect(legacy.seedLocalWorkspace, isTrue);
    expect(legacy.seedLocalSettings, isFalse);
    expect(existing.seedLocalSettings, isTrue);
    expect(joining.seedLocalWorkspace, isFalse);
    expect(joining.seedLocalSettings, isFalse);

    final events = <String>[];
    await joining.resetSettingsIfNeeded(
      resetTheme: () async { events.add('theme'); },
      resetFeatures: () async { events.add('features'); },
    );
    await joining.initializeSync(({
      required bool seedLocalWorkspace,
      required bool seedLocalSettings,
    }) async {
      events.add('$seedLocalWorkspace/$seedLocalSettings');
    });
    expect(events, ['theme', 'features', 'false/false']);
  });

  test('native metadata and OCR prices have shared validation', () {
    final metadata = ReferenceImageRules.createMetadata(
      orderId: 'test-order',
      name: 'example.PNG',
      sizeBytes: 42,
      random: Random(1),
    );
    expect(metadata.fileName, 'example.PNG');
    expect(metadata.sizeBytes, 42);
    expect(metadata.relativePath, endsWith('.png'));
    expect(ReferenceImageRules.validateReferencePath(metadata.relativePath).length, 4);
    expect(() => ReferenceImageRules.createMetadata(
      orderId: 'test-order', name: 'bad.exe', sizeBytes: 42, random: Random(1),
    ), throwsFormatException);
    expect(validScreenshotPrices({' title ': 23, '': 4, 'bad': -1, 'nan': double.nan}),
        {'title': 23.0});
  });

  testWidgets('failed local data provides return without edit controls', (tester) async {
    var returned = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => buildLocalDataFailure(context,
          onReturnToAccounts: () => returned = true),
    ))));
    expect(find.text('本地工作数据读取失败'), findsOneWidget);
    await tester.tap(find.text('返回账号选择'));
    expect(returned, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recovery reuses native continue and end actions', (tester) async {
    final store = FocusStore();
    addTearDown(store.dispose);
    final session = store.start();
    final cutoff = session.startedAt.add(const Duration(minutes: 3));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showFocusRecoveryDialog(context, focusStore: store,
          sessionId: session.id, cutoff: cutoff),
        child: const Text('恢复'),
      ),
    ))));
    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('按离开时间结束'));
    await tester.pumpAndSettle();
    expect(store.activeSession, isNull);
    expect(store.sessions.single.endedAt, cutoff);
    expect(tester.takeException(), isNull);
  });

  testWidgets('backup confirmation cancellation returns false', (tester) async {
    final backup = AppBackupData(
      exportedAt: DateTime.utc(2026, 12, 1),
      orders: const [], products: const [], nodePresets: const [],
    );
    bool? result;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          result = await confirmFullBackupRestore(context,
              backup: backup, includesAssets: true);
        },
        child: const Text('导入'),
      ),
    ))));
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(fullBackupFileName(DateTime(2026, 12, 1, 12, 5)),
        'artist-queue-backup-20261201-1205.zip');
    expect(tester.takeException(), isNull);
  });
}
