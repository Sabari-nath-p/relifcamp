const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');

const [email, name] = process.argv.slice(2);
const password = process.env.ADMIN_PASSWORD;

if (!email || !name || !password || password.length < 8) {
  console.error('Usage: ADMIN_PASSWORD=<8+ characters> GCLOUD_PROJECT=<id> node scripts/create_admin.js <email> "<name>"');
  process.exit(1);
}

initializeApp();
const db = getFirestore();
const stamp = (status) => ({ status, createdAt: FieldValue.serverTimestamp(), createdBy: 'bootstrap', updatedAt: FieldValue.serverTimestamp(), updatedBy: 'bootstrap' });

async function main() {
  const existing = await getAuth().getUserByEmail(email).catch(() => null);
  const user = existing ?? (await getAuth().createUser({ email, password, displayName: name }));
  await db.doc(`users/${user.uid}`).set({ role: 'admin', name, email, ...stamp('active') });
  await db.doc('model_metadata/1.0.0').set({ version: '1.0.0', ...stamp('approved') });
  await db.doc('priority_settings/current').set({ shortageSeverity: 0.35, vulnerableUnmetNeed: 0.25, requestUrgency: 0.2, timeSinceDelivery: 0.1, populationDemand: 0.1, ...stamp('active') });
  console.log(`Administrator ready: ${email}`);
}

main().then(() => process.exit(0), (error) => { console.error(error); process.exit(1); });
