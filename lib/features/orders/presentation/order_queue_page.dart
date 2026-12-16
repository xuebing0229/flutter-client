import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';
import '../../shared/presentation/money.dart';

import '../../shared/domain/receipt_style_store.dart';
import '../../shared/presentation/layout_spacing.dart';

import '../../../core/features/app_feature_store.dart';
import '../../../core/finance/pricing_preset_store.dart';
import '../../../core/sync/sync_coordinator_view.dart';
import '../../shared/presentation/collection_card_grid.dart';
import '../../shared/presentation/summary_card_widgets.dart';
import '../../shared/presentation/spotlight_guide.dart';
import '../../shared/presentation/collection_widgets.dart';
import '../data/node_presets.dart';
import '../domain/queue_order.dart';
import '../state/order_store.dart';
import 'order_detail_page.dart';
import 'order_dashboard_page.dart';
import 'order_summary_card.dart';

enum _TerminationSettlementMode { node, customRefund }

enum _BulkOrderArchiveMode { successful, terminatedIndividually }

enum _OrderSortMode {
  defaultOrder('默认排序'),
  income('按收入金额'),
  deadline('按截稿时间');

  const _OrderSortMode(this.label);
  final String label;
}

class OrderQueuePage extends StatefulWidget {
  const OrderQueuePage({
    required this.accountId,
    required this.store,
    required this.nodePresetStore,
    required this.featureStore,
    required this.syncCoordinator,
    required this.cardView,
    required this.onCardViewChanged,
    required this.sortModeName,
    this.pricingPresetStore,
    this.receiptStyleStore,
    this.overviewView = false,
    this.onOverviewViewChanged,
    this.overviewColumns = 3,
    this.onOverviewColumnsChanged,
    required this.onSortModeChanged,
    this.deadlineOverviewHours = 168,
    this.onDeadlineOverviewHoursChanged,
    this.guideTargets,
    this.guideOrderId,
    super.key,
  });

  final String accountId;
  final OrderStore store;
  final NodePresetStore nodePresetStore;
  final PricingPresetStore? pricingPresetStore;
  final ReceiptStyleStore? receiptStyleStore;
  final AppFeatureStore featureStore;
  final SyncCoordinatorView syncCoordinator;
  final bool cardView;
  final ValueChanged<bool> onCardViewChanged;
  final bool overviewView;
  final ValueChanged<bool>? onOverviewViewChanged;
  final int overviewColumns;
  final ValueChanged<int>? onOverviewColumnsChanged;
  final String sortModeName;
  final ValueChanged<String> onSortModeChanged;
  final int deadlineOverviewHours;
  final ValueChanged<int>? onDeadlineOverviewHoursChanged;
  final QuickStartGuideTargets? guideTargets;
  final String? guideOrderId;

  GlobalKey? guideKeyFor(QueueOrder order) =>
      guideTargets != null && guideOrderId == order.id
          ? guideTargets!.firstOrderCardKey
          : null;

  GlobalKey? guideProgressKeyFor(QueueOrder order) =>
      guideTargets != null && guideOrderId == order.id
          ? guideTargets!.firstOrderProgressKey
          : null;

  GlobalKey? guideConfirmNodeKeyFor(QueueOrder order) =>
      guideTargets != null && guideOrderId == order.id
          ? guideTargets!.firstOrderConfirmNodeKey
          : null;

  @override
  State<OrderQueuePage> createState() => _OrderQueuePageState();
}

class _OrderQueuePageState extends State<OrderQueuePage> {
  final ScrollController _orderScrollController = ScrollController();
  GlobalKey _jumpOrderKey = GlobalKey();
  String? _jumpOrderId;
  int _jumpGeneration = 0;
  final TextEditingController _searchController = TextEditingController();
  late final TextEditingController _overviewColumnsController;
  late final FocusNode _overviewColumnsFocusNode;
  String _query = '';
  String _searchField = 'all';
  final Set<String> _selectedTags = <String>{};
  final Map<String, OrderTermination> _bulkTerminationDrafts =
      <String, OrderTermination>{};
  final Set<String> _nodeConfirmationsInFlight = <String>{};

  _OrderSortMode get _sortMode => _OrderSortMode.values.firstWhere(
    (mode) => mode.name == widget.sortModeName,
    orElse: () => _OrderSortMode.defaultOrder,
  );

  @override
  void initState() {
    super.initState();
    _overviewColumnsController = TextEditingController(
      text: widget.overviewColumns.toString(),
    );
    _overviewColumnsFocusNode = FocusNode();
  }

