const crypto = require('crypto');

const PROJECT = process.env.GCLOUD_PROJECT || 'demo-relief-camp';
if (!PROJECT.startsWith('demo-')) throw new Error('The seed script only runs against a demo- project on the Emulator Suite');
process.env.GCLOUD_PROJECT = PROJECT;
process.env.FIRESTORE_EMULATOR_HOST ||= '127.0.0.1:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST ||= '127.0.0.1:9099';

const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');

initializeApp({ projectId: PROJECT });
const db = getFirestore();

let state = 20260101;
const random = () => {
  state = (state * 1103515245 + 12345) % 2147483648;
  return state / 2147483648;
};
const integer = (min, max) => min + Math.floor(random() * (max - min + 1));
const choose = (list) => list[integer(0, list.length - 1)];
const day = (offset) => new Date(Date.now() + offset * 86400000).toISOString().slice(0, 10);
const ago = (days) => Timestamp.fromMillis(Date.now() - days * 86400000);
const pad = (n, size = 3) => String(n).padStart(size, '0');
const stamp = (status, days = 0) => ({ status, createdAt: ago(days), createdBy: 'seed', updatedAt: ago(days), updatedBy: 'seed' });

const digest = (value) => crypto.createHash('sha256').update(value).digest('hex').slice(0, 40);
const normalise = (value) => value.toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');

function ageCategory(dob) {
  const birth = new Date(dob);
  const now = new Date();
  let age = now.getUTCFullYear() - birth.getUTCFullYear();
  if (now.getUTCMonth() < birth.getUTCMonth() || (now.getUTCMonth() === birth.getUTCMonth() && now.getUTCDate() < birth.getUTCDate())) age--;
  const limits = [[1, 'infant'], [3, 'toddler'], [6, 'preschool'], [13, 'child'], [18, 'adolescent'], [60, 'adult']];
  return limits.find(([limit]) => age < limit)?.[1] ?? 'senior';
}

function memberRecord(person, health, extra) {
  const flags = [
    health.pregnant && 'pregnant', health.lactating && 'lactating', health.conditions.includes('diabetes') && 'diabetic',
    health.disability && 'disability', health.conditions.length > 0 && 'chronic',
    (health.restrictions.length > 0 || health.allergies.length > 0 || health.specialNutrition) && 'specialDiet',
  ].filter(Boolean);
  return {
    name: person.fullName, dob: person.dob, ageCategory: ageCategory(person.dob), gender: person.gender,
    phone: person.phone ? `******${person.phone.slice(-4)}` : '', flags, restrictions: health.restrictions,
    allergies: health.allergies, mobility: health.mobility, localBodyId: person.localBodyId, transferRequest: null, ...extra,
  };
}

function directoryEntry(person, householdId, campId, memberId) {
  return {
    fullName: person.fullName, nameLower: person.fullName.toLowerCase(), dob: person.dob, gender: person.gender,
    phoneHash: person.phone ? digest(`phone|${person.phone}`) : '', phoneLast4: person.phone.slice(-4), referenceHash: '',
    householdId, localBodyId: person.localBodyId, wardId: person.wardId, currentCampId: campId, currentMemberId: memberId,
    ...stamp('verified', 30),
  };
}

function campSummary(campId, members, lines) {
  const cohorts = new Map();
  for (const member of members) {
    const cohort = { ageCategory: member.ageCategory, flags: [...member.flags].sort(), restrictions: [...member.restrictions].sort(), allergies: [...member.allergies].sort() };
    const key = JSON.stringify(Object.values(cohort));
    cohorts.set(key, { ...cohort, count: (cohorts.get(key)?.count ?? 0) + 1 });
  }
  const incoming = {};
  for (const line of lines) incoming[line.itemId] = (incoming[line.itemId] ?? 0) + line.quantity;
  return {
    campId, population: members.length, vulnerable: members.filter((m) => m.flags.length).length, provisional: 0,
    cohorts: [...cohorts.values()], admissionTimes: members.map((m) => m.admittedMillis).filter((t) => t >= Date.now() - 86400000),
    incoming, version: 1, ...stamp('current'),
  };
}

