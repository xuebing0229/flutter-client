import '../../../core/finance/income_calculator.dart';
import '../../../core/finance/pricing_adjustments.dart';

int defaultOrderFromId(String id) {
  final match = RegExp(r'(\d+)$').firstMatch(id);
  if (match == null) return 0;
  return int.tryParse(match.group(1)!) ?? 0;
}

enum CommissionPlatform {
  mihuashi('米画师'),
  huajia('画加'),
  bilibiliWorkshop('B站工坊'),
  linjie('临界'),
  offline('线下'),
  archivedOffline('留档线下');

  const CommissionPlatform(this.label);
  final String label;

  bool get defaultFeeEnabled {
    return switch (this) {
      CommissionPlatform.mihuashi ||
      CommissionPlatform.archivedOffline => true,
      _ => false,
    };
  }

  bool get usesOnlineOfflineSplit =>
      this == CommissionPlatform.archivedOffline;

  bool get defaultAdjustmentFeeEnabled {
    return this == CommissionPlatform.mihuashi;
  }
}

enum HuajiaLoveLevel {
  none('无', 1.0),
  level1('1级', 0.9),
  level2('2级', 0.8),
  level3('3级', 0.7);

  const HuajiaLoveLevel(this.label, this.feeMultiplier);

  final String label;
  final double feeMultiplier;
}

enum OrderArchiveOutcome {
  successful('顺利结算'),
  terminated('中止合作');

  const OrderArchiveOutcome(this.label);
  final String label;
}

class NodeDefinition {
  const NodeDefinition({
    required this.id,
    required this.name,
    required this.iconKey,
    required this.colorValue,
    required this.progressPercent,
    this.builtIn = false,
  });

  final String id;
  final String name;
  final String iconKey;
  final int colorValue;
  final int progressPercent;
  final bool builtIn;

  NodeDefinition snapshot() {
    return NodeDefinition(
      id: id,
      name: name,
      iconKey: iconKey,
      colorValue: colorValue,
      progressPercent: progressPercent,
      builtIn: builtIn,
    );
  }
}

class NodePreset {
  const NodePreset({
    required this.id,
    required this.name,
    required this.nodes,
  });

  final String id;
  final String name;
  final List<NodeDefinition> nodes;

  NodeDefinition nodeById(String nodeId) {
    if (nodes.isEmpty) {
      throw StateError('Node preset must contain at least one node.');
    }

    return nodes.firstWhere(
      (node) => node.id == nodeId,
      orElse: () => nodes.first,
    );
  }

  NodePreset snapshot() {
    return NodePreset(
      id: id,
      name: name,
      nodes: [for (final node in nodes) node.snapshot()],
    );
  }
}

const String notStartedNodeId = '__not_started__';

const NodeDefinition notStartedNode = NodeDefinition(
  id: notStartedNodeId,
  name: '未开始',
  iconKey: 'pause',
  colorValue: 0xFF8D8D8D,
  progressPercent: 0,
  builtIn: true,
);

class OrderReferenceImage {
  const OrderReferenceImage({
    required this.id,
    required this.fileName,
    required this.relativePath,
    required this.addedAt,
    required this.sizeBytes,
  });

  final String id;
  final String fileName;

  /// Path relative to this account's Syncthing workspace root.
  final String relativePath;
  final DateTime addedAt;
  final int sizeBytes;
}

