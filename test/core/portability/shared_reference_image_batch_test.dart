import 'dart:math';

import 'package:flutter_app/core/portability/backup_asset_rules.dart';
import 'package:flutter_app/features/orders/data/reference_image_store_common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('failed reference-image batch rolls back completed imports and releases picks', () async {
    final released = <int>[];
    final rolledBack = <String>[];
    var scanned = false;
    await expectLater(
      importReferenceImageBatch<int>(
        picked: [1, 2, 3],
        importOne: (item) async {
          if (item == 2) throw StateError('copy failed');
          return ReferenceImageRules.createMetadata(
            orderId: 'order', name: '$item.png', sizeBytes: 1, random: Random(1),
          );
        },
        rollback: (images) async {
          rolledBack.addAll(images.map((image) => image.fileName));
        },
        afterImport: () async { scanned = true; },
        releasePicked: (item) async { released.add(item); },
      ),
      throwsStateError,
    );
    expect(rolledBack, ['1.png']);
    expect(released, [1, 2, 3]);
    expect(scanned, isFalse);
  });

  test('asset cleanup deduplicates paths and skips unsafe paths and failures', () async {
    const good = 'assets/order-reference-images/order/one.png';
    const failed = 'assets/order-reference-images/order/two.png';
    const last = 'assets/order-reference-images/order/three.png';
    final deleted = <String>[];
    await deleteReferenceAssetBatch(
      paths: [good, good, '../unsafe.png', failed, last],
      validatePath: ReferenceImageRules.validateReferencePath,
      deletePath: (path) async {
        if (path == failed) throw StateError('delete failed');
        deleted.add(path);
      },
    );
    expect(deleted, [good, last]);
    expect(BackupAssetRules.isReferenceAssetPath(good), isTrue);
    expect(() => ReferenceImageRules.validateAssetPath('../unsafe.png'), throwsFormatException);
  });
}
