const test = require('node:test');
const fs = require('fs');
const path = require('path');
const { initializeTestEnvironment, assertFails, assertSucceeds } = require('@firebase/rules-unit-testing');
const { doc, collection, query, where, orderBy, limit, getDoc, getDocs, setDoc, updateDoc, writeBatch, serverTimestamp, arrayUnion, Timestamp } = require('firebase/firestore');

const replay = JSON.parse(fs.readFileSync(path.join(__dirname, '../../mobile/build/replay.json'), 'utf8'));
let environment;

function decode(value) {
  if (Array.isArray(value)) return value.map(decode);
  if (value === null || typeof value !== 'object') return value;
  if (value.__server) return serverTimestamp();
  if (value.__union) return arrayUnion(...value.__union.map(decode));
  if (value.__millis) return Timestamp.fromMillis(value.__millis);
  return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, decode(v)]));
}

const as = (uid, phone) => environment.authenticatedContext(uid, phone ? { phone_number: phone } : {}).firestore();
const stamp = (uid) => ({ updatedBy: uid, updatedAt: serverTimestamp() });

test.before(async () => {
  environment = await initializeTestEnvironment({
    projectId: 'demo-relief-camp',
    firestore: { rules: fs.readFileSync(path.join(__dirname, '../firestore.rules'), 'utf8'), host: '127.0.0.1', port: 8080 },
  });
  await environment.clearFirestore();
  await environment.withSecurityRulesDisabled(async (context) => {
    for (const [name, data] of Object.entries(replay.seed)) await setDoc(doc(context.firestore(), name), decode(data));
  });
});

test.after(async () => environment.cleanup());

test('the rules accept every read and write the app performs', async () => {
  for (const [index, step] of replay.steps.entries()) {
    const db = as(step.uid, step.phone);
    const label = `step ${index} ${step.name} by ${step.uid}`;
    for (const read of step.reads) {
      await getDoc(doc(db, read)).catch((error) => assert(false, `${label}: read ${read}: ${error.message}`));
    }
    if (!step.writes.length) continue;
    const batch = writeBatch(db);
    for (const write of step.writes) {
      const reference = doc(db, write.path);
      if (write.op === 'set') batch.set(reference, decode(write.data));
      else if (write.op === 'merge') batch.set(reference, decode(write.data), { merge: true });
      else if (write.op === 'update') batch.update(reference, decode(write.data));
      else batch.delete(reference);
    }
    await batch.commit().catch(async (error) => {
      const rejected = [];
      for (const write of step.writes) {
        const single = write.op === 'delete' ? null : setDoc(doc(db, write.path), decode(write.data), { merge: true });
        if (single) await single.catch(() => rejected.push(write.path));
      }
      assert(false, `${label}: ${error.message.slice(0, 200)} candidates: ${rejected.join(', ')}`);
    });
  }
});

function assert(ok, message) {
  if (!ok) throw new Error(message);
}

