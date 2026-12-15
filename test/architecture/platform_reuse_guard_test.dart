import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String source(String path) => File(path).readAsStringSync();

void main() {
  group('platform reuse architecture', () {
    test('theme and feature stores keep behavior in shared cores', () {
      expect(
        source('lib/core/theme/app_theme_store_native.dart'),
        contains('extends AppThemeStoreCore'),
      );
      expect(
        source('lib/core/theme/app_theme_store_web.dart'),
        contains('extends AppThemeStoreCore'),
      );
      expect(
        source('lib/core/features/app_feature_store_native.dart'),
        contains('extends AppFeatureStoreCore'),
      );
      expect(
        source('lib/core/features/app_feature_store_web.dart'),
        contains('extends AppFeatureStoreCore'),
      );
    });

    test('theme color UI is one shared page', () {
      expect(
        source('lib/features/home/presentation/theme_color_page_native.dart'),
        contains('SharedThemeColorPage'),
      );
      expect(
        source('lib/features/home/presentation/theme_color_page_web.dart'),
        contains('SharedThemeColorPage'),
      );
    });

    test('sync coordinators share workspace and local record engines', () {
      for (final path in <String>[
        'lib/core/sync/sync_coordinator.dart',
        'lib/core/sync/sync_coordinator_web.dart',
      ]) {
        final text = source(path);
        expect(text, contains('SyncWorkspaceEngine'));
        expect(text, contains('SyncOperationQueue()'));
        expect(text, contains('SyncRecordMaintenance('));
        expect(text, contains('.seedWorkspace('));
        expect(text, contains('.prepareForApply('));
        expect(text, contains('.persistFocusNormalization('));
        expect(text, contains('_operationQueue.enqueue('));
        expect(text, isNot(contains('final completer = Completer<T>();')));
        expect(text, contains('flushLocalSyncKind('));
        expect(text, isNot(contains('buildLocalSyncRecordChange(')));
      }
    });

    test('account package adoption shares native validation and overwrite guard', () {
      for (final path in [
        'lib/app/app.dart',
        'lib/app/app_web.dart',
        'lib/features/account/presentation/web_existing_account_join_page.dart',
      ]) {
        final host = source(path);
        expect(host, contains('validateAccountPackage('));
        expect(host, contains('ensureAccountPackageCanAdopt('));
      }
      for (final path in [
        'lib/core/account/account_store.dart',
        'lib/core/account/web_account_store.dart',
      ]) {
        expect(source(path), contains('extends AccountSessionController'));
        expect(source(path), isNot(contains('bool hasActiveLocalAccount(')));
      }
    });

    test('account stores share activation and session behavior', () {
      for (final path in <String>[
        'lib/core/account/account_store.dart',
        'lib/core/account/web_account_store.dart',
      ]) {
        final text = source(path);
        expect(text, contains('verifyAndRedeemAccountActivation('));
        expect(text, contains('completeLocalAccountActivation('));
        expect(text, contains('recoverOrCreateActivationClaim('));
        expect(text, contains('mergeSelectedAccountState('));
        expect(text, contains('recordDeviceActivity('));
        expect(text, contains('extends AccountSessionController'));
        expect(text, isNot(contains('_sessionController()')));
        expect(text, contains('accountStatusForRecord'));
      }

      final sharedSession =
          source('lib/core/account/account_session_controller.dart');
      expect(sharedSession, isNot(contains('mixin AccountSessionActions')));
      expect(sharedSession, contains('accountCredentialsMatch'));
      expect(sharedSession, contains('isActiveLocalAccount('));
      expect(sharedSession, contains('extends ChangeNotifier'));
      expect(sharedSession, contains('accountStatusForRecord'));

      expect(
        source('lib/core/account/web_account_store.dart'),
        isNot(contains('_constantTimeEquals')),
      );
    });

    test('workspace pages and settings are constructed from shared code', () {
      final native = source('lib/features/home/presentation/home_page.dart');
      final web = source('lib/app/app_web.dart');
      for (final token in <String>[
        'buildWorkspaceMainPage',
        'buildWorkspaceCommonToolPage',
        'WorkspaceSettingsCodec',
        'createWorkspacePublicPeerSyncService',
        'workspaceTabSpecs',
      ]) {
        expect(native, contains(token));
        expect(web, contains(token));
      }
    });

    test('settings, sync, avatar and feedback use shared implementations', () {
      final web = source('lib/app/app_web.dart');
      final nativeSettings = source('lib/features/home/presentation/settings_page.dart');
      final nativeSync = source('lib/features/sync/presentation/device_sync_page.dart');
      final nativeAccount = source('lib/features/account/presentation/account_page.dart');
      expect(web, contains('GuildSettingsPageLayout('));
      expect(nativeSettings, contains('GuildSettingsPageLayout('));
      expect(web, contains('GuildDeviceSyncPageLayout('));
      expect(nativeSync, contains('GuildDeviceSyncPageLayout('));
      expect(web.substring(web.indexOf('class _WebDataPage')), isNot(contains('GuildSettingsDataCard(')));
      expect(web, contains('GuildAccountPage('));
      expect(nativeAccount, contains('GuildAccountPage('));
      expect(source('lib/features/account/presentation/guild_account_page.dart'),
          contains('editAccountAvatar('));
      expect(web, contains('const FeedbackPage()'));
      expect(web, contains('AbstractModeSession('));
      expect(source('lib/features/home/presentation/home_page.dart'),
          contains('AbstractModeSession('));
      expect(web, contains('showPendingAdventurerNews('));
      expect(source('lib/features/home/presentation/home_page.dart'),
          contains('showPendingAdventurerNews('));
    });

    test('workspaces share data protection, recovery, backup and conflicts', () {
      final web = source('lib/app/app_web.dart');
      final native = source('lib/features/home/presentation/home_page.dart');
      for (final token in ['buildLocalDataFailure(', 'showFocusRecoveryDialog(', 'WorkspaceStartupPlan(', 'restoreWorkspaceStartupData(', 'startupPlan.initializeSync(']) {
        expect(web, contains(token));
        expect(native, contains(token));
      }
      expect(web, contains('if (!_ready || !_localDataHealthy) return;'));
      final nativeSettings = source('lib/features/home/presentation/settings_page.dart');
      for (final host in [web, nativeSettings]) {
        expect(host, contains('confirmValidatedFullBackupRestore('));
        expect(host, contains('fullBackupRestoreErrorMessage('));
      }
      final confirmation = source('lib/features/home/presentation/full_backup_confirmation.dart');
      expect(confirmation, contains('validateBackupForCurrentAccount('));
      expect(confirmation, contains('PortableSyncWorkspaceValidator.validateBackup('));
      expect(confirmation, contains('parseScreenshotImportHistory('));
      expect(confirmation, contains('confirmFullBackupRestore('));
      expect(source('lib/core/sync/portable_sync_workspace_validator.dart'),
          contains('decodePortableSyncRecords('));
      expect(source('lib/core/sync/sync_record_store.dart'),
          contains('decodePortableSyncRecords('));

      expect(web, contains('SyncConflictSection('));
      expect(source('lib/features/sync/presentation/device_sync_page.dart'),
          contains('SyncConflictSection('));
      for (final platform in ['native', 'web']) {
        expect(source('lib/features/orders/data/order_reference_image_store_$platform.dart'),
            contains('ReferenceImageRules.createMetadata('));
        final referenceStore = source(
          'lib/features/orders/data/order_reference_image_store_$platform.dart',
        );
        expect(referenceStore, contains('importReferenceImageBatch<'));
        expect(referenceStore, contains('deleteReferenceAssetBatch('));
        expect(source('lib/features/imports/data/screenshot_import_history_$platform.dart'),
            contains('validScreenshotPrices('));
      }
    });

    test('restore transaction, public peer lifecycle, pairing and sync controls are shared', () {
      final web = source('lib/app/app_web.dart');
      final native = source('lib/features/home/presentation/home_page.dart');
      expect(web, contains('WorkspacePeerSyncSession()'));
      expect(web, contains('onViewsChanged: _setCollectionViews'));
      expect(native, contains('onViewsChanged: _setCollectionViews'));
      expect(native, contains('goToWorkspaceGuideDestination('));
      expect(web, contains('goToWorkspaceGuideDestination('));
      for (final host in [native, web]) {
        expect(host, contains('createFirstWorkspaceGuideOrder('));
        expect(host, isNot(contains('findNewGuideOrderId(')));
      }
      expect(
        source('lib/features/home/presentation/quick_start_guide_helpers.dart'),
        contains('onCreated: (id) => createdId = id,'),
      );
      for (final token in ['buildGuildWorkspaceTabs(', 'buildGuildWorkspaceTabStack(', 'GuildWorkspaceMenus(', 'buildGuildWorkspaceAddAction(']) {
        expect(web, contains(token));
        expect(native, contains(token));
      }
      expect(native, contains('WorkspacePeerSyncSession()'));
      for (final path in [
        'lib/core/sync/sync_coordinator.dart',
        'lib/core/sync/sync_coordinator_web.dart',
      ]) {
        expect(source(path), contains('await runWorkspaceRestoreTransaction('));
      }
      for (final path in [
        'lib/features/account/presentation/existing_account_join_page.dart',
        'lib/features/account/presentation/web_existing_account_join_page.dart',
      ]) {
        expect(source(path), contains('GuildPairingCodeCard('));
        expect(source(path), contains('GuildPairingResponse('));
        expect(source(path), isNot(contains('QrImageView(')));
      }
      expect(source('lib/core/account/account_transfer_service.dart'),
          contains('AccountTransferRelayReceiver('));
      expect(source('lib/core/account/web_account_transfer_client.dart'),
          contains('AccountTransferRelayReceiver('));
      expect(web, contains('GuildSyncAutoControl('));
      expect(source('lib/features/sync/presentation/device_sync_page.dart'),
          contains('GuildSyncAutoControl('));
    });

    test('reference image UI has no platform copy', () {
      expect(
        source(
          'lib/features/orders/presentation/'
          'order_reference_image_widgets_native.dart',
        ).trim(),
        "export 'order_reference_image_widgets_common.dart';",
      );
      expect(
        source(
          'lib/features/orders/presentation/'
          'order_reference_image_widgets_web.dart',
        ).trim(),
        "export 'order_reference_image_widgets_common.dart';",
      );
    });

    test('web app consumes platform facades instead of concrete web stores', () {
      final web = source('lib/app/app_web.dart');
      expect(
        web,
        isNot(contains("order_reference_image_store_web.dart")),
      );
      expect(
        web,
        contains("order_reference_image_store.dart"),
      );
    });

    test('all four order and product forms share native commission and reference image workflows', () {
      for (final path in [
        'lib/features/orders/presentation/add_order_page.dart',
        'lib/features/orders/presentation/order_detail_page.dart',
        'lib/features/products/presentation/add_product_page.dart',
        'lib/features/products/presentation/product_detail_page.dart',
      ]) {
        final form = source(path);
        expect(form, contains('with CommissionDraftFields<'));
        expect(form, contains('buildCommissionFields('));
        expect(form, contains('readCommissionPrice('));
        expect(form, contains('ReferenceImageDraft<'));
        expect(form, contains('buildDraftPricingSelector()'));
        if (path.contains('/orders/')) {
          expect(form, contains('OrderDraftFields<'));
          expect(form, contains('...buildOrderDraftFields('));
          expect(
            source('lib/features/orders/presentation/order_draft_fields.dart'),
            contains('buildDraftReferenceImagesSection()'),
          );
        } else {
          expect(form, contains('buildDraftReferenceImagesSection()'));
        }
        expect(form, isNot(contains('pickDraftReferenceImages(')));
        expect(form, isNot(contains('PricingPresetSelector(')));
        expect(form, isNot(contains('CommissionSettingsEditor(')));
        expect(form, isNot(contains('double.tryParse(_priceController.text.trim())')));
      }
    });

    test('all account removal routes share the native confirmation and session workflow', () {
      for (final path in [
        'lib/features/account/presentation/account_entry_page.dart',
        'lib/features/account/presentation/local_login_page.dart',
        'lib/features/account/presentation/revoked_device_page.dart',
        'lib/app/app_web.dart',
      ]) {
        expect(source(path), contains('removeLocalAccountWithConfirmation('));
      }
      for (final path in [
        'lib/core/account/account_store.dart',
        'lib/core/account/web_account_store.dart',
      ]) {
        expect(source(path), contains('removeAccountRecord('));
      }
      expect(source('lib/app/app_web.dart'),
          isNot(contains('await store.selectLocalAccount(account.accountId);')));
    });

    test('platform adapters keep reusable helpers shared', () {
      for (final path in <String>[
        'lib/features/imports/data/screenshot_ocr_service_native.dart',
        'lib/features/imports/data/screenshot_ocr_service_web.dart',
      ]) {
        expect(source(path), contains('parseScreenshotOcrPayload'));
      }

      for (final path in <String>[
        'lib/core/theme/theme_palette_transfer_service_native.dart',
        'lib/core/theme/theme_palette_transfer_service_web.dart',
      ]) {
        expect(source(path), contains('extends ThemePaletteTransferServiceBase'));
        expect(source(path), contains('readPreset('));
      }
      final themeTransfer = source(
        'lib/core/theme/theme_palette_transfer_service_common.dart',
      );
      expect(themeTransfer, contains('codec.encodeShareCode('));
      expect(themeTransfer, contains('codec.encodeFile('));
      expect(themeTransfer, contains('validateThemePresetFileName('));

      for (final path in [
        'lib/features/shared/data/receipt_style_image_bridge_native.dart',
        'lib/features/shared/data/receipt_style_image_bridge_web.dart',
      ]) {
        expect(source(path), contains('PngImageExporter().export('));
      }
      expect(
        source('lib/features/home/presentation/theme_share_image_exporter.dart'),
        contains('typedef ThemeShareImageExporter = PngImageExporter;'),
      );
      for (final path in [
        'lib/core/portability/png_image_exporter_native.dart',
        'lib/core/portability/png_image_exporter_web.dart',
      ]) {
        expect(source(path), contains('class PngImageExporter'));

      }

      for (final path in <String>[
        'lib/features/imports/data/screenshot_import_history_native.dart',
        'lib/features/imports/data/screenshot_import_history_web.dart',
      ]) {
        expect(source(path), contains('hashScreenshotBytes'));
      }

      for (final path in <String>[
        'lib/features/shared/data/receipt_style_image_bridge_native.dart',
        'lib/features/shared/data/receipt_style_image_bridge_web.dart',
      ]) {
        expect(source(path), contains('PickedReceiptStyleImage'));
      }
    });

    test('PWA install state does not pretend a launcher shortcut exists', () {
      final bridge = source('web/pwa_platform_bridge.js');
      final webApp = source('lib/app/app_web.dart');

      expect(bridge, contains('isStandalonePwa()'));
      expect(bridge, contains('getInstalledRelatedApps'));
      expect(bridge, contains("window.addEventListener('appinstalled'"));
      expect(
        bridge,
        contains('userChoice only confirms the user\'s choice'),
      );
      expect(
        webApp,
        isNot(contains('冒险者公会已经作为应用添加到桌面。')),
      );
      expect(webApp, contains('webPwaInstalledState'));
      expect(webApp, contains('网页版应用已安装'));
      expect(webApp, contains('网页不能直接申请系统的“创建桌面快捷方式”权限'));
    });

    test('PWA startup migrates old workers before Flutter loads', () {
      final index = source('web/index.html');
      final bootstrap = source('web/flutter_bootstrap.js');
      final worker = source('web/pwa_service_worker.js');
      final finalizer = source('tool/finalize_pwa.py');

      expect(index, contains('__PWA_BOOT_VERSION__'));
      expect(index, contains('navigator.serviceWorker.getRegistrations()'));
      expect(index, contains('registration.unregister()'));
      expect(index, contains("window.caches.delete(key)"));
      expect(index, contains("flutter_bootstrap.js' + versionQuery"));
      expect(
        index,
        isNot(contains('<script src="flutter_bootstrap.js"')),
      );

      expect(bootstrap, contains('__PWA_BOOT_VERSION__'));
      expect(bootstrap, contains('build.mainJsPath'));
      expect(bootstrap, contains("build.mainJsPath.includes('?')"));
      expect(bootstrap, contains("versionQuery = 'v='"));

      expect(worker, contains('LEGACY_FLUTTER_CACHES'));
      expect(worker, contains('NETWORK_FIRST_PATHS'));
      expect(worker, contains("'/flutter_bootstrap.js'"));
      expect(worker, contains("'/main.dart.js'"));
      expect(worker, contains("cache: 'no-cache'"));
      expect(worker, isNot(contains('caches.match(request)')));

      expect(finalizer, contains('BOOT_TOKEN'));
      expect(finalizer, contains('BOOT_FILES'));
      expect(finalizer, contains('source.replace(BOOT_TOKEN, build_number)'));
    });

    test('PWA startup exposes the exact failing boot stage', () {
      final index = source('web/index.html');
      final bootstrap = source('web/flutter_bootstrap.js');

      expect(index, contains('pwa-startup-status'));
      expect(index, contains('adventurersGuildBootStage'));
      expect(index, contains('adventurersGuildBootFailure'));
      expect(index, contains("window.addEventListener('error'"));
      expect(index, contains("window.addEventListener('unhandledrejection'"));
      expect(index, contains("window.addEventListener('flutter-first-frame'"));
      expect(index, contains('超过 20 秒仍未出现 Flutter 首帧'));

      expect(bootstrap, contains('onEntrypointLoaded'));
      expect(bootstrap, contains('initializeEngine(engineConfig)'));
      expect(bootstrap, contains('await appRunner.runApp()'));
      expect(bootstrap, contains('verboseBuildSelection: true'));
      expect(
        bootstrap,
        contains("adventurersGuildBootFailure?.('Flutter 引擎或应用启动失败'"),
      );
    });

    test('Android PWA keeps GPU rendering after startup-chain repair', () {
      final bootstrap = source('web/flutter_bootstrap.js');
      final referenceImages = source(
        'lib/features/orders/presentation/'
        'order_reference_image_widgets_common.dart',
      );

      expect(bootstrap, isNot(contains('canvasKitForceCpuOnly')));
      expect(bootstrap, contains('_flutter.loader.load({'));
      expect(bootstrap, contains('initializeEngine(engineConfig)'));
      expect(
        RegExp(r'filterQuality: FilterQuality\.low')
            .allMatches(referenceImages)
            .length,
        greaterThanOrEqualTo(2),
      );
    });

    test('quick start waits for laid-out controls and keeps targets bound', () {
      final guide = source(
        'lib/features/shared/presentation/spotlight_guide.dart',
      );
      final web = source('lib/app/app_web.dart');

      expect(guide, contains('_spotlightTargetHasLayout'));
      expect(guide, contains('_waitForSpotlightTarget'));
      expect(guide, contains('Duration(milliseconds: 900)'));
      expect(guide, contains('box.attached'));
      expect(guide, contains('box.hasSize'));

      expect(web, contains('targetKey: guideTargets?.pwaInstallKey'));

      final expectedBindings = <String, List<String>>{
        'lib/features/orders/presentation/order_queue_page.dart': [
          'searchKey',
          'toolbarKey',
          'firstOrderCardKey',
          'firstOrderProgressKey',
          'firstOrderConfirmNodeKey',
        ],
        'lib/features/orders/presentation/add_order_page.dart': [
          'addOrderTitleKey',
          'addOrderClientKey',
          'addOrderPlatformKey',
          'addOrderPriceKey',
          'addOrderSaveKey',
        ],
        'lib/features/imports/presentation/screenshot_import_page_shared.dart': [
          'screenshotImportKey',
        ],
        'lib/features/shared/presentation/preset_center_page.dart': [
          'presetCenterKey',
        ],
        'lib/features/shared/presentation/receipt_center_page.dart': [
          'receiptCenterKey',
        ],
        'lib/features/home/presentation/archive_page.dart': [
          'archivedOrderKey',
        ],
        'lib/features/account/presentation/account_common_views.dart': [
          'accountTitleKey',
        ],
        'lib/features/home/presentation/settings_common.dart': [
          'settingsBackupKey',
        ],
        'lib/features/home/presentation/feature_toggle_page.dart': [
          'featureToggleTitleKey',
        ],
        'lib/app/app_web.dart': [
          'syncKey',
          'pwaInstallKey',
        ],
      };

      for (final entry in expectedBindings.entries) {
        final text = source(entry.key);
        for (final target in entry.value) {
          expect(
            text,
            contains(target),
            reason: '${entry.key} must bind $target to its real control',
          );
        }
      }
    });

    test('spotlight visual hole is physically cleared on Web targets', () {
      final guide = source(
        'lib/features/shared/presentation/spotlight_guide.dart',
      );
      final web = source('lib/app/app_web.dart');

      expect(guide, contains('BlendMode.clear'));
      expect(guide, contains('canvas.saveLayer'));
      expect(
        guide,
        isNot(contains('Path.combine(PathOperation.difference, screen, hole)')),
      );

      // “安装网页版应用” must target the real tappable ListTile, not the
      // whole settings section around it.
      expect(
        web,
        contains(
          'GuildSettingsSectionCard(\n'
          "              title: '网页版',\n"
          '              icon: Icons.install_desktop_rounded,\n'
          '              child: SpotlightTarget(\n'
          '                targetKey: guideTargets?.pwaInstallKey,\n'
          '                child: ListTile(',
        ),
      );
      expect(web, contains('Scrollable.ensureVisible('));
      expect(
        web,
        contains(
          'destination == QuickStartGuideDestination.pwaInstall',
        ),
      );
      expect(
        web,
        contains(
          '_ensureGuideTargetVisible(_quickStartGuideTargets.pwaInstallKey)',
        ),
      );
    });

    test('guide sections keep real skip semantics and PWA is separate', () {
      final firstRun =
          source('lib/features/home/presentation/first_run_guide.dart');
      final spotlight =
          source('lib/features/shared/presentation/spotlight_guide.dart');
      final web = source('lib/app/app_web.dart');

      expect(spotlight, contains('VoidCallback? onSkipSection'));
      expect(spotlight, contains('_finish(true, skipSection: true)'));
      expect(firstRun, contains("final skippedGroups = <String>{};"));
      expect(
        firstRun,
        contains('onSkipSection: () => skippedGroups.add(groupId)'),
      );
      expect(
        firstRun,
        contains('onSkipSection: () => skipFirstOrderSection = true'),
      );

      final featureIndex = firstRun.indexOf(
        'final featureShown = await showGroupedSection(',
      );
      final pwaIndex = firstRun.indexOf(
        'final pwaInstallShown = await showSection(',
      );
      expect(featureIndex, greaterThanOrEqualTo(0));
      expect(pwaIndex, greaterThan(featureIndex));

      // Settings only has a handful of cards. Keeping them mounted allows the
      // real PWA ListTile GlobalKey to exist before ensureVisible is called,
      // instead of trying to scroll to a lazy child that has no context yet.
      final settings = source('lib/features/home/presentation/settings_common.dart');
      expect(web, contains('GuildSettingsPageLayout('));
      expect(settings, contains('body: SingleChildScrollView('));
      expect(
        settings,
        contains('crossAxisAlignment: CrossAxisAlignment.stretch'),
      );
    });

    test('built-in order tags stay in editor but filters only show used tags', () {
      final queue =
          source('lib/features/orders/presentation/order_queue_page.dart');
      final editor =
          source('lib/features/orders/presentation/order_tags_editor.dart');

      expect(
        editor,
        contains('<String>[...builtInOrderTags, ...widget.availableTags]'),
      );
      expect(
        queue,
        isNot(contains('...builtInOrderTags')),
      );
      expect(
        queue,
        contains(
          '.where((order) => !order.isArchived)\n'
          '              .expand((order) => order.tags)',
        ),
      );
    });

    test('desktop navigation and editor routing are shared without flattening mobile layout', () {
      for (final path in [
        'lib/app/app_web.dart',
        'lib/features/home/presentation/home_page.dart',
      ]) {
        final host = source(path);
        expect(host, contains('WorkspaceDesktopNavigation<'));
        expect(host, contains('buildWorkspaceDesktopContent('));
        expect(host, contains('pushEditor: pushWorkspaceOrderEditor'));
        expect(host, contains('desktopEditorBlocksAdd'));
        expect(host, contains('selectWorkspaceTab('));
        expect(host, contains('selectWorkspaceTool('));
        expect(host, contains('openWorkspaceMobileTool('));
        expect(host, contains('refreshWorkspaceFeatureNavigation('));
        expect(host, contains('finishWorkspaceGuide('));
        expect(host, isNot(contains('class _DesktopContentNavigatorObserver')));
      }
      final shared = source('lib/features/home/presentation/workspace_desktop_navigation.dart');
      expect(shared, contains('MediaQuery.sizeOf(context).width >= 900'));
      expect(shared, contains('await desktopNavigator.push(route)'));
      expect(shared, contains('await Navigator.of(context).push(route)'));
      expect(shared, contains('refreshDesktopCollectionRootIfNeeded'));
      expect(source('lib/features/home/presentation/workspace_shell.dart'),
          contains('final useDesktopLayout = width >= 900;'));
    });

    test('add entry and focus-order navigation use one implementation', () {
      for (final path in [
        'lib/app/app_web.dart',
        'lib/features/home/presentation/home_page.dart',
      ]) {
        final host = source(path);
        expect(host, contains('chooseWorkspaceAddMethod('));
        expect(host, contains('openWorkspaceFocusOrder('));
        expect(host, isNot(contains('showGuildAddMethodPicker(')));
        expect(host, isNot(contains('OrderDetailPage(')));
      }
    });

    test('backup restore uses one materialized snapshot and rollback sequence', () {
      for (final path in [
        'lib/core/sync/sync_coordinator.dart',
        'lib/core/sync/sync_coordinator_web.dart',
      ]) {
        final host = source(path);
        expect(host, contains('captureWorkspaceRestoreBaseline('));
        expect(host, contains('applyWorkspaceRestoreSnapshot('));
      }
      for (final path in [
        'lib/app/app_web.dart',
        'lib/features/home/presentation/settings_page.dart',
      ]) {
        expect(source(path), contains('applyWorkspaceRestoreSnapshot('));
      }
    });

    test('screenshot picker passes through native shared image metadata', () {
      expect(source('lib/features/imports/data/screenshot_import_platform_types.dart'),
          contains('typedef ScreenshotImportPickedImage = PickedLocalImage;'));
      expect(source('lib/features/imports/data/web_screenshot_files.dart'),
          contains('extends PickedLocalImage'));
      for (final platform in ['native', 'web']) {
        expect(source('lib/features/imports/data/screenshot_import_platform_bridge_$platform.dart'),
            isNot(contains('ScreenshotImportPickedImage(')));
      }
    });

    test('guide navigation and feature storage keep shared implementations', () {
      for (final path in [
        'lib/app/app_web.dart',
        'lib/features/home/presentation/home_page.dart',
      ]) {
        final host = source(path);
        expect(host, contains('workspaceGuideDestinationAvailable('));
        expect(host, contains('workspaceGuideTabIndex('));
        expect(host, contains('hideWorkspaceFeatureToggle('));
      }
      for (final path in [
        'lib/core/features/app_feature_store_native.dart',
        'lib/core/features/app_feature_store_web.dart',
      ]) {
        expect(source(path), contains('decodeFeatureSettingsJson('));
      }
    });

    test('backup imports share asset rollback and stage native auxiliary files', () {
      final web = source('lib/app/app_web.dart');
      expect(RegExp(r'prepareWebBackupRestoreAssets\(').allMatches(web).length, 2);
      expect(web, contains('commitWebAccountPackage('));
      expect(source('lib/features/account/presentation/web_existing_account_join_page.dart'),
          contains('commitWebAccountPackage('));
      final adapter = source('lib/core/portability/web_backup_restore.dart');
      expect(adapter, contains('BackupRestoreAssets.prepare('));
      expect(adapter, contains('runWorkspaceRestoreTransaction('));
      final settings = source('lib/features/home/presentation/settings_page.dart');
      expect(settings, contains('prepareStaging:'));
      expect(settings, contains('.stageAuxiliary('));
      final nativeBundle = source('lib/core/portability/full_backup_bundle_service.dart');
      expect(nativeBundle, contains('stageReplacement('));
      expect(nativeBundle, contains('stagePriceReplacement('));
      expect(nativeBundle, contains('stageFullBackup('));
      expect(source('lib/app/app.dart'), contains('.stageAuxiliary('));
      expect(source('lib/features/account/presentation/existing_account_join_page.dart'),
          contains('.pickAndReadBackup('));
      expect(source('lib/core/sync/sync_record_store.dart'),
          contains('await prepareStaging(staging)'));
      for (final path in [
        'lib/core/account/account_store.dart',
        'lib/core/account/web_account_store.dart',
      ]) {
        expect(source(path), contains('adoptAccount('));
      }
      expect(source('lib/core/account/account_session_controller.dart'),
          contains('selectAccountAdoptionDeviceId('));
    });

    test('backup export validates reference assets with the native rules', () {
      expect(source('lib/app/app_web.dart'), contains('encodeFullBackupZip('));
      expect(source('lib/core/portability/full_backup_bundle_service.dart'),
          contains('writeFullBackupArchive<'));
      expect(source('lib/core/portability/backup_archive_validation.dart'),
          contains('writeFullBackupArchive<Uint8List>('));
      for (final path in [
        'lib/core/portability/backup_archive_validation.dart',
        'lib/core/portability/backup_restore_assets.dart',
      ]) {
        expect(source(path), contains('backupWorkspaceImages('));
      }
      final shared = source('lib/core/portability/full_backup_logic.dart');
      expect(shared, contains('backupReferenceImages(backup)'));
      expect(shared, contains('WorkspaceImageAsset.fromJson('));
      expect(shared, contains('syncConflictWorkspaceImages('));
      expect(source('lib/core/sync/public_peer_sync_service.dart'),
          contains('syncConflictWorkspaceImages('));
      expect(source('lib/core/sync/sync_reference_image_gc.dart'),
          contains('syncConflictReferenceImages('));
    });

    test('relay protocol and backup rules stay shared', () {
      for (final path in <String>[
        'lib/core/sync/public_relay_client_native.dart',
        'lib/core/sync/public_relay_client_web.dart',
      ]) {
        final text = source(path);
        expect(text, contains('PublicRelayClientBase'));
        expect(text, contains('buildPublicRelayUri'));
        expect(text, contains('encodePublicRelayPublish'));
      }

      expect(
        source('lib/core/portability/full_backup_bundle_service.dart'),
        contains('BackupAssetRules'),
      );
      for (final path in [
        'lib/core/portability/web_backup_reader.dart',
        'lib/core/portability/full_backup_bundle_service.dart',
      ]) {
        expect(source(path), contains('readValidatedBackupArchive('));
      }
      final archive = source('lib/core/portability/backup_archive_validation.dart');
      expect(archive, contains('BackupAssetRules.desktopPetAssetPaths('));
      expect(archive, contains('collectBackupExportReferenceAssets<T>('));
      expect(archive, contains('validateBackupDesktopPetAssets('));
      expect(source('lib/core/portability/full_backup_bundle_service.dart'),
          contains('ZipFileEncoder()'));
      final nativeHistory = source('lib/features/imports/data/screenshot_import_history_native.dart');
      final webHistory = source('lib/features/imports/data/screenshot_import_history_web.dart');
      expect(nativeHistory, contains('ScreenshotPriceMemory()'));
      expect(webHistory, contains('decodeScreenshotPriceMap('));
      for (final history in [nativeHistory, webHistory]) {
        expect(history, contains('decodeScreenshotImportHistory('));
        expect(history, isNot(contains('price.isFinite')));
      }
    });
  });
}
