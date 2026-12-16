import 'spotlight_guide.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';
import 'money.dart';

import '../../orders/domain/queue_order.dart';
import '../../orders/state/order_store.dart';
import '../../products/domain/finished_product.dart';
import '../../products/state/product_store.dart';
import '../domain/receipt_style_store.dart';
import 'collection_widgets.dart';
import 'help_tooltip.dart';
import 'receipt_page.dart';

enum _ArchiveFilter {
  all('全部'),
  active('未归档'),
  archived('已归档');

  const _ArchiveFilter(this.label);
  final String label;
}

enum _ContentFilter {
  all('全部'),
  orders('排单'),
  products('成品');

  const _ContentFilter(this.label);
  final String label;
}

class ReceiptCenterPage extends StatefulWidget {
  const ReceiptCenterPage({
    required this.orderStore,
    required this.productStore,
    required this.receiptStyleStore,
    required this.accountName,
    this.guideTargets,
    super.key,
  });

  final OrderStore orderStore;
  final ProductStore productStore;
  final ReceiptStyleStore receiptStyleStore;
  final String accountName;
  final QuickStartGuideTargets? guideTargets;

  @override
  State<ReceiptCenterPage> createState() => _ReceiptCenterPageState();
}

class _ReceiptCenterPageState extends State<ReceiptCenterPage> {
  final TextEditingController _singleSearchController = TextEditingController();
  final TextEditingController _clientSearchController = TextEditingController();

  _ArchiveFilter _archiveFilter = _ArchiveFilter.all;
  _ContentFilter _contentFilter = _ContentFilter.all;
  DateTimeRange? _singleDateRange;
  String _singleQuery = '';
  String _singleSearchField = 'all';
  String _clientQuery = '';
  int? _selectedYear;

  @override
  void dispose() {
    _singleSearchController.dispose();
    _clientSearchController.dispose();
    super.dispose();
  }

  DateTime? _orderDate(QueueOrder order) {
    return order.settledAt ?? order.completedAt ?? order.deadline;
  }

  DateTime? _productDate(FinishedProduct product) {
    if (product.saleRecords.isNotEmpty) {
      return product.saleRecords.reduce((a, b) => a.isAfter(b) ? a : b);
    }
    return product.archivedAt;
  }

  bool _matchesRange(DateTime? value) {
    final range = _singleDateRange;
    if (range == null) return true;
    if (value == null) return false;
    final day = DateTime(value.year, value.month, value.day);
    final start = DateTime(
      range.start.year,
      range.start.month,
      range.start.day,
    );
    final end = DateTime(
      range.end.year,
      range.end.month,
      range.end.day,
    );
    return !day.isBefore(start) && !day.isAfter(end);
  }

  bool _matchesArchive(bool isArchived) {
    return switch (_archiveFilter) {
      _ArchiveFilter.all => true,
      _ArchiveFilter.active => !isArchived,
      _ArchiveFilter.archived => isArchived,
    };
  }

  bool _matchesSingleQuery({
    required String title,
    required Iterable<String> clients,
    required String platform,
    Iterable<String> extra = const <String>[],
  }) {
    final query = _singleQuery.trim().toLowerCase();
    if (query.isEmpty) return true;

    bool matches(String value) => value.toLowerCase().contains(query);
    return switch (_singleSearchField) {
      'title' => matches(title),
      'client' => clients.any(matches),
      'platform' => matches(platform),
      _ => matches(title) || matches(platform) ||
          extra.any(matches) || clients.any(matches),
    };
  }

