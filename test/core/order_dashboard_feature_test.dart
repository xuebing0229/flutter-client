import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/core/features/app_feature_store_core.dart';

class MemoryFeatureStore extends AppFeatureStoreCore {
  Map<String, dynamic>? saved;

  @override
  Future<Map<String, dynamic>?> readPersistedJson() async => saved;

  @override
  Future<void> persistJson(Map<String, dynamic> value) async {
    saved = Map.of(value);
  }
}

void main() {
  test('dashboard defaults on, saves visibility, and restores old settings', () async {
    final store = MemoryFeatureStore();
    expect(store.orderDashboard, isTrue);
    await store.setEnabled(AppFeature.orderDashboard, false);
    expect(store.orderDashboard, isFalse);
    final restored = MemoryFeatureStore()..saved = store.saved;
    await restored.load();
    expect(restored.orderDashboard, isFalse);
    await restored.applyJson({'search': true});
    expect(restored.orderDashboard, isTrue);
    store.dispose();
    restored.dispose();
  });
}
