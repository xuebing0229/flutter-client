import 'package:flutter/material.dart';
import 'package:flutter_app/core/features/app_feature_store.dart';
import 'package:flutter_app/core/theme/app_theme_store.dart';
import 'package:flutter_app/features/home/presentation/settings_common.dart';
import 'package:flutter_app/features/sync/presentation/sync_page_common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shared settings own the only backup entry and section order',
      (tester) async {
    final theme = AppThemeStore();
    final features = AppFeatureStore();
    addTearDown(theme.dispose);
    addTearDown(features.dispose);
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(
      home: GuildSettingsPageLayout(
        themeStore: theme,
        featureStore: features,
        backup: GuildSettingsDataCard(
          exportBusy: false,
          onExport: () {},
          onImport: () {},
        ),
        platformCards: const [Text('平台专属功能')],
        onShowNews: () {},
        about: GuildSettingsAboutCard(onOpen: () {}),
      ),
    ));
    expect(find.byType(GuildSettingsDataCard), findsOneWidget);
    final labels = ['外观', '数据与备份', '平台专属功能', '冒险者新见闻', '关于'];
    double previous = -1;
    for (final label in labels) {
      final top = tester.getTopLeft(find.text(label)).dy;
      expect(top, greaterThan(previous));
      previous = top;
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sync page shares controls, action and status without backup',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: GuildDeviceSyncPageLayout(
        controls: const SyncSectionCard(
          title: '同步控制',
          icon: Icons.sync_rounded,
          child: Text('控制'),
        ),
        action: SyncPrimaryAction(label: '同步', onPressed: () => calls++),
        status: const SyncSectionCard(
          title: '同步状态',
          icon: Icons.sync_alt_rounded,
          child: Text('状态'),
        ),
      ),
    ));
    expect(find.byType(GuildSettingsDataCard), findsNothing);
    expect(find.text('数据与备份'), findsNothing);
    expect(tester.getTopLeft(find.text('同步控制')).dy,
        lessThan(tester.getTopLeft(find.text('同步')).dy));
    expect(tester.getTopLeft(find.text('同步')).dy,
        lessThan(tester.getTopLeft(find.text('同步状态')).dy));
    await tester.tap(find.text('同步'));
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });
}
