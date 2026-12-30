# Relief Camp Management and Resource Allocation

A Flutter app with five role-based interfaces (administrator, government officer, volunteer, godown manager, citizen), a Firebase backend, and a TensorFlow Lite model on the device that scores camp priority for supply allocation.

| Folder | Contents |
|---|---|
| `mobile/` | Flutter app |
| `firebase/` | Security rules, indexes, seed, admin bootstrap and rules tests |
| `ml_training/` | Offline dataset generation, training, export and evaluation |
| `documentation/` | Architecture, database and operations reference |

There is no server code. The app reads and writes Firebase directly through the Firebase packages, and the security rules are the only enforcement outside the app.

## What has and has not been verified

| Area | State |
|---|---|
| `flutter test` (domain logic, widgets, all operations on an in-memory Firestore) | 22 tests passing |
| Rules tests: the operations' reads and writes replayed on the emulator, screen queries and writes, denied cases | 4 tests passing |
| `flutter analyze` | No issues |
| Model | Trained, exported and evaluated: `ml_training/evaluation_report.md` |
| Seed and admin scripts | Run against the Emulator Suite |
| Android build | A debug APK compiled once, before the current source |
| iOS simulator | Builds, launches to the sign-in screen. Signed-in screens not tried |
| Android device or emulator | **Not run** |
| Model inference | Integration test passes on the iOS simulator, about 84 µs mean. Not measured on a phone |
| SMS OTP, camera upload | **Not tried.** These need a device |
| Storage rules | No automated tests |

## Requirements

- Flutter 3.47 or later, Android SDK
- Node 22 or later
- Firebase CLI 15, which needs JDK 21 (Android Studio bundles one)
- Python 3.11 or 3.12, only to retrain the model

## iOS

`mobile/ios/LocalPods/TensorFlowLiteSwift` holds the Swift sources of TensorFlow Lite 2.12.0 (Apache 2.0). The published pod clones the whole TensorFlow repository to get these files, which is very large and fails on unstable connections. Keep this folder, and update it if `tflite_flutter` moves to another TensorFlow Lite version.

## Run locally

```sh
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
export PATH="$JAVA_HOME/bin:$PATH"

cd firebase
npm install
firebase emulators:start --project demo-relief-camp
```

In a second terminal:

```sh
cd firebase
SEED_PASSWORD='choose-a-password' npm run seed

cd ../mobile
flutter pub get
flutter run
```

Debug builds connect to the emulators. An Android emulator reaches them at `10.0.2.2`. For a physical phone on the same network add `--dart-define=EMULATOR_HOST=<computer IP>`, and add that address to a network security configuration if Android blocks the connection.

### Demonstration accounts

| Role | Sign in |
|---|---|
| Administrator | `admin@demo.test` |
| Government officer | `officer1@demo.test` to `officer3@demo.test` |
| Volunteer | `volunteer1@demo.test` to `volunteer10@demo.test` |
| Godown manager | `manager1@demo.test`, `manager2@demo.test` |
| Citizen | Phone `+919000000001`; the code is printed in the emulator terminal |

Staff use the password given in `SEED_PASSWORD`. All data is synthetic.

### Demonstration path

1. Volunteer: search for a citizen and admit them, or submit a new registration.
2. Administrator: Management → Citizen verification → approve.
3. Volunteer: Supplies → Request.
4. Godown manager: Allocate → New allocation → items, camps, period → approve.
5. Godown manager: Shipments → To ship → Ship, then mark packing, packed, dispatched.
6. Volunteer: open the shipment → Confirm receipt.
7. Volunteer: Members → member → Distribute supplies.
8. Citizen: view the distribution under Supplies.

## In-app data seeder

Passwords are not stored in the repository. Create `mobile/secrets.json` (ignored by Git) and add `--dart-define-from-file=secrets.json` to `flutter run` and `flutter build`:

```json
{ "SEEDER_PASSWORD": "choose-a-strong-one", "DEMO_PASSWORD": "choose-another" }
```

Sign in on the Staff tab with `seeder@relifcamp.app` and your `SEEDER_PASSWORD`. The account is created on first use.

| Button | Effect |
|---|---|
| Seed admin | Creates or overwrites the profile of `admin@demo.test` |
| Load demo data and users | Deletes all app data, then loads the demonstration data and staff accounts |
| Load allocation model | Overwrites the model version and priority weights |

Demonstration staff use your `DEMO_PASSWORD`. For the citizen login, add `+919000000001` as a test phone number in the Firebase console.

The seeder is on in debug builds; other builds need `--dart-define=ENABLE_SEEDER=true`. The `seeder@relifcamp.app` block in `firebase/firestore.rules` gives this account full access, so anyone who knows the password can read or erase the database. Remove that block and redeploy before storing real data.

## Tests

```sh
cd mobile && flutter analyze && flutter test
flutter test integration_test/model_test.dart -d <device id>
cd ../firebase && npm test
```

`npm test` runs the Dart operations test, then replays what it recorded against the rules. It starts its own emulators, so stop any that are running. It clears emulator data.

## Retrain the model

```sh
cd ml_training
python3.12 -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt
cd scripts
python generate_dataset.py && python train_model.py && python export_model.py && python evaluate_model.py
```

TensorFlow needs about 1.5 GB of disk. The export writes the model and metadata to `mobile/assets/models/`. To ship a new version, change `MODEL_VERSION` in `common.py`, approve a matching `model_metadata/<version>` document, and release the app.

## Deploy to a real Firebase project

Cloud Functions are not used. Photo upload uses Cloud Storage, which needs the Blaze billing plan on new projects.

1. Create a project. Enable Email/Password and Phone sign-in, Firestore and Storage.
2. `cd mobile && flutterfire configure` to replace `lib/firebase_options.dart`.
3. For Android, register the SHA-1 and SHA-256 fingerprints (`cd android && ./gradlew signingReport`) and add test phone numbers in the console.
4. `cd firebase && firebase deploy --project <project id>`
5. Create the first administrator from your computer, using application default credentials (`gcloud auth application-default login`):

```sh
cd firebase
ADMIN_PASSWORD='...' GCLOUD_PROJECT=<project id> node scripts/create_admin.js admin@example.org "Admin Name"
```

6. Storage rules read Firestore. Accept the permission prompt on first deploy.

## Build the APK

```sh
cd mobile
flutter build apk --debug
flutter build apk --release
```

The debug APK talks to the emulators. The release APK talks to the configured Firebase project. Configure your own release signing key in `android/app/build.gradle.kts` before distributing it.

## Known limits

Because there is no server:

- Rules check who may write what, and single-document limits such as capacity and non-negative stock. They cannot recompute demand or match stock movements across documents. A modified app used with a staff login could bypass those checks.
- Notifications appear in the app only. Nothing is pushed while it is closed.
- Deactivating a staff account blocks its data access through the rules; it does not disable the sign-in itself.
- A volunteer can open any citizen's health record if they have the citizen ID, because admission needs it. They cannot list health records.
- Up to 8 people can be admitted at a time.

Other limits:

- Approving a citizen's correction request records the decision; the administrator edits the record separately.
- A newly approved citizen has no app account yet, so only the volunteer is notified of approval.
- Camp summaries recompute age categories when admissions change, not on birthdays.
- Registration history shows created and last-updated times; the full action log is visible to administrators only.
- Admin dashboard and reports read whole collections, which suits demonstration volumes, not large deployments.
- Nutrition values are invented for demonstration and are not clinical advice.
