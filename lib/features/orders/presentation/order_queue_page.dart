import 'package:flutter/material.dart';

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
  final Map<String, _TerminationDraft> _bulkTerminationDrafts =
      <String, _TerminationDraft>{};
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
    if (oldWidget.overviewColumns == widget.overviewColumns) return;

    final current = int.tryParse(_overviewColumnsController.text.trim());
    if (current == widget.overviewColumns) return;

    final text = widget.overviewColumns.toString();
    _overviewColumnsController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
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
    final draft = <String>{..._selectedTags};
    final next = await showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refreshDialog) => AlertDialog(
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
                      value: draft.contains(tag),
                      onChanged: (checked) => refreshDialog(() {
                        if (checked == true) {
                          draft.add(tag);
                        } else {
                          draft.remove(tag);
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

  List<QueueOrder> _visibleOrders() {
    final query = widget.featureStore.search ? _query.trim().toLowerCase() : '';

    final effectiveSearchField =
        _searchField == 'client' && !widget.featureStore.clientInfo
        ? 'all'
        : _searchField;

    // The filter does not remain active after its last order disappears.
    final activeTagFilters = widget.featureStore.customTags
        ? _selectedTags.intersection(widget.store.orders
            .where((order) => !order.isArchived)
            .expand((order) => order.tags)
            .toSet())
        : <String>{};

    final filtered = widget.store.orders.where((order) {
      if (order.isArchived) {
        return false;
      }

      if (activeTagFilters.isNotEmpty &&
          !order.tags.any(activeTagFilters.contains)) {
        return false;
      }
      if (query.isEmpty) return true;

      final currentNode = order.currentNode;
      final titleMatches = order.title.toLowerCase().contains(query);
      final clientMatches =
          widget.featureStore.clientInfo &&
          order.clientName.toLowerCase().contains(query);
      final platformMatches = order.platform.label.toLowerCase().contains(
        query,
      );
      final nodeMatches = currentNode.name.toLowerCase().contains(query);

      return switch (effectiveSearchField) {
        'title' => titleMatches,
        'client' => clientMatches,
        'platform' => platformMatches,
        'node' => nodeMatches,
        _ => titleMatches || clientMatches || platformMatches || nodeMatches,
      };
    }).toList();

    final pinned = filtered.where((order) => order.isPinned).toList();
    final regular = filtered.where((order) => !order.isPinned).toList();

    _sortGroup(pinned);
    _sortGroup(regular);

    return [...pinned, ...regular];
  }

  void _sortGroup(List<QueueOrder> orders) {
    if (!widget.featureStore.sorting) return;
    switch (_sortMode) {
      case _OrderSortMode.defaultOrder:
        return;
      case _OrderSortMode.income:
        orders.sort((left, right) {
          final byPrice = right.realIncome.compareTo(left.realIncome);
          if (byPrice != 0) return byPrice;
          return _compareDeadline(left.deadline, right.deadline);
        });
      case _OrderSortMode.deadline:
        orders.sort((left, right) {
          final byDeadline = _compareDeadline(left.deadline, right.deadline);
          if (byDeadline != 0) return byDeadline;
          return right.realIncome.compareTo(left.realIncome);
        });
    }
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
          return AlertDialog(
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
          builder: (dialogContext) => AlertDialog(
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

  bool _archiveSnapshotIsCurrent(QueueOrder snapshot) {
    if (!widget.store.contains(snapshot.id)) return false;
    final current = widget.store.byId(snapshot.id);
    return !current.isArchived &&
        current.isCompleted == snapshot.isCompleted &&
        current.currentNodeId == snapshot.currentNodeId &&
        current.nodePresetId == snapshot.nodePresetId &&
        current.realIncome == snapshot.realIncome;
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

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('删除 ${ids.length} 个排单？'),
        content: const Text('删除后会从本地数据中移除，无法从归档页恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('批量删除'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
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

    final mode = await showModalBottomSheet<_BulkOrderArchiveMode>(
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

    switch (mode) {
      case _BulkOrderArchiveMode.successful:
        for (final id in ids) {
          _bulkTerminationDrafts.remove(id);
        }
        widget.store.archiveManyAsSettled(ids);
      case _BulkOrderArchiveMode.terminatedIndividually:
        await _bulkArchiveAsTerminated(ids);
    }
  }

  Future<void> _bulkArchiveAsTerminated(Set<String> ids) async {
    final selectedOrders = _visibleOrders()
        .where((order) => ids.contains(order.id))
        .toList();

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
        savedMode: existing?.mode,
      );
      if (!mounted || mode == null) return;

      if (mode == _TerminationSettlementMode.node) {
        final settlementNodeId = await _pickTerminationNode(
          order,
          title: stepLabel,
          initialNodeId:
              existing?.mode == _TerminationSettlementMode.node
                  ? existing?.settlementNodeId
                  : null,
        );
        if (!mounted || settlementNodeId == null) return;
        _bulkTerminationDrafts[order.id] = _TerminationDraft.node(
          settlementNodeId,
        );
      } else {
        final refundAmount = await _pickCustomRefund(
          order,
          title: stepLabel,
          initialRefund:
              existing?.mode == _TerminationSettlementMode.customRefund
                  ? existing?.refundAmount
                  : null,
        );
        if (!mounted || refundAmount == null) return;
        _bulkTerminationDrafts[order.id] = _TerminationDraft.customRefund(
          refundAmount,
        );
      }
    }

    // All entries are configured. Only now mutate the actual order store.
    // If sync changed any settlement-relevant field while the dialogs were
    // open, keep the drafts and ask the user to review the new current state.
    if (selectedOrders.any((order) => !_archiveSnapshotIsCurrent(order))) {
      _showStaleArchiveMessage();
      return;
    }

    for (final order in selectedOrders) {
      final draft = _bulkTerminationDrafts[order.id];
      if (draft == null) return;
      if (draft.mode == _TerminationSettlementMode.node) {
        final nodeId = draft.settlementNodeId;
        if (nodeId == null) return;
        widget.store.archiveAsTerminated(order.id, nodeId);
      } else {
        final refund = draft.refundAmount;
        if (refund == null) return;
        widget.store.archiveAsTerminatedWithCustomRefund(order.id, refund);
      }
    }

    for (final order in selectedOrders) {
      _bulkTerminationDrafts.remove(order.id);
    }
  }

  Future<void> _showArchiveOptions(QueueOrder order) async {
    final outcome = await showModalBottomSheet<OrderArchiveOutcome>(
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
                    '按完整真实收入 ¥${_formatMoney(order.realIncome)} 结算',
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
      if (!_archiveSnapshotIsCurrent(order)) {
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
      if (!_archiveSnapshotIsCurrent(order)) {
        _showStaleArchiveMessage();
        return;
      }
      widget.store.archiveAsTerminated(order.id, settlementNodeId);
      return;
    }

    final refundAmount = await _pickCustomRefund(order);
    if (!mounted || refundAmount == null) return;
    if (!_archiveSnapshotIsCurrent(order)) {
      _showStaleArchiveMessage();
      return;
    }
    widget.store.archiveAsTerminatedWithCustomRefund(order.id, refundAmount);
  }

  Future<_TerminationSettlementMode?> _pickTerminationSettlementMode({
    String? title,
    _TerminationSettlementMode? savedMode,
  }) {
    return showModalBottomSheet<_TerminationSettlementMode>(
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
    final controller = TextEditingController(
      text: initialRefund == null ? '' : _formatMoney(initialRefund),
    );
    String? errorText;
    var previewRefund = initialRefund ?? 0.0;

    final result = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final finalIncome = order.realIncome - previewRefund;

            return AlertDialog(
              title: Text(title ?? '自定义退款'),
              content: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: controller,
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
                      '当前真实收入 ¥ ${_formatMoney(order.realIncome)}',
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
                      '¥ ${_formatMoney(finalIncome)}',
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
                    final raw = controller.text.trim();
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

    controller.dispose();
    return result;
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

            return AlertDialog(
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
                          DropdownMenuItem(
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
                      '¥ ${_formatMoney(finalIncome)}',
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

  String _formatMoney(double value) {
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(2);
  }

  Future<void> _confirmDelete(QueueOrder order) async {
    final confirmed = await confirmLocalDelete(
      context: context,
      noun: '订单',
      title: order.title,
    );
    if (confirmed) {
      widget.store.deleteOrder(order.id);
    }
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
        final orders = _visibleOrders();
        final availableTags = normalizeOrderTags(
          widget.store.orders
              .where((order) => !order.isArchived)
              .expand((order) => order.tags),
        ).toList()
          ..sort();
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
                selectedFilter: _searchField,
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
                        selected: _selectedTags.isEmpty,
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
                          selected: _selectedTags.contains(tag),
                          onSelected: (_) => setState(() {
                            if (!_selectedTags.remove(tag)) {
                              _selectedTags.add(tag);
                            }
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
                    '待收入 ¥${_formatMoney(orders.fold<double>(0, (sum, order) => sum + order.realIncome))}',
                helpMessage: '长按卡片，可快速进行置顶、归档、删除操作',
                sortControl: widget.featureStore.sorting
                    ? PopupMenuButton<_OrderSortMode>(
                        tooltip: '选择排序方式',
                        initialValue: _sortMode,
                        onSelected: (value) {
                          widget.onSortModeChanged(value.name);
                        },
                        itemBuilder: (context) {
                          return [
                            for (final mode in _OrderSortMode.values)
                              PopupMenuItem<_OrderSortMode>(
                                value: mode,
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 28,
                                      child: _sortMode == mode
                                          ? const Icon(
                                              Icons.check_rounded,
                                              size: 19,
                                            )
                                          : null,
                                    ),
                                    Expanded(child: Text(mode.label)),
                                  ],
                                ),
                              ),
                          ];
                        },
                        icon: const Icon(Icons.sort_rounded),
                      )
                    : null,
                cardView: widget.cardView,
                viewControl: widget.featureStore.viewSwitch
                    ? PopupMenuButton<String>(
                        tooltip: '切换视图',
                        initialValue: useOverviewView
                            ? 'overview'
                            : useCardView
                                ? 'card'
                                : 'list',
                        onSelected: (value) {
                          if (value == 'overview') {
                            widget.onCardViewChanged(false);
                            widget.onOverviewViewChanged?.call(true);
                          } else if (value == 'card') {
                            widget.onOverviewViewChanged?.call(false);
                            widget.onCardViewChanged(true);
                          } else {
                            widget.onOverviewViewChanged?.call(false);
                            widget.onCardViewChanged(false);
                          }
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(
                            value: 'list',
                            child: Text('列表视图'),
                          ),
                          PopupMenuItem(
                            value: 'card',
                            child: Text('卡片视图'),
                          ),
                          PopupMenuItem(
                            value: 'overview',
                            child: Text('总概览视图'),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                useOverviewView
                                    ? Icons.view_compact_alt_rounded
                                    : useCardView
                                        ? Icons.grid_view_rounded
                                        : Icons.view_agenda_outlined,
                                size: 20,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                useOverviewView
                                    ? '总概览'
                                    : useCardView
                                        ? '卡片视图'
                                        : '列表视图',
                              ),
                              const SizedBox(width: 2),
                              const Icon(
                                Icons.arrow_drop_down_rounded,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      )
                    : null,
                ),
              ),
            if (useOverviewView)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    const Text('每行'),
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 44,
                          child: TextFormField(
                            controller: _overviewColumnsController,
                            focusNode: _overviewColumnsFocusNode,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            decoration: const InputDecoration(
                              isDense: true,
                            ),
                            onChanged: (raw) {
                              final parsed = int.tryParse(raw.trim());
                              if (parsed == null) return;
                              widget.onOverviewColumnsChanged
                                  ?.call(parsed < 1 ? 1 : parsed);
                            },
                          ),
                        ),
                        const SizedBox(width: 5),
                        const Text('列'),
                      ],
                    ),
                  ],
                ),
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
                                (widget.featureStore.customTags && _selectedTags.isNotEmpty)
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
                          compact: true,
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
                        return SpotlightTarget(
                          targetKey: _orderTargetKey(order),
                          child: OrderSummaryCard(
                          nodeProgressKey: widget.guideProgressKeyFor(order),
                          confirmNodeKey: widget.guideConfirmNodeKeyFor(order),
                          order: order,
                          hasSyncConflict: widget
                              .syncCoordinator
                              .conflictedOrderIds
                              .contains(order.id),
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

class _TerminationDraft {
  const _TerminationDraft._({
    required this.mode,
    this.settlementNodeId,
    this.refundAmount,
  });

  const _TerminationDraft.node(String settlementNodeId)
      : this._(
          mode: _TerminationSettlementMode.node,
          settlementNodeId: settlementNodeId,
        );

  const _TerminationDraft.customRefund(double refundAmount)
      : this._(
          mode: _TerminationSettlementMode.customRefund,
          refundAmount: refundAmount,
        );

  final _TerminationSettlementMode mode;
  final String? settlementNodeId;
  final double? refundAmount;
}