  List<_SingleReceiptItem> _singleItems() {
    final items = <_SingleReceiptItem>[];

    if (_contentFilter != _ContentFilter.products) {
      for (final order in widget.orderStore.orders) {
        final date = _orderDate(order);
      if (!_matchesArchive(order.isArchived) ||
          !_matchesRange(date) ||
          !_matchesSingleQuery(
            title: order.title,
            clients: [order.clientName],
            platform: order.platform.label,
            extra: const ['排单'],
          )) {
        continue;
      }
        items.add(
          _SingleReceiptItem.order(
            order: order,
            date: date,
          ),
        );
      }
    }

    if (_contentFilter != _ContentFilter.orders) {
      for (final product in widget.productStore.products) {
      final date = _productDate(product);
      final saleClients = product.saleRecords
          .map(product.clientNameForSale)
          .whereType<String>();
      if (!_matchesArchive(product.isArchived) ||
          !_matchesRange(date) ||
          !_matchesSingleQuery(
            title: product.title,
            clients: saleClients,
            platform: product.platform.label,
            extra: [product.saleType.label, '成品'],
          )) {
        continue;
      }
        items.add(
          _SingleReceiptItem.product(
            product: product,
            date: date,
          ),
        );
      }
    }

    items.sort((left, right) {
      final leftDate = left.date;
      final rightDate = right.date;
      if (leftDate == null && rightDate == null) {
        return left.title.compareTo(right.title);
      }
      if (leftDate == null) return 1;
      if (rightDate == null) return -1;
      final byDate = rightDate.compareTo(leftDate);
      if (byDate != 0) return byDate;
      return left.title.compareTo(right.title);
    });
    return items;
  }