test('the rules allow the queries the screens make', async () => {
  const [first] = replay.citizenIds;
  const run = (uid, name, ...filters) => assertSucceeds(getDocs(query(collection(as(uid), name), ...filters)));
  await run('vol1', 'camp_members', where('campId', '==', 'c1'));
  await run('vol2', 'camp_members', where('transferRequest.toCampId', '==', 'c2'));
  await run('vol1', 'camp_inventory', where('campId', '==', 'c1'));
  await run('vol1', 'shipments', where('campId', '==', 'c1'));
  await run('vol1', 'shipment_events', where('campId', '==', 'c1'), where('shipmentId', '==', replay.shipmentId));
  await run('vol1', 'supply_requests', where('campId', '==', 'c1'));
  await run('vol1', 'citizen_requests', where('campId', '==', 'c1'));
  await run('vol1', 'distributions', where('campId', '==', 'c1'));
  await run('vol1', 'citizen_directory', where('nameLower', '>=', 'a'), limit(20));
  await run('vol1', 'notifications', where('audience', 'in', ['uid:vol1', 'role:volunteer', 'camp:c1']), orderBy('createdAt', 'desc'));
  await run('mgr', 'shipments', where('godownId', 'in', ['g1']));
  await run('mgr', 'stock_batches', where('godownId', 'in', ['g1']));
  await run('mgr', 'stock_transactions', where('godownId', 'in', ['g1']), orderBy('createdAt', 'desc'));
  await run('mgr', 'allocations', where('godownId', 'in', ['g1']));
  await run('mgr', 'allocation_items', where('status', '==', 'reserved'));
  await run('mgr', 'supply_requests');
  await run('officer', 'citizens', where('localBodyId', 'in', ['lb1']));
  await run('officer', 'citizen_health', where('localBodyId', 'in', ['lb1']));
  await run('officer', 'households', where('localBodyId', 'in', ['lb1']));
  await run('officer', 'camp_members', where('citizenId', '==', first), where('localBodyId', '==', 'lb1'));
  await run('admin', 'audit_logs');
  await run('admin', 'users', where('role', '==', 'volunteer'));
  const household = (await getDoc(doc(as('admin'), `citizens/${first}`))).data().householdId;
  await run('phone-user', 'citizens', where('householdId', '==', household));
  await run('phone-user', 'distributions', where('citizenId', '==', first));
  await run('phone-user', 'distributions', where('householdId', '==', household));
  await run('phone-user', 'camp_members', where('citizenId', '==', first));
  await run('phone-user', 'citizen_requests', where('submittedBy', '==', 'phone-user'));
  await run('phone-user', 'notifications', where('audience', 'in', ['uid:phone-user', 'role:citizen', `citizen:${first}`, `household:${household}`, 'members:c1']), orderBy('createdAt', 'desc'));
});

test('the rules allow the writes the screens make directly', async () => {
  const create = (uid, name, data) => assertSucceeds(setDoc(doc(as(uid), name), { status: 'active', ...data, ...stamp(uid), createdAt: serverTimestamp(), createdBy: uid }));
  const edit = (uid, name, data) => assertSucceeds(updateDoc(doc(as(uid), name), { status: 'active', ...data, ...stamp(uid) }));
  for (const name of ['districts/d1', 'blocks/b1', 'local_bodies/l1', 'wards/w1', 'godowns/g9', 'priority_settings/current', 'app_settings/a1']) {
    await create('admin', name, { name: 'x' });
    await edit('admin', name, { name: 'y' });
  }
  await create('admin', 'camps/c9', { name: 'x', occupancy: 0, maxCapacity: 5 });
  await edit('admin', 'camps/c9', { name: 'y', maxCapacity: 8 });
  await create('admin', 'items/dal', { name: 'Dal', unit: 'g', packageSize: 500 });
  await edit('mgr', 'items/dal', { name: 'Toor dal', minStock: 10 });
  await create('admin', 'nutrition_rules/n1', { itemId: 'dal', dailyRequirement: 50 });
  await edit('admin', 'nutrition_rules/n1', { dailyRequirement: 60 });
  await edit('phone-user', 'users/phone-user', { phone: '+919876543210', address: 'New', emergencyContact: '1' });
  const note = (await getDocs(query(collection(as('vol1'), 'notifications'), where('audience', '==', 'camp:c1'), limit(1)))).docs[0];
  await assertSucceeds(updateDoc(note.ref, { readBy: arrayUnion('vol1') }));
});

