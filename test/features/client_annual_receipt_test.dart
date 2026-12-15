import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/products/domain/finished_product.dart';
import 'package:flutter_app/features/shared/presentation/receipt_page.dart';

void main() {
  const preset = NodePreset(
    id: 'preset',
    name: '测试节点',
    nodes: [
      NodeDefinition(
        id: 'half',
        name: '进行中',
        iconKey: 'edit',
        colorValue: 0xFF000000,
        progressPercent: 50,
      ),
      NodeDefinition(
        id: 'done',
        name: '完成',
        iconKey: 'check',
        colorValue: 0xFF000000,
        progressPercent: 100,
      ),
    ],
  );

  QueueOrder order({
    required String id,
    required String title,
    required String client,
    required double price,
    required DateTime completedAt,
    DateTime? settledAt,
    CommissionPlatform platform = CommissionPlatform.mihuashi,
    OrderArchiveOutcome? outcome,
    String? settlementNodeId,
    double? customRefundAmount,
  }) {
    return QueueOrder(
      id: id,
      platform: platform,
      title: title,
      clientName: client,
      deadline: null,
      nodePresetId: preset.id,
      nodePresetSnapshot: preset,
      currentNodeId: outcome == OrderArchiveOutcome.terminated
          ? (settlementNodeId ?? 'done')
          : 'done',
      price: price,
      completedAt: completedAt,
      settledAt: settledAt,
      archiveOutcome: outcome,
      settlementNodeId: settlementNodeId,
      customRefundAmount: customRefundAmount,
      isArchived: settledAt != null,
    );
  }

  test('the annual list groups clients once and matches the exported entries', () {
    final date = DateTime(2026, 3, 12);
    final previous = DateTime(2025, 12, 14);
    final orders = [
      order(id: 'a', title: '本年排单', client: ' Alice ', price: 100,
          completedAt: date, settledAt: date),
      order(id: 'b', title: '未结算', client: 'Alice', price: 200,
          completedAt: date),
    ];
    final products = [
      FinishedProduct(
        id: 'p', title: '成品', price: 30,
        platform: CommissionPlatform.mihuashi,
        saleType: ProductSaleType.multiple, isArchived: true,
        saleRecords: [date, previous, DateTime(2024)],
        saleClientNames: {
          date.toUtc().toIso8601String(): 'alice',
          previous.toUtc().toIso8601String(): 'ALICE',
        },
      ),
    ];
    final byYear = AnnualReceiptData.byYear(orders: orders, products: products);
    expect(byYear.keys, unorderedEquals([2025, 2026]));
    expect(byYear[2025]!.single.total, 30);
    final row = byYear[2026]!.single;
    expect(row.clientName, 'Alice');
    expect(row.entries, hasLength(2));
    expect(row.total, 130);
    final export = AnnualReceiptData.fromSources(
      clientName: 'alice', year: 2026, orders: orders, products: products,
    );
    expect(row.entries.map((e) => e.title), export.entries.map((e) => e.title));
    expect(row.total, export.total);
  });

  test('annual receipt filters by client and year and sorts by completion date', () {
    final data = AnnualReceiptData.fromOrders(
      clientName: '  Alice ',
      year: 2026,
      orders: [
        order(
          id: '3',
          title: '下一年',
          client: 'Alice',
          price: 999,
          completedAt: DateTime(2027, 1, 1),
          settledAt: DateTime(2027, 1, 1),
        ),
        order(
          id: '2',
          title: '第二张',
          client: 'alice',
          price: 200,
          completedAt: DateTime(2026, 8, 2),
          settledAt: DateTime(2026, 8, 2),
        ),
        order(
          id: '1',
          title: '第一张',
          client: 'Alice',
          price: 100,
          completedAt: DateTime(2026, 2, 1),
          settledAt: DateTime(2026, 2, 1),
        ),
        order(
          id: '4',
          title: '别的单主',
          client: 'Bob',
          price: 888,
          completedAt: DateTime(2026, 3, 1),
          settledAt: DateTime(2026, 3, 1),
        ),
      ],
    );

    expect(data.clientName, 'Alice');
    expect(data.entries.map((entry) => entry.title), ['第一张', '第二张']);
    expect(data.total, 300);
  });

  test('annual receipt excludes unarchived orders and includes attributed archived product sales', () {
    final soldAt = DateTime(2026, 7, 8, 12, 30);
    final archivedProduct = FinishedProduct(
      id: 'product-1',
      title: '成品图',
      platform: CommissionPlatform.huajia,
      saleType: ProductSaleType.multiple,
      price: 150,
      soldCount: 1,
      saleRecords: [soldAt],
      saleClientNames: {
        soldAt.toUtc().toIso8601String(): 'Alice',
      },
      archivedAt: DateTime(2026, 8, 1),
      isArchived: true,
    );

    final data = AnnualReceiptData.fromSources(
      clientName: 'Alice',
      year: 2026,
      orders: [
        order(
          id: 'active',
          title: '未归档完成单',
          client: 'Alice',
          price: 400,
          completedAt: DateTime(2026, 4, 1),
        ),
      ],
      products: [archivedProduct],
    );

    expect(data.entries.map((entry) => entry.title), ['成品图']);
    expect(data.total, 150);
  });

  test('annual receipt uses customer-facing amount for terminated orders', () {
    final nodeSettlement = order(
      id: 'node',
      title: '节点结算',
      client: 'Alice',
      price: 200,
      completedAt: DateTime(2026, 5, 1),
      settledAt: DateTime(2026, 5, 1),
      outcome: OrderArchiveOutcome.terminated,
      settlementNodeId: 'half',
    );
    final refundSettlement = order(
      id: 'refund',
      title: '退款结算',
      client: 'Alice',
      price: 300,
      completedAt: DateTime(2026, 6, 1),
      settledAt: DateTime(2026, 6, 1),
      outcome: OrderArchiveOutcome.terminated,
      customRefundAmount: 80,
    );

    expect(annualReceiptAmountForOrder(nodeSettlement), 100);
    expect(annualReceiptAmountForOrder(refundSettlement), 220);
  });
}