  Future<void> _pickSingleRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 20),
      lastDate: DateTime(now.year + 20),
      initialDateRange: _singleDateRange,
    );
    if (!mounted || picked == null) return;
    setState(() => _singleDateRange = picked);
  }

  Future<void> _openSingle(_SingleReceiptItem item) async {
    final data = item.order != null
        ? ReceiptData.fromOrder(item.order!)
        : ReceiptData.fromProduct(item.product!);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ReceiptPage(
          data: data,
          styleStore: widget.receiptStyleStore,
          defaultHeaderText: widget.accountName,
        ),
      ),
    );
  }

  Future<void> _openAnnual(AnnualReceiptData data) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ReceiptPage.annual(
          annualData: data,
          styleStore: widget.receiptStyleStore,
          defaultHeaderText: widget.accountName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            '生成小票',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(48),
            child: SpotlightTarget(
              targetKey: widget.guideTargets?.receiptCenterKey,
              child: const TabBar(
                tabs: [
                  Tab(text: '按单子生成'),
                  Tab(text: '按单主生成'),
                ],
              ),
            ),
          ),
        ),
        body: AnimatedBuilder(
          animation: Listenable.merge([
            widget.orderStore,
            widget.productStore,
          ]),
          builder: (context, _) {
            return TabBarView(
              children: [
                Builder(builder: _buildSingleTab),
                Builder(builder: _buildAnnualTab),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSingleTab(BuildContext context) {
    final items = _singleItems();
    return Column(
      children: [
        CollectionSearchField(
          controller: _singleSearchController,
          query: _singleQuery,
          hintText: '搜索图名、单主、平台',
          filters: const [
            SearchFilterOption(id: 'all', label: '全部'),
            SearchFilterOption(id: 'title', label: '图名'),
            SearchFilterOption(id: 'client', label: '单主'),
            SearchFilterOption(id: 'platform', label: '平台'),
          ],
          selectedFilter: _singleSearchField,
          onFilterChanged: (value) {
            setState(() => _singleSearchField = value);
          },
          onChanged: (value) => setState(() => _singleQuery = value),
          onClear: () {
            _singleSearchController.clear();
            setState(() => _singleQuery = '');
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<_ArchiveFilter>(
                      initialValue: _archiveFilter,
                      decoration: const InputDecoration(
                        labelText: '归档状态',
                        isDense: true,
                      ),
                      items: [
                        for (final filter in _ArchiveFilter.values)
                          GuildDropdownMenuItem(
                            value: filter,
                            child: Text(filter.label),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _archiveFilter = value);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<_ContentFilter>(
                      initialValue: _contentFilter,
                      decoration: const InputDecoration(
                        labelText: '内容类型',
                        isDense: true,
                      ),
                      items: [
                        for (final filter in _ContentFilter.values)
                          GuildDropdownMenuItem(
                            value: filter,
                            child: Text(filter.label),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _contentFilter = value);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (_singleDateRange == null)
                    ActionChip(
                      avatar: const Icon(Icons.date_range_outlined, size: 18),
                      label: const Text('筛选时间'),
                      onPressed: _pickSingleRange,
                    )
                  else
                    InputChip(
                      avatar: const Icon(Icons.date_range_outlined, size: 18),
                      label: Text(
                        '${_date(_singleDateRange!.start)} ～ '
                        '${_date(_singleDateRange!.end)}',
                      ),
                      deleteIcon: const Icon(Icons.close_rounded, size: 18),
                      deleteButtonTooltipMessage: '清除时间',
                      onDeleted: () =>
                          setState(() => _singleDateRange = null),
                      onSelected: (_) => _pickSingleRange(),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: items.isEmpty
              ? const Center(child: Text('没有符合条件的排单或成品'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Icon(
                            item.order != null
                                ? Icons.assignment_outlined
                                : Icons.image_outlined,
                            size: 19,
                          ),
                        ),
                        title: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            item.kindLabel,
                            item.platform,
                            item.isArchived ? '已归档' : '未归档',
                            if (item.date != null) _date(item.date!),
                          ].join(' · '),
                        ),
                        trailing: Text(
                          '¥${formatMoney(item.amount)}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        onTap: () => _openSingle(item),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildAnnualTab(BuildContext context) {
    final options = AnnualReceiptData.byYear(
      orders: widget.orderStore.orders,
      products: widget.productStore.products,
    );
    final allYears = options.keys.toList()..sort((a, b) => b.compareTo(a));
    return StatefulBuilder(
      builder: (context, refresh) {
        final selectedYear = options.containsKey(_selectedYear)
            ? _selectedYear
            : allYears.firstOrNull;
        final query = _clientQuery.trim().toLowerCase();
        final clients = [
          for (final data in options[selectedYear] ?? const <AnnualReceiptData>[])
            if (query.isEmpty || data.clientName.toLowerCase().contains(query)) data,
        ];
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _clientSearchController,
                      decoration: InputDecoration(
                        hintText: '搜索单主',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _clientQuery.isEmpty
                            ? null
                            : IconButton(
                                tooltip: '清空',
                                onPressed: () {
                                  _clientSearchController.clear();
                                  refresh(() => _clientQuery = '');
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                      onChanged: (value) => refresh(() => _clientQuery = value),
                    ),
                  ),
                  const SizedBox(width: 10),
                  DropdownButton<int>(
                    value: allYears.isEmpty ? null : selectedYear,
                    hint: const Text('年份'),
                    items: [
                      for (final year in allYears)
                        GuildDropdownMenuItem(
                          value: year,
                          child: Text('$year 年'),
                        ),
                    ],
                    onChanged: allYears.isEmpty
                        ? null
                        : (value) => refresh(() => _selectedYear = value),
                  ),
                  const SizedBox(width: 6),
                  const InlineHelpTooltip(
                    message: '年度小票只统计已归档业务；成品仅统计已记录单主的售出记录。',
                  ),
                ],
              ),
            ),
            Expanded(
              child: clients.isEmpty
                  ? const Center(child: Text('所选年份暂无可生成年度小票的单主'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: clients.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final data = clients[index];
                        return Card(
                          margin: EdgeInsets.zero,
                          child: ListTile(
                            leading: const CircleAvatar(
                              child: Icon(Icons.person_outline_rounded),
                            ),
                            title: Text(data.clientName),
                            subtitle: Text(
                              '${data.entries.length} 单 · $selectedYear 年',
                            ),
                            trailing: Text(
                              '¥${formatMoney(data.total)}',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            onTap: () => _openAnnual(data),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _SingleReceiptItem {
  const _SingleReceiptItem._({
    required this.title,
    required this.platform,
    required this.amount,
    required this.isArchived,
    required this.date,
    this.order,
    this.product,
  });

  factory _SingleReceiptItem.order({
    required QueueOrder order,
    required DateTime? date,
  }) {
    return _SingleReceiptItem._(
      title: order.title,
      platform: order.platform.label,
      amount: order.originalTotal,
      isArchived: order.isArchived,
      date: date,
      order: order,
    );
  }

  factory _SingleReceiptItem.product({
    required FinishedProduct product,
    required DateTime? date,
  }) {
    return _SingleReceiptItem._(
      title: product.title,
      platform: product.platform.label,
      amount: product.originalTotal,
      isArchived: product.isArchived,
      date: date,
      product: product,
    );
  }

  final String title;
  final String platform;
  final double amount;
  final bool isArchived;
  final DateTime? date;
  final QueueOrder? order;
  final FinishedProduct? product;

  String get kindLabel => order != null ? '排单' : '成品';
}

String _date(DateTime value) {
  return '${value.year}-${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