test('the rules block abuse', async () => {
  const [first, second] = replay.citizenIds;
  const read = (uid, name) => getDoc(doc(as(uid), name));
  await assertFails(read('mgr', `citizens/${first}`));
  await assertFails(read('mgr', `citizen_health/${first}`));
  await assertFails(read('vol1', `citizens/${first}`));
  await assertFails(read('vol1', `citizen_private/${first}`));
  await assertFails(getDocs(collection(as('vol1'), 'citizen_health')));
  await assertFails(read('nobody', 'camps/c1'));
  await assertFails(setDoc(doc(as('nobody'), 'users/nobody'), { role: 'admin', status: 'active', ...stamp('nobody') }));
  await assertFails(updateDoc(doc(as('vol1'), 'users/vol1'), { role: 'admin', ...stamp('vol1') }));
  await assertFails(updateDoc(doc(as('vol1'), 'users/vol1'), { campId: 'c2', ...stamp('vol1') }));
  await assertFails(updateDoc(doc(as('admin'), 'users/admin'), { role: 'officer', ...stamp('admin') }));
  await assertFails(updateDoc(doc(as('vol1'), 'camps/c1'), { maxCapacity: 999, ...stamp('vol1') }));
  await assertFails(updateDoc(doc(as('vol1'), 'camps/c1'), { occupancy: 999, ...stamp('vol1') }));
  await assertFails(updateDoc(doc(as('vol1'), `stock_batches/${replay.batchId}`), { available: 999999, ...stamp('vol1') }));
  await assertFails(updateDoc(doc(as('mgr'), `stock_batches/${replay.batchId}`), { available: -1000, ...stamp('mgr') }));
  await assertFails(updateDoc(doc(as('mgr'), `stock_batches/${replay.batchId}`), { available: 999000, ...stamp('mgr') }));
  await assertFails(updateDoc(doc(as('mgr'), `shipments/${replay.shipmentId}`), { status: 'dispatched', ...stamp('mgr') }));
  await assertFails(updateDoc(doc(as('vol2'), 'camp_inventory/c1_rice'), { quantity: 1, ...stamp('vol2') }));
  await assertFails(updateDoc(doc(as('vol1'), 'camp_inventory/c1_rice'), { quantity: -5, ...stamp('vol1') }));
  await assertFails(updateDoc(doc(as('admin'), 'audit_logs/forged'), { action: 'x' }));
  await assertFails(read('phone-user', `citizen_health/${second}`));
  await assertFails(updateDoc(doc(as('phone-user'), `citizens/${first}`), { fullName: 'Changed', ...stamp('phone-user') }));
  const intruder = as('intruder', '+910000000000');
  const batch = writeBatch(intruder);
  batch.set(doc(intruder, 'users/intruder'), { role: 'citizen', name: 'x', citizenId: second, dob: '1990-05-20', status: 'active', ...stamp('intruder') });
  batch.update(doc(intruder, `citizens/${second}`), { accountUid: 'intruder', ...stamp('intruder') });
  await assertFails(batch.commit());
  await assertSucceeds(updateDoc(doc(as('vol1'), 'users/vol1'), { phone: '9000000000', ...stamp('vol1') }));
  await environment.withSecurityRulesDisabled(async (context) => updateDoc(doc(context.firestore(), 'users/vol2'), { status: 'inactive' }));
  await assertFails(read('vol2', 'camps/c1'));
});

test('only the seeder account can bulk replace data', async () => {
  const names = ['users', 'citizens', 'citizen_directory', 'camp_members', 'camp_demand_summaries', 'shipments', 'stock_batches', 'notifications', 'audit_logs', 'idempotency'];
  const fill = (db, remove) => {
    const batch = writeBatch(db);
    for (let n = 0; n < 400; n++) {
      const reference = doc(db, names[n % names.length], `bulk${n}`);
      if (remove) batch.delete(reference);
      else batch.set(reference, { status: 'active' });
    }
    return batch.commit();
  };
  const seeder = environment.authenticatedContext('seed-uid', { email: 'seeder@relifcamp.app' }).firestore();
  const other = environment.authenticatedContext('other-uid', { email: 'someone@example.org' }).firestore();
  await assertFails(fill(other, false));
  await assertSucceeds(fill(seeder, false));
  await assertSucceeds(getDocs(collection(seeder, 'citizens')));
  await assertFails(getDocs(collection(other, 'citizens')));
  await assertSucceeds(fill(seeder, true));
});
