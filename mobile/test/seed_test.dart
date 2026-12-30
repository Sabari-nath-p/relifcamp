import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relief_camp/services/seed_service.dart';

void main() {
  final db = FakeFirebaseFirestore();
  final service = SeedService(db, (email, password) async => 'uid-${email.split('@').first}');

  Future<int> size(String name) async => (await db.collection(name).get()).size;

  test('seeding the admin twice keeps one profile', () async {
    await service.seedAdmin();
    await service.seedAdmin();
    expect(await size('users'), 1);
    expect((await db.doc('users/uid-admin').get()).get('role'), 'admin');
  });

  test('loading demo data replaces what was there', () async {
    await db.doc('camps/leftover').set({'name': 'Old'});
    await service.loadDemoData();
    final result = await service.loadDemoData();
    expect((await db.doc('camps/leftover').get()).exists, false);
    expect(await size('users'), 16);
    expect(await size('citizens'), 500);
    expect(await size('camps'), 5);
    expect(await size('items'), 25);
    expect(await size('stock_batches'), 50);
    expect(await size('supply_requests'), 30);
    expect(await size('allocations'), 20);
    expect(await size('shipments'), 15);
    expect((await db.doc('citizens/${result.citizenId}').get()).get('phoneDigits'), '9000000001');
    for (final batch in (await db.collection('stock_batches').get()).docs) {
      expect(batch['quantity'], batch['available'] + batch['reserved']);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
