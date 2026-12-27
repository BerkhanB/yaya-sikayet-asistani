import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/storage/consent_memory_repository.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('S-33: ConsentMemoryRepository persists encrypted per-portal approvals and revokes cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    final store = InMemorySecureKvStore();
    final repo = ConsentMemoryRepository(secureStore: store);

    final rec = ConsentApprovalRecord(
      portalId: 'besiktas_bel',
      formType: 'bridge360_v1',
      checkboxKey: 'isKvkk',
      textHash: 'abc-123',
      approvedAt: DateTime(2026, 12, 27),
      labelPreview: 'KVKK Aydınlatma Metni',
    );
    await repo.recordApproval(rec);

    final loaded = await repo.loadAll();
    expect(loaded, hasLength(1));
    expect(loaded.first.compositeKey, 'besiktas_bel|bridge360_v1|isKvkk');
    expect(loaded.first.formattedDate, '27.12.2026');

    final controller = AppController(secureStore: store, consentRepo: repo);
    await controller.initialize();

    // Exact portal + formType returns entry; other portal returns empty!
    final hit = controller.rememberedConsentsFor(
      portalId: 'besiktas_bel',
      formType: 'bridge360_v1',
    );
    expect(hit['isKvkk']?['textHash'], 'abc-123');
    expect(
      controller.rememberedConsentsFor(
        portalId: 'kadikoy_bel',
        formType: 'bridge360_v1',
      ),
      isEmpty,
    );

    // Revoke removes only that entry.
    await controller.revokeConsentApproval(rec.compositeKey);
    expect(controller.consentApprovals, isEmpty);

    // Re-add and verify wipeAllLocalData clears consent records too.
    await controller.recordConsentApproval(rec);
    expect(controller.consentApprovals, hasLength(1));
    await controller.wipeAllLocalData();
    expect(controller.consentApprovals, isEmpty);
    expect(await repo.loadAll(), isEmpty);
  });
}