  @override
  void didUpdateWidget(covariant OrderQueuePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    syncOverviewColumnsController(
      controller: _overviewColumnsController,
      previousColumns: oldWidget.overviewColumns,
      columns: widget.overviewColumns,
    );
  }

  @override
  void dispose() {
    _jumpGeneration++;
    _orderScrollController.dispose();
    _searchController.dispose();
    _overviewColumnsController.dispose();
    _overviewColumnsFocusNode.dispose();
    super.dispose();
  }

  Future<void> _showTagFilterDialog(List<String> tags) async {
    final draft = _activeTags(tags);
    final next = await showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refreshDialog) => GuildAlertDialog(
          title: const Text('筛选自定义标签'),
          content: SizedBox(
            width: 320,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final tag in tags)
                    CheckboxListTile(
                      title: Text(tag),
                      value: draft.contains(tag.toLowerCase()),
                      onChanged: (checked) => refreshDialog(() {
                        if (checked == true) {
                          draft.add(tag.toLowerCase());
                        } else {
                          draft.remove(tag.toLowerCase());
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(<String>{}),
              child: const Text('清空'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(draft),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || next == null) return;
    setState(() => _selectedTags..clear()..addAll(next));
  }

  List<String> _availableTags() => widget.featureStore.customTags
      ? (normalizeOrderTags(
          widget.store.orders
              .where((order) => !order.isArchived)
              .expand((order) => order.tags),
        ).toList()..sort())
      : const [];

  Set<String> _activeTags(List<String> available) => {
    if (_selectedTags.isNotEmpty)
      for (final label in available)
        if (_selectedTags.contains(label.toLowerCase())) label.toLowerCase(),
  };

  String get _effectiveSearchField =>
      _searchField == 'client' && !widget.featureStore.clientInfo
          ? 'all'
          : _searchField;

  List<QueueOrder> _visibleOrders([Set<String>? activeTags]) {
    final query = widget.featureStore.search ? _query.trim().toLowerCase() : '';
    final field = _effectiveSearchField;
    final tags = activeTags ?? _activeTags(_availableTags());
    final filtered = widget.store.orders.where((order) {
      if (order.isArchived) return false;
      if (tags.isNotEmpty &&
          !order.tags.any((tag) => tags.contains(tag.trim().toLowerCase()))) {
        return false;
      }
      if (query.isEmpty) return true;
      bool matches(String value) => value.toLowerCase().contains(query);
      return switch (field) {
        'title' => matches(order.title),
        'client' => matches(order.clientName),
        'platform' => matches(order.platform.label),
        'node' => matches(order.currentNode.name),
        _ => matches(order.title) ||
            (widget.featureStore.clientInfo && matches(order.clientName)) ||
            matches(order.platform.label) ||
            matches(order.currentNode.name),
      };
    });

    final mode = widget.featureStore.sorting ? _sortMode : _OrderSortMode.defaultOrder;
    return pinnedFirst<QueueOrder>(
      filtered,
      isPinned: (order) => order.isPinned,
      compare: switch (mode) {
        _OrderSortMode.defaultOrder => null,
        _OrderSortMode.income => (left, right) {
          final income = right.realIncome.compareTo(left.realIncome);
          return income != 0 ? income : _compareDeadline(left.deadline, right.deadline);
        },
        _OrderSortMode.deadline => (left, right) {
          final deadline = _compareDeadline(left.deadline, right.deadline);
          return deadline != 0 ? deadline : right.realIncome.compareTo(left.realIncome);
        },
      },
    );
  }

  OrderSummaryCardCompactLayout _compactRowLayout({
    required BuildContext context,
    required List<QueueOrder> orders,
    required List<int> rowIndices,
    required double cardWidth,
  }) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final titleStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w800,
    );
    final clientStyle = theme.textTheme.bodySmall;
    final innerWidth = (cardWidth - 24).clamp(1.0, double.infinity);
    final clientWidth = (innerWidth - 23).clamp(1.0, double.infinity);

    double measure(String text, TextStyle? style, double width) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
      )..layout(maxWidth: width);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final rowOrders = <QueueOrder>[
      for (final index in rowIndices) orders[index],
    ];
    final titleHeight = rowOrders
        .map((order) => measure(order.title, titleStyle, innerWidth))
        .fold<double>(0, (maxHeight, height) =>
            height > maxHeight ? height : maxHeight);
    final clientHeight = widget.featureStore.clientInfo
        ? rowOrders
              .map(
                (order) => measure(
                  order.clientName.isEmpty ? '未填写' : order.clientName,
                  clientStyle,
                  clientWidth,
                ),
              )
              .fold<double>(0, (maxHeight, height) =>
                  height > maxHeight ? height : maxHeight)
        : 0.0;
    final reserveTagLine =
        widget.featureStore.customTags &&
        rowOrders.any((order) => order.tags.isNotEmpty);
    final hasEditableProgress =
        widget.featureStore.nodeProgress &&
        rowOrders.any(
          (order) =>
              !order.isCompleted &&
              order.currentNodeId != notStartedNodeId,
        );
    final reserveAction = rowOrders.any(
      (order) =>
          !order.isCompleted &&
          order.nodePresetSnapshot.nodes.isNotEmpty,
    );

    return OrderSummaryCardCompactLayout(
      titleHeight: titleHeight,
      clientHeight: clientHeight,
      reserveTagLine: reserveTagLine,
      reserveEditableProgress: hasEditableProgress,
      reserveAction: reserveAction,
    );
  }

  GlobalKey? _orderTargetKey(QueueOrder order) =>
      widget.guideKeyFor(order) ??
      (order.id == _jumpOrderId ? _jumpOrderKey : null);

  Future<void> _jumpToOrder(QueueOrder order) async {
    if (!widget.store.contains(order.id) ||
        widget.store.byId(order.id).isArchived) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final generation = ++_jumpGeneration;
    setState(() {
      _jumpOrderKey = GlobalKey();
      _jumpOrderId = order.id;
      if (!_visibleOrders().any((item) => item.id == order.id)) {
        _searchController.clear();
        _query = '';
        _selectedTags.clear();
      }
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || generation != _jumpGeneration ||
        !_orderScrollController.hasClients) {
      return;
    }
    // Existing collection grids are lazy and use different row heights.
    // Walk the viewport until the actual card is built, then reveal that card.
    final target = widget.guideKeyFor(order) ?? _jumpOrderKey;
    if (target.currentContext == null) {
      _orderScrollController.jumpTo(0);
      await WidgetsBinding.instance.endOfFrame;
    }
    while (mounted && generation == _jumpGeneration &&
        _orderScrollController.hasClients) {
      final targetContext = target.currentContext;
      if (targetContext != null && targetContext.mounted) {
        await Scrollable.ensureVisible(
          targetContext,
          alignment: .05,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
        return;
      }
      final position = _orderScrollController.position;
      final next = (position.pixels + position.viewportDimension * .8)
          .clamp(0.0, position.maxScrollExtent).toDouble();
      if (next <= position.pixels || position.viewportDimension <= 0) return;
      _orderScrollController.jumpTo(next);
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  void _openOrder(QueueOrder order) {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OrderDetailPage(
          accountId: widget.accountId,
          store: widget.store,
          orderId: order.id,
          nodePresetStore: widget.nodePresetStore,
          pricingPresetStore: widget.pricingPresetStore,
          receiptStyleStore: widget.receiptStyleStore,
          featureStore: widget.featureStore,
        ),
      ),
    );
  }

  Future<void> _confirmNode(QueueOrder order) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_nodeConfirmationsInFlight.contains(order.id)) return;
    if (!widget.store.contains(order.id)) return;

    _nodeConfirmationsInFlight.add(order.id);
    try {
      // The visible card can be one frame behind the store after a very fast
      // previous confirmation. Always refresh by id before building the next
      // confirmation dialog so a local rapid sequence is not mistaken for a
      // remote concurrent edit.
      final snapshot = widget.store.byId(order.id);
      if (snapshot.isArchived ||
          snapshot.isCompleted ||
          snapshot.nodePresetSnapshot.nodes.isEmpty) {
        return;
      }

      final nodes = snapshot.nodePresetSnapshot.nodes;
      final currentName = snapshot.currentNode.name;
      String? nextNodeName;
      var completesOrder = false;

      if (snapshot.currentNodeId == notStartedNodeId) {
        nextNodeName = nodes.first.name;
      } else {
        final currentIndex = nodes.indexWhere(
          (node) => node.id == snapshot.currentNodeId,
        );

        if (currentIndex < 0) {
          nextNodeName = nodes.first.name;
        } else if (currentIndex < nodes.length - 1) {
          nextNodeName = nodes[currentIndex + 1].name;
        } else {
          completesOrder = true;
        }
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return GuildAlertDialog(
            title: const Text('确认节点'),
            content: Text(
              completesOrder
                  ? '将“${snapshot.title}”标记为已交稿？\n\n'
                        '标记后仍保留在排单中，需手动归档后才正式结算。'
                  : '将“${snapshot.title}”从“$currentName”推进到“$nextNodeName”？',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('确认'),
              ),
            ],
          );
        },
      );

      if (confirmed != true || !mounted) return;

      if (!widget.store.contains(snapshot.id)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('这笔排单已经不存在，未执行节点推进。'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final current = widget.store.byId(snapshot.id);
      if (current.isArchived ||
          current.isCompleted != snapshot.isCompleted ||
          current.currentNodeId != snapshot.currentNodeId ||
          current.nodePresetId != snapshot.nodePresetId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('排单节点已在另一处更新，请按当前状态重新确认。'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      widget.store.advanceOrder(snapshot.id);

      if (!mounted || !widget.store.contains(snapshot.id)) return;
      final updated = widget.store.byId(snapshot.id);

      if (updated.isCompleted) {
        final archiveNow = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => GuildAlertDialog(
            icon: const Icon(Icons.inventory_2_outlined),
            title: const Text('提示'),
            content: const Text('成稿归档后计入收入统计。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('稍后归档'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('现在归档'),
              ),
            ],
          ),
        );

        if (archiveNow == true && mounted) {
          await _showArchiveOptions(updated);
        }
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已更新到「${updated.currentNode.name}」'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      _nodeConfirmationsInFlight.remove(order.id);
    }
  }

  bool _archiveSnapshotsAreCurrent(List<QueueOrder> snapshots) {
    final pending = {for (final order in snapshots) order.id: order};
    for (final current in widget.store.orders) {
      final snapshot = pending.remove(current.id);
      if (snapshot == null) continue;
      if (current.isArchived ||
          current.isCompleted != snapshot.isCompleted ||
          current.currentNodeId != snapshot.currentNodeId ||
          current.nodePresetId != snapshot.nodePresetId ||
          !sameNodePresetSnapshot(current.nodePresetSnapshot, snapshot.nodePresetSnapshot) ||
          current.realIncome != snapshot.realIncome) {
        return false;
      }
      if (pending.isEmpty) return true;
    }
    return false;
  }

  void _showStaleArchiveMessage() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('排单已在另一处更新，请按当前状态重新归档。'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _showQuickActions(QueueOrder order) {
    return showCollectionQuickActions(
      context: context,
      title: order.title,
      isPinned: order.isPinned,
      onTogglePinned: () {
        widget.store.setPinned(order.id, !order.isPinned);
      },
      onArchive: () {
        _showArchiveOptions(order);
      },
      onBulkArchive: () {
        _bulkArchive(order);
      },
      onDelete: () {
        _confirmDelete(order);
      },
      onBulkDelete: () {
        _bulkDelete(order);
      },
    );
  }

  Future<Set<String>?> _pickOrdersForBulk({
    required QueueOrder initial,
    required String title,
    required String confirmLabel,
    bool destructive = false,
  }) {
    final orders = _visibleOrders();
    return showCollectionBulkPicker(
      context: context,
      title: title,
      confirmLabel: confirmLabel,
      destructive: destructive,
      initialSelection: <String>{initial.id},
      items: [
        for (final order in orders)
          CollectionBulkItem(
            id: order.id,
            title: order.title,
            subtitle: '${order.platform.label} · ${order.currentNode.name}',
          ),
      ],
    );
  }

  Future<void> _bulkDelete(QueueOrder initial) async {
    final ids = await _pickOrdersForBulk(
      initial: initial,
      title: '批量删除排单',
      confirmLabel: '继续删除',
      destructive: true,
    );
    if (!mounted || ids == null || ids.isEmpty) return;

    final confirmed = await confirmDeleteDialog(
      context: context,
      title: '删除 ${ids.length} 个排单？',
      message: '删除后会从本地数据中移除，无法从归档页恢复。',
      confirmLabel: '批量删除',
      destructive: true,
    );

    if (mounted && confirmed) {
      widget.store.deleteOrders(ids);
    }
  }

  Future<void> _bulkArchive(QueueOrder initial) async {
    final ids = await _pickOrdersForBulk(
      initial: initial,
      title: '批量归档排单',
      confirmLabel: '选择归档方式',
    );
    if (!mounted || ids == null || ids.isEmpty) return;

    final selectedOrders = _visibleOrders()
        .where((order) => ids.contains(order.id))
        .toList();
    if (selectedOrders.length != ids.length) {
      _showStaleArchiveMessage();
      return;
    }
    final mode = await showGuildModalBottomSheet<_BulkOrderArchiveMode>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: AppLayoutSpacing.bottomSheetContentPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    '批量归档 ${ids.length} 个排单',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.check_circle_outline_rounded),
                  title: const Text('顺利结算'),
                  subtitle: const Text('所选排单全部按完整真实收入结算'),
                  onTap: () => Navigator.of(
                    sheetContext,
                  ).pop(_BulkOrderArchiveMode.successful),
                ),
                ListTile(
                  leading: const Icon(Icons.handshake_outlined),
                  title: const Text('中止合作'),
                  subtitle: const Text('逐个排单分别选择按节点结算或自定义退款'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(
                    sheetContext,
                  ).pop(_BulkOrderArchiveMode.terminatedIndividually),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || mode == null) return;

    if (!_archiveSnapshotsAreCurrent(selectedOrders)) {
      _showStaleArchiveMessage();
      return;
    }
    switch (mode) {
      case _BulkOrderArchiveMode.successful:
        for (final id in ids) {
          _bulkTerminationDrafts.remove(id);
        }
        widget.store.archiveManyAsSettled(ids);
      case _BulkOrderArchiveMode.terminatedIndividually:
        await _bulkArchiveAsTerminated(ids, selectedOrders);
    }
  }

  Future<void> _bulkArchiveAsTerminated(
    Set<String> ids,
    List<QueueOrder> selectedOrders,
  ) async {
    // Configuration is transactional: no order is archived until every
    // selected order has a settlement. Keep completed drafts if the user
    // leaves midway so reopening the batch flow does not wipe earlier input.
    _bulkTerminationDrafts.removeWhere((id, _) => !ids.contains(id));

    for (var index = 0; index < selectedOrders.length; index++) {
      if (!mounted) return;

      final order = selectedOrders[index];
      final stepLabel =
          '${index + 1}/${selectedOrders.length} · ${order.title}';
      final existing = _bulkTerminationDrafts[order.id];

      final mode = await _pickTerminationSettlementMode(
        title: stepLabel,
        savedMode: existing == null
            ? null
            : existing.refundAmount == null
                ? _TerminationSettlementMode.node
                : _TerminationSettlementMode.customRefund,
      );
      if (!mounted || mode == null) return;

      if (mode == _TerminationSettlementMode.node) {
        final settlementNodeId = await _pickTerminationNode(
          order,
          title: stepLabel,
          initialNodeId: existing?.settlementNodeId,
        );
        if (!mounted || settlementNodeId == null) return;
        _bulkTerminationDrafts[order.id] = OrderTermination.node(
          settlementNodeId,
        );
      } else {
        final refundAmount = await _pickCustomRefund(
          order,
          title: stepLabel,
          initialRefund: existing?.refundAmount,
        );
        if (!mounted || refundAmount == null) return;
        _bulkTerminationDrafts[order.id] = OrderTermination.customRefund(
          refundAmount,
        );
      }
    }

    // All entries are configured. Only now mutate the actual order store.
    // If sync changed any settlement-relevant field while the dialogs were
    // open, keep the drafts and ask the user to review the new current state.
    if (!_archiveSnapshotsAreCurrent(selectedOrders)) {
      _showStaleArchiveMessage();
      return;
    }

    if (!widget.store.archiveTerminations(_bulkTerminationDrafts)) {
      _showStaleArchiveMessage();
      return;
    }
    _bulkTerminationDrafts.clear();
  }

  Future<void> _showArchiveOptions(QueueOrder order) async {
    final outcome = await showGuildModalBottomSheet<OrderArchiveOutcome>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: AppLayoutSpacing.bottomSheetContentPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ListTile(
                  title: Text(
                    '选择归档方式',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.check_circle_outline_rounded),
                  title: const Text('顺利结算'),
                  subtitle: Text(
                    '按完整真实收入 ¥${formatMoney(order.realIncome)} 结算',
                  ),
                  onTap: () {
                    Navigator.of(
                      sheetContext,
                    ).pop(OrderArchiveOutcome.successful);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.handshake_outlined),
                  title: const Text('中止合作'),
                  subtitle: const Text('可按节点结算，也可自定义实际退款金额'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(
                      sheetContext,
                    ).pop(OrderArchiveOutcome.terminated);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || outcome == null) return;

    if (outcome == OrderArchiveOutcome.successful) {
      if (!_archiveSnapshotsAreCurrent([order])) {
        _showStaleArchiveMessage();
        return;
      }
      widget.store.archiveAsSettled(order.id);
      return;
    }

    final mode = await _pickTerminationSettlementMode();
    if (!mounted || mode == null) return;

    if (mode == _TerminationSettlementMode.node) {
      final settlementNodeId = await _pickTerminationNode(order);
      if (!mounted || settlementNodeId == null) return;
      if (!_archiveSnapshotsAreCurrent([order])) {
        _showStaleArchiveMessage();
        return;
      }
      widget.store.archiveAsTerminated(order.id, settlementNodeId);
      return;
    }

    final refundAmount = await _pickCustomRefund(order);
    if (!mounted || refundAmount == null) return;
    if (!_archiveSnapshotsAreCurrent([order])) {
      _showStaleArchiveMessage();
      return;
    }
    widget.store.archiveAsTerminatedWithCustomRefund(order.id, refundAmount);
  }

  Future<_TerminationSettlementMode?> _pickTerminationSettlementMode({
    String? title,
    _TerminationSettlementMode? savedMode,
  }) {
    return showGuildModalBottomSheet<_TerminationSettlementMode>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: AppLayoutSpacing.bottomSheetContentPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    title ?? '中止合作如何结算',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: title == null
                      ? null
                      : Text(
                          savedMode == null
                              ? '选择这笔排单的结算方式'
                              : '已保存：${savedMode == _TerminationSettlementMode.node ? '按节点结算' : '自定义退款'}，可重新选择',
                        ),
                ),
                ListTile(
                  leading: const Icon(Icons.account_tree_outlined),
                  title: const Text('按节点结算'),
                  subtitle: const Text('选择最终节点，按节点比例计算最终收入'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(
                    sheetContext,
                  ).pop(_TerminationSettlementMode.node),
                ),
                ListTile(
                  leading: const Icon(Icons.edit_note_rounded),
                  title: const Text('自定义退款'),
                  subtitle: const Text('自行输入协商后的实际退款金额'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(
                    sheetContext,
                  ).pop(_TerminationSettlementMode.customRefund),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<double?> _pickCustomRefund(
    QueueOrder order, {
    String? title,
    double? initialRefund,
  }) async {
    var input = initialRefund == null ? '' : formatMoney(initialRefund);
    String? errorText;
    var previewRefund = initialRefund ?? 0.0;

    return showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final finalIncome = order.realIncome - previewRefund;

            return GuildAlertDialog(
              scrollable: true,
              title: Text(title ?? '自定义退款'),
              content: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      initialValue: input,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: '实际退款金额',
                        prefixText: '¥ ',
                        hintText: '0',
                        errorText: errorText,
                      ),
                      onChanged: (value) {
                        input = value;
                        final parsed = double.tryParse(value.trim());
                        setDialogState(() {
                          errorText = null;
                          previewRefund = parsed == null ||
                                  !parsed.isFinite ||
                                  parsed < 0
                              ? 0
                              : parsed;
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '当前真实收入 ¥ ${formatMoney(order.realIncome)}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '退款后最终收入',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '¥ ${formatMoney(finalIncome)}',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () {
                    final raw = input.trim();
                    final parsed = double.tryParse(raw);
                    if (parsed == null || !parsed.isFinite || parsed < 0) {
                      setDialogState(() {
                        errorText = '请输入有效的退款金额';
                      });
                      return;
                    }
                    Navigator.of(dialogContext).pop(parsed);
                  },
                  child: const Text('确认归档'),
                ),
              ],
            );
          },
        );
      },
    );

  }

  Future<String?> _pickTerminationNode(
    QueueOrder order, {
    String? title,
    String? initialNodeId,
  }) {
    final nodes = order.nodePresetSnapshot.nodes;
    if (nodes.isEmpty) return Future<String?>.value(null);

    final validNodeIds = <String>{for (final node in nodes) node.id};
    var selectedNodeId = initialNodeId != null &&
            validNodeIds.contains(initialNodeId)
        ? initialNodeId
        : validNodeIds.contains(order.currentNodeId)
            ? order.currentNodeId
            : nodes.first.id;

    NodeDefinition selectedNode() {
      return order.nodePresetSnapshot.nodeById(selectedNodeId);
    }

    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final node = selectedNode();
            final finalIncome = order.incomeAtProgress(node.progressPercent);

            return GuildAlertDialog(
              title: Text(title ?? '中止合作'),
              content: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedNodeId,
                      decoration: const InputDecoration(labelText: '最终结算节点'),
                      items: [
                        for (final item in order.nodePresetSnapshot.nodes)
                          GuildDropdownMenuItem(
                            value: item.id,
                            child: Text(
                              '${item.name} · ${item.progressPercent}%',
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => selectedNodeId = value);
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    Text('最终收入', style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 4),
                    Text(
                      '¥ ${formatMoney(finalIncome)}',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '按 ${node.progressPercent}% 的节点比例结算',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(dialogContext).pop(selectedNodeId),
                  child: const Text('确认归档'),
                ),
              ],
            );
          },
        );
      },
    );
  }


  Future<void> _confirmDelete(QueueOrder order) async {
    final confirmed = await confirmLocalDelete(
      context: context,
      noun: '订单',
      title: order.title,
    );
    if (mounted && confirmed) {
      widget.store.deleteOrder(order.id);
    }
  }

  Widget _buildOrderCard(QueueOrder order, {
    bool compact = false,
    OrderSummaryCardCompactLayout? compactLayout,
  }) {
    return SpotlightTarget(
      targetKey: _orderTargetKey(order),
      child: OrderSummaryCard(
      nodeProgressKey: widget.guideProgressKeyFor(order),
      confirmNodeKey: widget.guideConfirmNodeKeyFor(order),
      order: order,
      compactLayout: compactLayout,
      hasSyncConflict: widget
          .syncCoordinator
          .conflictedOrderIds
          .contains(order.id),
      compact: compact,
      onTap: () => _openOrder(order),
      onLongPress: () => _showQuickActions(order),
      showClient: widget.featureStore.clientInfo,
      showTags: widget.featureStore.customTags,
      showNodeProgress: widget.featureStore.nodeProgress,
      onConfirmNode:
          order.isCompleted ||
              order.nodePresetSnapshot.nodes.isEmpty
          ? null
          : () => _confirmNode(order),
      onDecreaseNodeProgress:
          !widget.featureStore.nodeProgress ||
              order.isCompleted ||
              order.currentNodeId == notStartedNodeId
          ? null
          : () => widget.store.adjustCurrentNodeProgress(
              order.id,
              -10,
            ),
      onIncreaseNodeProgress:
          !widget.featureStore.nodeProgress ||
              order.isCompleted ||
              order.currentNodeId == notStartedNodeId
          ? null
          : () => widget.store.adjustCurrentNodeProgress(
              order.id,
              10,
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.store,
        widget.featureStore,
        widget.syncCoordinator,
      ]),
      builder: (context, _) {
        final availableTags = _availableTags();
        final activeTags = _activeTags(availableTags);
        final orders = _visibleOrders(activeTags);
        final useOverviewView =
            widget.featureStore.viewSwitch && widget.overviewView;
        final useCardView =
            widget.featureStore.viewSwitch && widget.cardView && !useOverviewView;

        final header = Column(
          children: [
            if (widget.featureStore.orderDashboard)
              OrderDashboardPanel(
                store: widget.store,
                rangeHours: widget.deadlineOverviewHours,
                onRangeChanged: widget.onDeadlineOverviewHoursChanged,
                onOrderTap: _jumpToOrder,
              ),
            if (widget.featureStore.search)
              SpotlightTarget(
                targetKey: widget.guideTargets?.searchKey,
                child: CollectionSearchField(
                  controller: _searchController,
                query: _query,
                hintText: '搜索排单',
                filters: [
                  const SearchFilterOption(id: 'all', label: '全部'),
                  const SearchFilterOption(id: 'title', label: '图名'),
                  if (widget.featureStore.clientInfo)
                    const SearchFilterOption(id: 'client', label: '单主'),
                  const SearchFilterOption(id: 'platform', label: '平台'),
                  const SearchFilterOption(id: 'node', label: '节点'),
                ],
                selectedFilter: _effectiveSearchField,
                onFilterChanged: (value) {
                  setState(() => _searchField = value);
                },
                onChanged: (value) => setState(() => _query = value),
                  onClear: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                ),
              ),
            if (widget.featureStore.customTags && availableTags.isNotEmpty)
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    const Center(child: Text('标签筛选')),
                    const SizedBox(width: 8),
                    Center(
                      child: FilterChip(
                        label: const Text('全部'),
                        selected: activeTags.isEmpty,
                        onSelected: (_) => setState(_selectedTags.clear),
                      ),
                    ),
                    IconButton(
                      tooltip: '自定义筛选标签',
                      onPressed: () => _showTagFilterDialog(availableTags),
                      icon: const Icon(Icons.add_circle_outline_rounded),
                    ),
                    for (final tag in availableTags) ...[
                      const SizedBox(width: 5),
                      Center(
                        child: FilterChip(
                          label: Text(tag),
                          selected: activeTags.contains(tag.toLowerCase()),
                          onSelected: (_) => setState(() {
                            final key = tag.toLowerCase();
                            _selectedTags..clear()..addAll(activeTags);
                            if (!_selectedTags.remove(key)) _selectedTags.add(key);
                          }),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (widget.featureStore.sorting || widget.featureStore.viewSwitch)
              SpotlightTarget(
                targetKey: widget.guideTargets?.toolbarKey,
                child: CollectionToolbar(
                  title: '排单',
                count: orders.length,
                summaryText:
                    '待收入 ¥${formatMoney(orders.fold<double>(0, (sum, order) => sum + order.realIncome))}',
                helpMessage: '长按卡片，可快速进行置顶、归档、删除操作',
                sortControl: widget.featureStore.sorting
                    ? collectionSortMenu<_OrderSortMode>(
                        selected: _sortMode,
                        modes: _OrderSortMode.values,
                        label: (mode) => mode.label,
                        onSelected: (value) => widget.onSortModeChanged(value.name),
                      )
                    : null,
                cardView: widget.cardView,
                viewControl: widget.featureStore.viewSwitch
                    ? collectionViewMenu(
                        useOverviewView: useOverviewView,
                        useCardView: useCardView,
                        onCardViewChanged: widget.onCardViewChanged,
                        onOverviewViewChanged: widget.onOverviewViewChanged,
                      )
                    : null,
                ),
              ),
            if (useOverviewView)
              CollectionOverviewColumnsField(
                controller: _overviewColumnsController,
                focusNode: _overviewColumnsFocusNode,
                onChanged: widget.onOverviewColumnsChanged,
              ),
          ],
        );

        return orders.isEmpty
                  ? CollectionScrollView(
                      header: header,
                      controller: _orderScrollController,
                      padding: AppLayoutSpacing.tabScrollPaddingWithFab(
                        left: 14,
                        top: 0,
                        right: 14,
                      ),
                      sliver: SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: Text(
                        (widget.featureStore.search && _query.trim().isNotEmpty) ||
                                activeTags.isNotEmpty
                            ? '没有找到匹配的排单'
                            : '还没有排单，点右下角「新增排单」开始记录',
                        )),
                      ),
                    )
                  : useOverviewView
                  ? CollectionOverviewGrid(
                      header: header,
                      controller: _orderScrollController,
                      itemCount: orders.length,
                      columns: widget.overviewColumns,
                      childAspectRatio: OrderOverviewSummaryCard.aspectRatio,
                      itemBuilder: (context, index) {
                        final order = orders[index];
                        return SpotlightTarget(
                          targetKey: _orderTargetKey(order),
                          child: OrderOverviewSummaryCard(
                          order: order,
                          hasSyncConflict: widget
                              .syncCoordinator
                              .conflictedOrderIds
                              .contains(order.id),
                          showClient: widget.featureStore.clientInfo,
                          onTap: () => _openOrder(order),
                          onLongPress: () => _showQuickActions(order),
                          ),
                        );
                      },
                    )
                  : useCardView
                  ? CollectionCardGrid(
                      header: header,
                      controller: _orderScrollController,
                      itemCount: orders.length,
                       minimumCardWidth:
                           ResponsiveCardActionButton.minimumCardWidth(
                             context,
                             '确认节点',
                           ),
                      mobileAspectRatio: widget.featureStore.nodeProgress
                          ? 0.43
                          : 0.52,
                      desktopMinHeight: widget.featureStore.nodeProgress
                          ? 320
                          : 260,
                      desktopAspectRatio: 1.05,
                      equalizeRowHeights: true,
                      rowItemBuilder:
                          (context, index, rowIndices, cardWidth) {
                        final order = orders[index];
                        final compactLayout = _compactRowLayout(
                          context: context,
                          orders: orders,
                          rowIndices: rowIndices,
                          cardWidth: cardWidth,
                        );
                        return _buildOrderCard(order, compact: true, compactLayout: compactLayout);
                      },
                    )
                  : CollectionScrollView(
                      header: header,
                      controller: _orderScrollController,
                      padding: AppLayoutSpacing.tabScrollPaddingWithFab(
                        left: 14,
                        top: 0,
                        right: 14,
                      ),
                      sliver: SliverList.separated(
                      itemCount: orders.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final order = orders[index];
                        return _buildOrderCard(order);
                      },
                      ),
                    );
      },
    );
  }
}

int _compareDeadline(DateTime? left, DateTime? right) {
  if (left == null && right == null) return 0;
  if (left == null) return 1;
  if (right == null) return -1;
  return left.compareTo(right);
}