/// Shared original commission calculations for orders and products.
mixin CommissionIncome {
  CommissionPlatform get platform;
  double get price;
  bool get feeEnabled;
  HuajiaLoveLevel get huajiaLoveLevel;
  double get onlinePercent;
  double get supplementAmount;
  bool get supplementFeeEnabled;
  bool get supplementPricingEnabled;
  List<PricingAdjustment> get pricingAdjustments;
  double get deductionAmount;
  bool get deductionFeeEnabled;

  double get normalizedOnlinePercent => onlinePercent.clamp(0, 100).toDouble();

  double get offlinePercent => 100 - normalizedOnlinePercent;

  double get pricedBaseAmount =>
      applyPricingAdjustments(price, pricingAdjustments);

  double get pricedSupplementAmountValue => pricedSupplementAmount(
        basePrice: price,
        supplementAmount: supplementAmount,
        adjustments: pricingAdjustments,
        participates: supplementPricingEnabled,
      );

  /// Customer-facing amount before platform fees. Pricing presets are part of
  /// the quoted price, while deductions remain a final fixed subtraction.
  double get originalTotal =>
      pricedBaseAmount + pricedSupplementAmountValue - deductionAmount;

  double _feeFor(double amount, bool enabled) {
    return calculatePlatformServiceFee(
      amount: amount,
      feeEnabled: enabled,
      usesHuajiaRules: platform == CommissionPlatform.huajia,
      huajiaLoveMultiplier: huajiaLoveLevel.feeMultiplier,
      usesOnlineOfflineSplit: platform.usesOnlineOfflineSplit,
      onlinePercent: normalizedOnlinePercent,
      roundsFeeDownToWholeYuan: platform == CommissionPlatform.mihuashi,
    );
  }

  double get serviceFeeAmount => _feeFor(pricedBaseAmount, feeEnabled);

  double get supplementFeeAmount =>
      _feeFor(pricedSupplementAmountValue, supplementFeeEnabled);

  double get deductionFeeAmount =>
      _feeFor(deductionAmount, deductionFeeEnabled);

  double get realIncome => calculateAdjustedIncome(
        basePrice: pricedBaseAmount,
        baseFee: serviceFeeAmount,
        supplementAmount: pricedSupplementAmountValue,
        supplementFee: supplementFeeAmount,
        deductionAmount: deductionAmount,
        deductionFee: deductionFeeAmount,
      );

}

class QueueOrder with CommissionIncome {
  const QueueOrder({
    required this.id,
    required this.platform,
    required this.title,
    required this.clientName,
    required this.deadline,
    required this.nodePresetId,
    required this.nodePresetSnapshot,
    required this.currentNodeId,
    this.currentNodeProgress = 0,
    this.workStarted = false,
    this.price = 0,
    this.feeEnabled = false,
    this.huajiaLoveLevel = HuajiaLoveLevel.none,
    this.onlinePercent = 100,
    this.supplementAmount = 0,
    this.supplementFeeEnabled = false,
    this.supplementPricingEnabled = false,
    this.pricingAdjustments = const <PricingAdjustment>[],
    this.deductionAmount = 0,
    this.deductionFeeEnabled = false,
    this.description = '',
    this.tags = const <String>[],
    this.defaultOrder = 0,
    this.referenceImages = const <OrderReferenceImage>[],
    this.completedAt,
    this.settledAt,
    this.settledIncome,
    this.archiveOutcome,
    this.settlementNodeId,
    this.customRefundAmount,
    this.isArchived = false,
    this.isPinned = false,
  });

  final String id;
  @override
  final CommissionPlatform platform;
  final String title;
  final String clientName;
  final DateTime? deadline;
  final String nodePresetId;
  final NodePreset nodePresetSnapshot;
  final String currentNodeId;

  /// Progress inside the current node, in 10% steps from 0 to 100.
  final int currentNodeProgress;
  final bool workStarted;

  /// Older records lack explicit interaction history; infer from surviving progress.
  bool get hasStarted => workStarted || isCompleted || currentNodeProgress > 0 ||
      (currentNodeId != notStartedNodeId &&
          nodePresetSnapshot.nodes.isNotEmpty &&
          currentNodeId != nodePresetSnapshot.nodes.first.id);

  /// 原始稿价，仅详情页展示。
  @override
  final double price;

  /// 基础稿价是否参与 5% 手续费。
  @override
  final bool feeEnabled;

  /// 画加“真爱永恒”手续费折扣等级。
  @override
  final HuajiaLoveLevel huajiaLoveLevel;

  /// 留档线下时的线上比例。普通平台始终按 100% 参与手续费。
  @override
  final double onlinePercent;

  @override
  final double supplementAmount;
  @override
  final bool supplementFeeEnabled;