let batch = db.batch();
let pending = 0;
async function write(path, data) {
  batch.set(db.doc(path), data);
  if (++pending === 400) await flush();
}
async function flush() {
  if (pending) await batch.commit();
  batch = db.batch();
  pending = 0;
}

async function account(uid, identity, role, profile) {
  await getAuth().deleteUser(uid).catch(() => {});
  await getAuth().createUser({ uid, ...identity });
  await write(`users/${uid}`, { role, localBodyIds: [], godownIds: [], campId: null, ...profile, ...stamp('active') });
}

const items = [
  ['rice', 'Rice', 'grains', 'g', 25000, [], 300], ['wheat', 'Wheat flour', 'grains', 'g', 5000, ['gluten'], 100],
  ['rava', 'Rava', 'grains', 'g', 1000, ['gluten'], 0], ['flakes', 'Rice flakes', 'grains', 'g', 1000, [], 60],
  ['greengram', 'Green gram', 'pulses', 'g', 1000, [], 60], ['toor', 'Toor dal', 'pulses', 'g', 1000, [], 50],
  ['chickpea', 'Chickpeas', 'pulses', 'g', 1000, [], 0], ['potato', 'Potato', 'vegetables', 'g', 10000, [], 100],
  ['onion', 'Onion', 'vegetables', 'g', 10000, [], 50], ['tomato', 'Tomato', 'vegetables', 'g', 5000, [], 0],
  ['banana', 'Banana', 'fruits', 'pcs', 50, [], 1], ['apple', 'Apple', 'fruits', 'pcs', 50, [], 0],
  ['milk', 'UHT milk', 'dairy', 'ml', 1000, ['dairy'], 200], ['milkpowder', 'Milk powder', 'dairy', 'g', 500, ['dairy'], 0],
  ['biscuit', 'Biscuit packets', 'packaged', 'pcs', 24, ['gluten'], 1], ['bread', 'Bread packets', 'packaged', 'pcs', 10, ['gluten'], 0],
  ['water', 'Drinking water', 'water', 'ml', 20000, [], 3000], ['infantfood', 'Infant cereal', 'infant', 'g', 300, ['dairy'], 60],
  ['supplement', 'Maternal supplement mix', 'supplementary', 'g', 500, [], 100], ['ragi', 'Ragi porridge mix', 'supplementary', 'g', 500, [], 50],
  ['soap', 'Soap bars', 'hygiene', 'pcs', 12, [], 0], ['sanitary', 'Sanitary pad packs', 'hygiene', 'pcs', 10, [], 0],
  ['toothpaste', 'Toothpaste tubes', 'hygiene', 'pcs', 12, [], 0], ['blanket', 'Blankets', 'other', 'pcs', 10, [], 0],
  ['mat', 'Sleeping mats', 'other', 'pcs', 10, [], 0],
];
const ruleExtras = {
  infantfood: { ageCategories: ['infant'] },
  supplement: { requiredFlags: ['pregnant', 'lactating'] },
  ragi: { ageCategories: ['toddler', 'preschool', 'child', 'senior'] },
  milk: { ageCategories: ['toddler', 'preschool', 'child', 'adolescent', 'senior'] },
  rice: { excludedFlags: [], ageCategories: ['preschool', 'child', 'adolescent', 'adult', 'senior'] },
  biscuit: { excludedFlags: ['diabetic'] },
};