  /// Whether proportional pricing presets (×N / ±N%) also apply to the supplement.
  /// Fixed ¥ adjustments never apply to supplements through this switch.
  @override
  final bool supplementPricingEnabled;

  /// Snapshot of the pricing presets applied to this order. Editing the global
  /// preset library later must not silently change an existing order.
  @override
  final List<PricingAdjustment> pricingAdjustments;

  @override
  final double deductionAmount;
  @override
  final bool deductionFeeEnabled;

  final String description;

  /// User-defined labels belong to the order, not to a device's UI state.
  final List<String> tags;

  /// Stable cross-device order used by the default list sort.
  ///
  /// Older records derive this from their timestamp-like entity ID.
  final int defaultOrder;
  int get effectiveDefaultOrder =>
      defaultOrder == 0 ? defaultOrderFromId(id) : defaultOrder;

  final List<OrderReferenceImage> referenceImages;
  final DateTime? completedAt;

  /// Timestamp when income was finalized by manual archive settlement.
  final DateTime? settledAt;

  /// Frozen real-income snapshot captured when the order is archived/settled.
  final double? settledIncome;

  /// Why the order was archived. Null while the order is still active.
  final OrderArchiveOutcome? archiveOutcome;

  /// Final settlement node used when an order is terminated midway.
  final String? settlementNodeId;

  /// Manually negotiated refund amount used for custom termination settlement.
  final double? customRefundAmount;

  final bool isArchived;
  final bool isPinned;

  bool get isCompleted => completedAt != null;

  NodeDefinition get currentNode =>
      currentNodeId == notStartedNodeId
          ? notStartedNode
          : nodePresetSnapshot.nodeById(currentNodeId);

  int get progressPercent => currentNode.progressPercent;

  /// Only archived orders contribute income. Older records use delivery time.
  DateTime? get incomeDate => isArchived ? settledAt ?? completedAt : null;

  double get settlementIncome => settledIncome ?? realIncome;

  NodeDefinition? get settlementNode {
    final nodeId = settlementNodeId;
    if (nodeId == null) return null;
    if (nodeId == notStartedNodeId) return notStartedNode;
    return nodePresetSnapshot.nodeById(nodeId);
  }

  double incomeAtProgress(int progressPercent) {
    final ratio = progressPercent.clamp(0, 100) / 100;
    return realIncome * ratio;
  }