async function main() {
  const password = process.env.SEED_PASSWORD || `Demo-${crypto.randomBytes(6).toString('base64url')}`;

  const districts = ['Ernakulam', 'Thrissur', 'Alappuzha'];
  for (const [i, name] of districts.entries()) await write(`districts/d${i + 1}`, { name, state: 'Kerala', ...stamp('active') });
  const blocks = ['Aluva', 'Paravur', 'Chalakudy', 'Kuttanad', 'Ambalappuzha'];
  const blockDistrict = [0, 0, 1, 2, 2];
  for (const [i, name] of blocks.entries()) await write(`blocks/b${i + 1}`, { name, district: districts[blockDistrict[i]], ...stamp('active') });
  const places = ['Kadungalloor', 'Chengamanad', 'Kottuvally', 'Ezhikkara', 'Kodassery', 'Meloor', 'Kainakary', 'Champakkulam', 'Purakkad', 'Ambalappuzha North'];
  const localBodies = places.map((name, i) => ({ id: `lb${i + 1}`, name, block: blocks[Math.floor(i / 2)], district: districts[blockDistrict[Math.floor(i / 2)]] }));
  for (const [i, body] of localBodies.entries()) {
    await write(`local_bodies/${body.id}`, {
      name: body.name, type: i === 9 ? 'municipality' : 'grama_panchayat', district: body.district, block: body.block,
      address: `${body.name} office`, contact: `04842${pad(i, 5)}`, officerName: `Officer ${(i % 3) + 1}`,
      latitude: 9.5 + i * 0.07, longitude: 76.3 + i * 0.02, ...stamp('active'),
    });
    for (let w = 1; w <= 3; w++) await write(`wards/${body.id}-w${w}`, { name: `Ward ${w}`, number: w, localBodyId: body.id, ...stamp('active') });
  }

  const campNames = ['Government HSS Camp', 'Town Hall Camp', 'St Mary School Camp', 'Community Centre Camp', 'College Auditorium Camp'];
  const camps = campNames.map((name, i) => ({ id: `camp${i + 1}`, name, body: localBodies[i * 2], occupancy: 0 }));

  const godowns = [{ id: 'godown1', name: 'Central Relief Godown' }, { id: 'godown2', name: 'South Zone Godown' }];
  for (const [i, godown] of godowns.entries()) {
    await write(`godowns/${godown.id}`, {
      name: godown.name, address: 'Depot road', district: districts[i], localBodyId: localBodies[i * 6].id, contact: '0484200000',
      latitude: 9.9 + i * 0.1, longitude: 76.3, storageCapacity: 100000, managerId: `manager${i + 1}`, managerName: `Godown Manager ${i + 1}`, ...stamp('active'),
    });
  }

  await account('admin1', { email: 'admin@demo.test', password }, 'admin', { name: 'Administrator', email: 'admin@demo.test', phone: '9000000100' });
  const officerBodies = [['lb1', 'lb2', 'lb3', 'lb4'], ['lb5', 'lb6', 'lb7'], ['lb8', 'lb9', 'lb10']];
  for (let i = 1; i <= 3; i++) {
    await account(`officer${i}`, { email: `officer${i}@demo.test`, password }, 'officer', { name: `Officer ${i}`, email: `officer${i}@demo.test`, phone: `900000020${i}`, localBodyIds: officerBodies[i - 1] });
  }
  const contacts = camps.map(() => []);
  for (let i = 1; i <= 10; i++) {
    const camp = (i - 1) % 5;
    const profile = { name: `Volunteer ${i}`, email: `volunteer${i}@demo.test`, phone: `90000003${pad(i, 2)}`, campId: camps[camp].id, address: 'Local resident', emergencyContact: '9000000999', joiningDate: day(-60) };
    contacts[camp].push({ name: profile.name, phone: profile.phone });
    await account(`volunteer${i}`, { email: profile.email, password }, 'volunteer', profile);
    await write(`camp_assignments/volunteer${i}`, { volunteerId: `volunteer${i}`, volunteerName: profile.name, campId: profile.campId, history: [], ...stamp('active') });
  }
  for (let i = 1; i <= 2; i++) {
    await account(`manager${i}`, { email: `manager${i}@demo.test`, password }, 'godown_manager', { name: `Godown Manager ${i}`, email: `manager${i}@demo.test`, phone: `900000040${i}`, godownIds: [`godown${i}`] });
  }

  const first = ['Anu', 'Biju', 'Deepa', 'Faisal', 'Gita', 'Hari', 'Jaya', 'Kiran', 'Latha', 'Manu', 'Neethu', 'Omana', 'Priya', 'Rahim', 'Sini', 'Thomas', 'Usha', 'Vinod'];
  const last = ['Nair', 'Menon', 'Joseph', 'Kurian', 'Basheer', 'Pillai', 'Varghese', 'Das', 'Kumar', 'Mathew'];
  const citizens = [];
  for (let h = 1; h <= 100; h++) {
    const householdId = `HH-DEMO${pad(h)}`;
    const body = localBodies[(h - 1) % 10];
    const wardId = `${body.id}-w${((h - 1) % 3) + 1}`;
    const surname = choose(last);
    const memberIds = [];
    for (let m = 0; m < 5; m++) {
      const number = citizens.length + 1;
      const id = `CIT-DEMO${pad(number, 4)}`;
      const age = m === 0 ? integer(30, 70) : number % 29 === 0 ? 0 : number % 11 === 0 ? integer(62, 88) : integer(1, 55);
      const gender = m === 1 ? 'female' : choose(['female', 'male']);
      const person = {
        fullName: `${choose(first)} ${surname}`, dob: `${new Date().getUTCFullYear() - age - 1}-${pad(integer(1, 12), 2)}-${pad(integer(1, 28), 2)}`,
        gender, phone: m === 0 ? `9${pad(number, 9)}` : '', localBodyId: body.id, wardId,
      };
      const adultWoman = gender === 'female' && age >= 19 && age <= 40;
      const conditions = age > 45 && random() < 0.35 ? [choose(['diabetes', 'hypertension', 'cardiac', 'kidney', 'respiratory'])] : [];
      const health = {
        pregnant: adultWoman && random() < 0.12, lactating: adultWoman && random() < 0.1, disability: random() < 0.04, mobility: age > 75,
        conditions, allergies: random() < 0.05 ? [choose(['dairy', 'nuts', 'gluten'])] : [],
        restrictions: random() < 0.12 ? ['vegetarian'] : [], specialNutrition: '', notes: '',
      };
      citizens.push({ id, householdId, ...person, health });
      memberIds.push(id);
      await write(`identity_keys/${digest(`person|${normalise(person.fullName)}|${person.dob}`)}`, { citizenIds: [id], ...stamp('active') });
      await write(`citizen_private/${id}`, { govIdType: 'none', govIdRef: '', maskedAadhaar: `XXXX-XXXX-${pad(number, 4)}`, altPhone: '', emergencyContact: '9000000999', bloodGroup: choose(['A+', 'B+', 'O+', 'AB+']), localBodyId: body.id, householdId, ...stamp('verified') });
      await write(`citizen_health/${id}`, { ...health, localBodyId: body.id, householdId, ...stamp('verified') });
    }
    await write(`households/${householdId}`, { localBodyId: body.id, wardId, headName: citizens[citizens.length - 5].fullName, memberIds, memberCount: 5, ...stamp('active') });
  }

  const members = [];
  const openLines = [];
  for (const [index, citizen] of citizens.entries()) {
    const { id, health, ...person } = citizen;
    const body = localBodies.find((b) => b.id === person.localBodyId);
    const camp = index < 300 ? camps[Math.min(Math.floor(index / 25) % 7, 4)] : undefined;
    const memberId = camp ? `member-${id}` : null;
    const admittedDays = index % 17 === 0 ? 0.2 : integer(2, 9);
    await write(`citizens/${id}`, {
      ...person, nameLower: person.fullName.toLowerCase(), phoneDigits: person.phone, relationship: index % 5 === 0 ? 'Self' : 'Family member',
      district: body.district, block: body.block, houseName: `House ${Math.floor(index / 5) + 1}`, address: `${body.name}, ${body.district}`,
      currentCampId: camp?.id ?? null, currentMemberId: memberId, accountUid: index === 0 ? 'citizen1' : null, ...stamp('verified', 30),
    });
    await write(`citizen_directory/${id}`, directoryEntry(person, person.householdId, camp?.id ?? null, memberId));
    if (camp) {
      camp.occupancy++;
      const member = {
        ...memberRecord(person, health, { citizenId: id, householdId: person.householdId, provisional: false, admissionReason: 'Flood displacement', lockKey: id }),
        campId: camp.id, campName: camp.name, admittedAt: ago(admittedDays), admittedMillis: ago(admittedDays).toMillis(), registeredBy: 'seed', ...stamp('active', admittedDays),
      };
      members.push(member);
      await write(`camp_members/${memberId}`, member);
      await write(`active_admissions/${id}`, { memberId, campId: camp.id, ...stamp('active') });
    }
  }
  await account('citizen1', { phoneNumber: '+919000000001' }, 'citizen', { name: citizens[0].fullName, phone: '+919000000001', citizenId: citizens[0].id, dob: citizens[0].dob });
  await write(`citizen_directory/${citizens[0].id}`, directoryEntry({ ...citizens[0], phone: '9000000001' }, citizens[0].householdId, 'camp1', `member-${citizens[0].id}`));
  await write(`citizens/${citizens[0].id}`, {
    ...(({ id, health, ...rest }) => rest)(citizens[0]), nameLower: citizens[0].fullName.toLowerCase(), phone: '9000000001', phoneDigits: '9000000001',
    district: localBodies[0].district, block: localBodies[0].block, address: localBodies[0].name, relationship: 'Self',
    currentCampId: 'camp1', currentMemberId: `member-${citizens[0].id}`, accountUid: 'citizen1', ...stamp('verified', 30),
  });

  for (const [i, camp] of camps.entries()) {
    await write(`camps/${camp.id}`, {
      name: camp.name, registrationNumber: `RC-2026-${pad(i + 1)}`, district: camp.body.district, block: camp.body.block,
      localBodyId: camp.body.id, localBodyIds: [camp.body.id, localBodies[i * 2 + 1].id], wardIds: [`${camp.body.id}-w1`],
      address: `${camp.name}, ${camp.body.name}`, latitude: 9.55 + i * 0.1, longitude: 76.4, contact: `04842100${pad(i)}`,
      coordinator: `Volunteer ${i + 1}`, maxCapacity: camp.occupancy + 60, occupancy: camp.occupancy, openingDate: day(-10), closingDate: day(30),
      facilities: ['water', 'electricity', 'toilets', 'kitchen', 'sleeping'], volunteerContacts: contacts[i], ...stamp('active', 10),
    });
  }

  for (const [id, name, category, unit, packageSize, allergens, daily] of items) {
    const suitableFor = ['vegetarian', 'vegan', 'lowSugar', 'lowSalt', 'glutenFree'].filter(
      (r) => !(allergens.includes('gluten') && r === 'glutenFree') && !(allergens.includes('dairy') && r === 'vegan') && !(id === 'biscuit' && r === 'lowSugar'),
    );
    await write(`items/${id}`, {
      name, category, unit, packageSize, minStock: packageSize * 10, allergens, suitableFor, description: `${name} for relief distribution`,
      storage: 'Dry, covered storage', nutrition: 'Demonstration values only', perishable: !['hygiene', 'other'].includes(category), ...stamp('active'),
    });
    if (daily > 0) {
      await write(`nutrition_rules/${id}`, {
        itemId: id, category, unit, dailyRequirement: daily, ageCategories: [], requiredFlags: [], excludedFlags: [],
        ...(ruleExtras[id] || {}), version: 1, approved: true, ...stamp('approved'),
      });
    }
  }

  const stock = [];
  for (let n = 0; n < 50; n++) {
    const [id, name, category, unit, packageSize] = items[n % 25];
    const packages = id === 'rice' ? integer(60, 120) : integer(80, 300);
    const perishable = !['hygiene', 'other'].includes(category);
    stock.push({
      id: `batch${pad(n + 1)}`, itemId: id, itemName: name, unit, packageSize, godownId: godowns[Math.floor(n / 25)].id,
      quantity: packages * packageSize, available: packages * packageSize, reserved: 0, manufacturingDate: day(-60),
      expiryDate: perishable ? day(n % 23 === 0 ? -2 : integer(20, 300)) : '', receivedDate: day(-integer(3, 20)),
      supplier: choose(['District supply office', 'Care Trust', 'Public collection']), source: choose(['government', 'ngo', 'public', 'purchased']), remarks: '',
    });
  }

  const staple = ['rice', 'greengram', 'water', 'milk', 'toor'];
  let shipmentNumber = 0;
  for (let n = 0; n < 20; n++) {
    const camp = camps[n % 5];
    const source = stock[staple.map((id) => items.findIndex((i) => i[0] === id))[n % 5]];
    const stage = n < 10 ? 'received' : ['reserved', 'packing', 'packed', 'dispatched', 'in_transit'][n - 10] ?? 'unshipped';
    const quantity = source.packageSize * integer(2, 6);
    const allocationId = `alloc${pad(n + 1)}`;
    const shipmentId = stage === 'unshipped' ? null : `ship${pad(++shipmentNumber)}`;
    const itemStatus = stage === 'received' ? 'received' : ['dispatched', 'in_transit'].includes(stage) ? 'dispatched' : 'reserved';
    const days = stage === 'received' ? 12 - n : 1;
    const pick = { batchId: source.id, quantity, expiryDate: source.expiryDate };
    if (itemStatus === 'reserved') {
      source.available -= quantity;
      source.reserved += quantity;
    } else {
      source.quantity -= quantity;
      source.available -= quantity;
    }
    const line = { allocationId, godownId: source.godownId, campId: camp.id, campName: camp.name, itemId: source.itemId, itemName: source.itemName, unit: source.unit, packageSize: source.packageSize, quantity, recommended: quantity, score: integer(30, 80), explanation: 'Historical demonstration allocation', overrideReason: '', batches: [pick], shipmentId };
    if (itemStatus !== 'received') openLines.push(line);
    await write(`allocation_items/${allocationId}-line`, { ...line, ...stamp(itemStatus, days) });
    await write(`allocations/${allocationId}`, { godownId: source.godownId, godownName: godowns[source.godownId === 'godown1' ? 0 : 1].name, campIds: [camp.id], periodDays: 3, expectedDelivery: day(2 - days), method: 'baseline', modelVersion: '1.0.0', decisions: [{ ...line, batches: null }], ...stamp('approved', days) });
    if (shipmentId) {
      await write(`shipments/${shipmentId}`, {
        allocationId, campId: camp.id, campName: camp.name, godownId: source.godownId, godownName: godowns[source.godownId === 'godown1' ? 0 : 1].name,
        vehicleNumber: `KL07AB${1000 + n}`, driverName: `Driver ${n + 1}`, driverContact: '9000000888', expectedArrival: day(2 - days), dispatchDate: itemStatus === 'reserved' ? null : ago(days),
        items: [{ allocationItemId: `${allocationId}-line`, itemId: source.itemId, name: source.itemName, unit: source.unit, packageSize: source.packageSize, allocated: quantity, packed: quantity, ...(stage === 'received' ? { received: quantity, missing: 0, damaged: 0 } : {}), batches: [pick] }],
        ...stamp(stage, days),
      });
      const stages = ['requested', 'approved', 'reserved', 'packing', 'packed', 'dispatched', 'in_transit', 'arrived', 'received'];
      for (const [s, name] of stages.slice(0, stages.indexOf(stage) + 1).entries()) {
        await write(`shipment_events/${shipmentId}-${s}`, { shipmentId, campId: camp.id, godownId: source.godownId, stage: name, location: s < 6 ? 'Godown' : camp.name, notes: '', photoUrl: '', updatedByName: 'Seed', timestamp: ago(days - s * 0.02), ...stamp(name, days) });
      }
    }
  }
  for (const source of stock) {
    const { id, ...data } = source;
    await write(`stock_batches/${id}`, { ...data, ...stamp('active') });
    await write(`stock_transactions/add-${id}`, { godownId: data.godownId, itemId: data.itemId, itemName: data.itemName, unit: data.unit, batchId: id, type: 'add', quantity: data.quantity, remarks: 'Opening stock', ...stamp('recorded', 20) });
  }

  for (const [i, camp] of camps.entries()) {
    for (const id of staple) {
      const item = items.find((x) => x[0] === id);
      await write(`camp_inventory/${camp.id}_${id}`, { campId: camp.id, itemId: id, itemName: item[1], unit: item[3], quantity: item[4] * integer(0, 3), lastDeliveryAt: ago(i), ...stamp('current') });
      for (let d = 1; d <= 90; d++) {
        await write(`demand_history/${camp.id}-${id}-${d}`, { campId: camp.id, itemId: id, consumed: item[6] * integer(30, 60), date: day(-d), synthetic: true, ...stamp('recorded', d) });
      }
    }
  }

  for (let n = 0; n < 30; n++) {
    const camp = camps[n % 5];
    const item = items.find((x) => x[0] === staple[n % staple.length]);
    const open = n < 8;
    const quantity = item[4] * integer(3, 10);
    await write(`supply_requests/sr${pad(n + 1)}`, {
      campId: camp.id, campName: camp.name, urgency: ['normal', 'high', 'critical'][n % 3], requiredBy: day(open ? 3 : -n), reason: 'Stock running low', notes: '',
      itemIds: [item[0]], items: [{ itemId: item[0], name: item[1], unit: item[3], quantity, available: 0, allocated: open ? 0 : quantity, received: open ? 0 : quantity }],
      ...stamp(open ? 'pending' : 'fulfilled', open ? 1 : n),
    });
  }

  for (let n = 0; n < 20; n++) {
    const citizen = citizens[n % 5];
    await write(`distributions/dist${pad(n + 1)}`, {
      campId: 'camp1', campName: camps[0].name, memberId: `member-${citizen.id}`, recipientName: citizen.fullName, citizenId: citizen.id,
      householdId: citizen.householdId, itemId: 'rice', itemName: 'Rice', unit: 'g', quantity: 300, type: 'individual', remarks: '', distributedAt: ago(n / 4), ...stamp('distributed', n / 4),
    });
  }

  await write('priority_settings/current', { shortageSeverity: 0.35, vulnerableUnmetNeed: 0.25, requestUrgency: 0.2, timeSinceDelivery: 0.1, populationDemand: 0.1, ...stamp('active') });
  await write('model_metadata/1.0.0', { version: '1.0.0', ...stamp('approved') });
  await write('app_settings/general', { name: 'Relief Camp Management', ...stamp('active') });
  await flush();
  for (const camp of camps) {
    await write(`camp_demand_summaries/${camp.id}`, campSummary(camp.id, members.filter((m) => m.campId === camp.id), openLines.filter((l) => l.campId === camp.id)));
  }
  await flush();
  await db.collection('audit_logs').add({ action: 'seed', target: 'database', details: {}, createdAt: FieldValue.serverTimestamp(), createdBy: 'seed', status: 'recorded' });

  console.log(`Seeded ${citizens.length} citizens, ${camps.length} camps, ${stock.length} batches.`);
  console.log('Staff: admin@demo.test, officer1@demo.test, volunteer1@demo.test, manager1@demo.test');
  console.log(`Staff password: ${password}`);
  console.log('Citizen: phone +919000000001 (the OTP appears in the Auth emulator log)');
}

main().then(() => process.exit(0), (error) => { console.error(error); process.exit(1); });