  QueueOrder copyWith({
    CommissionPlatform? platform,
    String? title,
    String? clientName,
    DateTime? deadline,
    bool clearDeadline = false,
    String? nodePresetId,
    NodePreset? nodePresetSnapshot,
    String? currentNodeId,
    int? currentNodeProgress,
    bool? workStarted,
    double? price,
    bool? feeEnabled,
    HuajiaLoveLevel? huajiaLoveLevel,
    double? onlinePercent,
    double? supplementAmount,
    bool? supplementFeeEnabled,
    bool? supplementPricingEnabled,
    List<PricingAdjustment>? pricingAdjustments,
    double? deductionAmount,
    bool? deductionFeeEnabled,
    String? description,
    List<String>? tags,
    int? defaultOrder,
    List<OrderReferenceImage>? referenceImages,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    DateTime? settledAt,
    bool clearSettledAt = false,
    double? settledIncome,
    bool clearSettledIncome = false,
    OrderArchiveOutcome? archiveOutcome,
    bool clearArchiveOutcome = false,
    String? settlementNodeId,
    bool clearSettlementNodeId = false,
    double? customRefundAmount,
    bool clearCustomRefundAmount = false,
    bool? isArchived,
    bool? isPinned,
  }) {
    return QueueOrder(
      id: id,
      platform: platform ?? this.platform,
      title: title ?? this.title,
      clientName: clientName ?? this.clientName,
      deadline: clearDeadline ? null : (deadline ?? this.deadline),
      nodePresetId: nodePresetId ?? this.nodePresetId,
      nodePresetSnapshot: nodePresetSnapshot ?? this.nodePresetSnapshot,
      currentNodeId: currentNodeId ?? this.currentNodeId,
      workStarted: workStarted ?? hasStarted,
      currentNodeProgress:
          (currentNodeProgress ?? this.currentNodeProgress).clamp(0, 100).toInt(),
      price: price ?? this.price,
      feeEnabled: feeEnabled ?? this.feeEnabled,
      huajiaLoveLevel: huajiaLoveLevel ?? this.huajiaLoveLevel,
      onlinePercent: onlinePercent ?? this.onlinePercent,
      supplementAmount: supplementAmount ?? this.supplementAmount,
      supplementFeeEnabled:
          supplementFeeEnabled ?? this.supplementFeeEnabled,
      supplementPricingEnabled:
          supplementPricingEnabled ?? this.supplementPricingEnabled,
      pricingAdjustments: pricingAdjustments ?? this.pricingAdjustments,
      deductionAmount: deductionAmount ?? this.deductionAmount,
      deductionFeeEnabled:
          deductionFeeEnabled ?? this.deductionFeeEnabled,
      description: description ?? this.description,
      tags: tags ?? this.tags,
      defaultOrder: defaultOrder ?? this.defaultOrder,
      referenceImages: referenceImages ?? this.referenceImages,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
      settledAt: clearSettledAt ? null : (settledAt ?? this.settledAt),
      settledIncome:
          clearSettledIncome ? null : (settledIncome ?? this.settledIncome),
      archiveOutcome:
          clearArchiveOutcome ? null : (archiveOutcome ?? this.archiveOutcome),
      settlementNodeId: clearSettlementNodeId
          ? null
          : (settlementNodeId ?? this.settlementNodeId),
      customRefundAmount: clearCustomRefundAmount
          ? null
          : (customRefundAmount ?? this.customRefundAmount),
      isArchived: isArchived ?? this.isArchived,
      isPinned: isPinned ?? this.isPinned,
    );
  }
}


const String urgentOrderTag = '加急';
const List<String> builtInOrderTags = <String>[urgentOrderTag];

bool hasUrgentOrderTag(Iterable<String> values) {
  final target = urgentOrderTag.toLowerCase();
  return values.any((value) => value.trim().toLowerCase() == target);
}

List<String> setUrgentOrderTag(
  Iterable<String> values, {
  required bool enabled,
}) {
  final normalized = normalizeOrderTags(values);
  if (enabled) {
    return hasUrgentOrderTag(normalized)
        ? normalized
        : normalizeOrderTags(<String>[...normalized, urgentOrderTag]);
  }
  return normalizeOrderTags(
    normalized.where(
      (value) => value.trim().toLowerCase() != urgentOrderTag.toLowerCase(),
    ),
  );
}

/// Canonicalize labels while keeping the original display spelling/order.
List<String> normalizeOrderTags(Iterable<String> values) {
  final seen = <String>{};
  final result = <String>[];
  for (final raw in values) {
    final value = raw.trim();
    if (value.isEmpty || !seen.add(value.toLowerCase())) continue;
    result.add(value);
  }
  return List<String>.unmodifiable(result);
}

bool sameReferenceImages(
  List<OrderReferenceImage> left,
  List<OrderReferenceImage> right,
) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    final a = left[index];
    final b = right[index];
    if (a.id != b.id ||
        a.fileName != b.fileName ||
        a.relativePath != b.relativePath ||
        a.addedAt != b.addedAt ||
        a.sizeBytes != b.sizeBytes) {
      return false;
    }
  }
  return true;
}


bool sameNodes(List<NodeDefinition> left, List<NodeDefinition> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    final a = left[index];
    final b = right[index];
    if (a.id != b.id ||
        a.name != b.name ||
        a.iconKey != b.iconKey ||
        a.colorValue != b.colorValue ||
        a.progressPercent != b.progressPercent ||
        a.builtIn != b.builtIn) {
      return false;
    }
  }
  return true;
}


bool sameNodePresetSnapshot(NodePreset left, NodePreset right) =>
    left.id == right.id && left.name == right.name &&
    sameNodes(left.nodes, right.nodes);
