# Intelligent Relief Camp Management and Resource Allocation System

## 1. Project Overview

Develop a complete mobile application for managing disaster relief camps, citizen registration, volunteers, warehouse inventory, food supply allocation, and delivery tracking.

The application must include an intelligent priority-based resource allocation engine that automatically recommends the distribution of available food and essential supplies across multiple relief camps based on population, age, medical conditions, nutritional requirements, existing supplies, and urgency.

The application is intended as a final-year engineering project. Maintain a practical, understandable architecture without unnecessary enterprise-level complexity.

## 2. Technology Stack

### Mobile Application

- Flutter

- Dart

- Material Design 3

- Direct state management using StatefulWidget, setState, ValueNotifier, and ValueListenableBuilder

- Navigator-based navigation

- FL Chart for analytics

- Responsive mobile layouts

Do not use GetX, BLoC, Riverpod, Redux, or other external state management frameworks.

### Firebase managed services

- Firebase Authentication

- Cloud Firestore

- Firebase Cloud Messaging

- Firebase Cloud Functions

- Firebase Storage

- Firebase Security Rules

### On-device intelligent allocation engine

- TensorFlow Lite model bundled in Flutter assets; use `tflite_flutter` for local inference.
- Python, TensorFlow/Keras, NumPy and Pandas for offline training and evaluation only.
- Dart for demand calculation, eligibility checks, fair stock splitting and validation.
- No FastAPI, Flask, external inference API, OR-Tools server, or separately hosted backend.
- Firebase Auth, Firestore, Storage, FCM and Firebase-managed callable Cloud Functions are the only cloud services required. Functions handle privileged writes and notifications, never ML inference.
- Model inference must run directly on the phone without a network request. Final approval and stock changes require Firebase connectivity.

## 3. User Roles

Implement a single Flutter application with five role-based interfaces.

| Role | Responsibility |

|---|---|

| Administrator | Overall system management |

| Government Officer | Citizen and local body registration |

| Volunteer | Camp operations and member management |

| Godown Manager | Inventory and supply distribution |

| Citizen | Personal camp information and supply history |

After authentication, redirect users to their respective dashboards based on their verified role.

Users must not be able to change their own roles.

## 4. Authentication Module

Implement Firebase Authentication.

### Features

- Email and password login for staff

- Phone number OTP login for citizens

- Forgot password

- Session persistence

- Logout

- Role-based navigation

- Account activation and deactivation

- User profile management

- FCM device token registration

Administrators create government officer, volunteer, and godown manager accounts using a secure Firebase callable function.

Citizen accounts must be linked to an existing verified citizen record through an authorized verification process.

## 5. Administrator Module

### 5.1 Dashboard

Display:

- Total registered citizens

- Total active relief camps

- Total volunteers

- Total local bodies

- Total godowns

- Total camp occupants

- Pending citizen verification requests

- Pending supply requests

- Active shipments

- Low-stock alerts

- Vulnerable population distribution

Include charts for:

- Age-wise population

- Health condition distribution

- Camp occupancy

- Food distribution

- Supply request status

- Inventory availability

### 5.2 Local Body Management

Allow administrators to create and manage administrative regions.

Support the following hierarchy:

- State

- District

- Block

- Local body

- Ward

Local body types:

- Grama Panchayat

- Municipality

- Municipal Corporation

Each local body must contain:

- Local body ID

- Local body name

- Local body type

- District

- Block, where applicable

- Ward details

- Address

- Contact number

- Responsible officer

- Latitude

- Longitude

- Active status

Allow administrators to assign government officers to one or multiple local bodies.

### 5.3 Government Officer Management

- Create government officer accounts

- Assign local bodies

- Edit officer information

- Activate or deactivate accounts

- View registered citizens

- View registration activity

### 5.4 Relief Camp Management

Allow administrators to create relief camps.

Camp fields:

- Camp ID

- Camp name

- Camp registration number

- District

- Block

- Primary local body

- Associated local body IDs

- Associated wards

- Camp address

- Latitude

- Longitude

- Contact number

- Camp coordinator

- Maximum capacity

- Opening date

- Expected closing date

- Available facilities

- Current status

Camp facilities:

- Drinking water

- Electricity

- Medical support

- Toilets

- Kitchen

- Sleeping facilities

- Accessibility facilities

Camp statuses:

- Planned

- Active

- Full

- Temporarily closed

- Closed

Allow one camp to serve citizens from multiple local bodies.

Display current occupancy and remaining capacity.

### 5.5 Volunteer Management

- Create volunteer accounts

- Assign volunteers to relief camps

- Assign multiple volunteers to one camp

- Transfer volunteers between camps

- View volunteer activity

- Activate or deactivate volunteers

Volunteer information:

- Full name

- Phone number

- Email

- Address

- Assigned camp

- Emergency contact

- Joining date

- Account status

### 5.6 Godown Management

- Create godowns

- Assign godown managers

- Edit godown information

- View inventory

- View stock movement history

- Monitor supply allocations

- Monitor shipment progress

Godown fields:

- Godown ID

- Godown name

- Address

- District

- Local body

- Contact number

- Latitude

- Longitude

- Assigned manager

- Storage capacity

- Active status

### 5.7 Citizen Verification

Display all pending citizen registration requests submitted by volunteers.

Administrators must be able to:

- View submitted information

- Check for duplicate citizens

- Review supporting information

- Approve registration

- Reject registration

- Request corrections

- View verification history

After approval:

- Create the verified citizen record

- Generate a unique citizen ID

- Update the registration request status

- Confirm the associated camp membership

- Notify the volunteer

Unverified citizens must be allowed temporary camp admission and access to essential relief supplies while verification is pending.

### 5.8 Supply Monitoring

- View all supply requests

- View allocation recommendations

- View approved allocations

- View shipment details

- View delivery status

- View camp-wise supply shortages

- View godown-wise stock availability

- View allocation decision history

### 5.9 Reports

Generate reports for:

- Citizen registration

- Camp occupancy

- Vulnerable population

- Food allocation

- Inventory movement

- Supply delivery

- Camp admission history

- Pending requests

Support filtering by date, district, local body, camp, and godown.

## 6. Government Officer Module

### 6.1 Dashboard

Display:

- Assigned local bodies

- Registered citizens

- Total households

- Children

- Senior citizens

- Pregnant women

- Citizens with medical conditions

- Citizens currently admitted to camps

### 6.2 Citizen Registration

Government officers can register citizens belonging to their assigned local bodies.

Citizen information:

#### Personal Information

- System-generated citizen ID

- Government ID type

- Government ID reference, where permitted

- Optional masked Aadhaar reference

- Full name

- Date of birth

- Automatically calculated age

- Gender

- Phone number

- Alternative phone number

- Emergency contact

- Blood group, optional

#### Address Information

- House name

- House number

- Street

- District

- Block

- Local body

- Ward

- Postal code

- Complete address

#### Household Information

- Household ID

- Family head

- Relationship to family head

- Number of household members

#### Health and Dietary Information

- Pregnancy status

- Lactating mother status

- Disability status

- Mobility assistance requirement

- Existing medical conditions

- Food allergies

- Dietary restrictions

- Special nutritional requirements

- Additional medical notes

Supported medical condition categories:

- Diabetes

- Hypertension

- Cardiac disease

- Kidney disease

- Respiratory disease

- Other chronic conditions

Allow multiple medical conditions for one citizen.

Health information must be self-reported or entered by authorized personnel. Do not automatically diagnose medical conditions.

Aadhaar must not be mandatory for receiving relief. For the college demonstration, use synthetic government identifiers and masked Aadhaar examples instead of real Aadhaar numbers.

### 6.3 Automatic Population Categorization

Calculate age from date of birth.

Age categories:

- Infant: Under 1 year

- Toddler: 1–2 years

- Preschool child: 3–5 years

- Child: 6–12 years

- Adolescent: 13–17 years

- Adult: 18–59 years

- Senior citizen: 60 years and above

Maintain additional independent vulnerability categories:

- Pregnant woman

- Lactating mother

- Diabetic patient

- Person with disability

- Person with chronic illness

- Person with special dietary requirements

One citizen may belong to multiple categories.

Prevent double-counting when calculating total camp population.

### 6.4 Citizen Management

- Search citizens

- Filter by local body

- Filter by ward

- Filter by age category

- Filter by health condition

- Update citizen information

- View household members

- View current camp

- View previous camp history

- View registration history

## 7. Volunteer Module

### 7.1 Dashboard

Display:

- Assigned camp

- Current occupancy

- Available capacity

- Total admitted citizens

- Children

- Pregnant women

- Senior citizens

- Citizens with special dietary requirements

- Pending registration requests

- Incoming supplies

- Current camp inventory

### 7.2 Camp Member Registration

Allow volunteers to search the verified citizen database using:

- Citizen ID

- Name

- Phone number

- Authorized government ID reference

Search results must expose only the minimum information required for identification.

If the citizen already exists:

1. Select citizen.

2. Verify identity.

3. Select household members if applicable.

4. Enter admission details.

5. Add citizen to the assigned camp.

6. Update camp occupancy.

7. Create camp admission history.

8. Notify the citizen.

Prevent duplicate active camp admissions.

### 7.3 New Citizen Registration Request

If the citizen does not exist:

1. Open new citizen registration form.

2. Enter personal and address information.

3. Enter health and dietary information.

4. Submit verification request.

5. Create provisional camp admission.

6. Notify the administrator.

7. Display verification status.

8. Link the provisional admission to the verified citizen record after approval.

Request statuses:

- Pending

- Under review

- Correction required

- Approved

- Rejected

### 7.4 Camp Member Management

- View camp members

- Search camp members

- View population categories

- Update authorized admission details

- Record special requirements

- Discharge citizens

- Request camp transfers

- View admission history

Admission fields:

- Citizen ID

- Camp ID

- Admission date and time

- Admission reason

- Registered by

- Admission status

- Discharge date

- Discharge reason

- Transfer destination

### 7.5 Supply Request Management

Allow volunteers to request essential supplies.

Request information:

- Camp ID

- Requested items

- Required quantities

- Current available quantity

- Required delivery date

- Urgency level

- Reason

- Additional notes

Urgency levels:

- Normal

- High

- Critical

Request statuses:

- Pending

- Under review

- Partially allocated

- Allocated

- In transit

- Fulfilled

- Cancelled

### 7.6 Incoming Supply Tracking

Display:

- Shipment ID

- Godown name

- Allocated items

- Allocated quantity

- Expected delivery date

- Current delivery stage

- Transport information

- Shipment timeline

Tracking stages:

1. Supply requested

2. Allocation approved

3. Stock reserved

4. Packing started

5. Packed

6. Dispatched

7. In transit

8. Arrived at camp

9. Receipt confirmed

### 7.7 Supply Receipt Confirmation

Volunteers must be able to:

- Confirm received supplies

- Enter actual received quantities

- Report missing items

- Report damaged items

- Add receipt notes

- Upload delivery evidence

- Update camp inventory

Camp inventory must increase only after receipt confirmation.

### 7.8 Camp Food Distribution

Allow volunteers to distribute supplies to individual citizens or households.

Record:

- Citizen or household ID

- Camp ID

- Food item

- Quantity

- Distribution date

- Distributed by

- Distribution type

- Remarks

Deduct distributed quantities from camp inventory.

Prevent distribution quantities from exceeding available camp stock.

## 8. Godown Manager Module

### 8.1 Dashboard

Display:

- Total inventory items

- Available stock

- Reserved stock

- Low-stock items

- Expiring items

- Pending camp requests

- Active allocations

- Active shipments

- Completed deliveries

### 8.2 Food and Supply Item Management

Allow managers to create food and essential supply items.

Item fields:

- Item ID

- Item name

- Category

- Description

- Unit

- Package size

- Minimum stock level

- Storage requirements

- Nutritional information

- Allergen information

- Dietary suitability

- Active status

Item categories:

- Grains

- Pulses

- Vegetables

- Fruits

- Dairy products

- Packaged food

- Drinking water

- Infant nutrition

- Approved supplementary food

- Hygiene products

- Other essential supplies

Supported units:

- Kilograms

- Grams

- Litres

- Millilitres

- Packets

- Boxes

- Pieces

Use consistent base units internally.

### 8.3 Stock Management

Allow godown managers to add incoming stock.

Stock batch fields:

- Batch ID

- Item ID

- Godown ID

- Quantity

- Available quantity

- Reserved quantity

- Manufacturing date

- Expiry date

- Received date

- Supplier or donor name

- Stock source

- Remarks

Stock sources:

- Government supply

- NGO donation

- Public donation

- Purchased stock

- Transferred stock

Support:

- Stock addition

- Stock adjustment

- Damaged stock

- Expired stock

- Stock reservation

- Stock dispatch

- Stock movement history

Use First Expiry First Out for eligible perishable inventory.

### 8.4 Intelligent Supply Allocation

Create an allocation wizard.

Step 1: Select food items and available quantities.

Step 2: Select one or multiple active relief camps.

Step 3: Select the distribution period.

Step 4: Fetch camp population, nutritional requirements, pending requests, and current stock.

Step 5: Run the intelligent allocation engine.

Step 6: Display recommended item quantities for each camp.

Step 7: Display allocation reasons and unmet demand.

Step 8: Allow the manager to review and adjust quantities.

Step 9: Validate stock availability.

Step 10: Approve allocation and reserve stock.

Do not automatically dispatch supplies without human approval.

### 8.5 Allocation Results

Display:

- Camp name

- Camp population

- Vulnerable population

- Existing stock

- Estimated demand

- Priority score

- Recommended allocation

- Demand coverage percentage

- Remaining shortage

- Allocation explanation

Allow manual adjustment with a mandatory reason.

### 8.6 Shipment Management

After allocation approval, allow the godown manager to create shipments.

Shipment fields:

- Shipment ID

- Allocation ID

- Source godown

- Destination camp

- Allocated items

- Packed quantities

- Vehicle number

- Driver name

- Driver contact

- Dispatch date

- Expected arrival date

- Current status

Allow shipment tracking updates.

Every tracking update must contain:

- Status

- Timestamp

- Updated by

- Location description

- Optional notes

- Optional photo

Notify assigned camp volunteers when shipment status changes.

## 9. Citizen Module

### 9.1 Citizen Dashboard

Display:

- Personal profile

- Current camp

- Camp address

- Admission date

- Assigned camp contact

- Household members

- Recent food allocations

- Recent notifications

### 9.2 Personal Profile

Display verified citizen information.

Allow citizens to submit correction requests for inaccurate information.

Do not allow direct modification of verified government records.

### 9.3 Current Camp Details

- Camp name

- Camp address

- Contact information

- Admission date

- Available facilities

- Assigned volunteer contact

- Current admission status

### 9.4 Food Allocation History

Display food actually allocated or distributed to the citizen or household.

Information:

- Food item

- Quantity

- Distribution date

- Camp name

- Allocation status

Keep camp-level incoming shipments separate from personal food entitlements.

### 9.5 Previous Camp History

Display:

- Previous camp name

- Admission date

- Discharge date

- Duration of stay

- Transfer information

- Previous food distribution history

### 9.6 Notifications

Receive notifications for:

- Camp admission

- Camp transfer

- Camp discharge

- Personal food allocation

- Profile verification

- Important camp announcements

## 10. On-device ML and intelligent resource allocation

### 10.1 Model objective

Train a small TensorFlow/Keras regression model to estimate camp-level resource priority on a 0–100 scale. Bundle the exported `.tflite` model with the app. The model is advisory, not a medical decision maker. It must not predict diseases or determine eligibility for relief. All camps remain eligible for basic supplies, including unverified residents.

### 10.2 Input feature contract

Use a float32 tensor of shape [1, 8], in this exact order, with all values clipped to [0,1]:

| Index | Feature | Normalization |
|---|---|---|
| 0 | Shortage severity | unmet eligible demand / total eligible demand |
| 1 | Vulnerability-related unmet need | people with documented unmet special requirements / population |
| 2 | Request urgency | normal=0, high=0.5, critical=1 |
| 3 | Time since last delivery | min(hours / 72, 1) |
| 4 | Population demand | min(population / 500, 1) |
| 5 | Recent admissions | min(admissions in 24h / max(population,1), 1) |
| 6 | Stock coverage | min(available eligible stock / total eligible demand, 1) |
| 7 | Outstanding request ratio | min(unfulfilled requested quantity / total eligible demand, 1) |

Calculate features per camp and item using consistent units. Count unique people, not vulnerability labels. For zero demand, return no allocation; for missing delivery history use a documented default and flag it. Use aggregated data only; no names, IDs, Aadhaar, or individual health records enter the model.

### 10.3 Training plan

- Generate at least 10,000 reproducible synthetic camp-item scenarios with varied occupancy, shortages, urgency, delivery delays, stock and admissions. Include empty camps, full stock, severe shortages and overlapping vulnerability categories.
- Generate demonstration target labels using the configurable baseline: 100 × (0.35 × shortage + 0.25 × vulnerability-related unmet need + 0.20 × urgency + 0.10 × delivery delay + 0.10 × population demand). Clip labels to 0–100. This trains a surrogate of a policy, not an independently validated humanitarian model.
- Split by scenario group into 70% training, 15% validation and 15% test with a fixed seed. Prevent related scenarios crossing splits.
- Keras architecture: Input(8), Dense(32, relu), Dense(16, relu), Dense(1, sigmoid). Train against target/100 using Adam and MSE, with early stopping on validation loss. Multiply inference output by 100.
- Evaluate held-out MAE, RMSE and R², compare against the baseline, and report worst-case errors and monotonicity checks. Do not invent evaluation metrics. If performance is poor, use the baseline instead.
- Export with `tf.lite.TFLiteConverter.from_keras_model(model)` using float32 input/output. Verify converted predictions against Keras predictions.
- Deliver `generate_dataset.py`, `train_model.py`, `evaluate_model.py`, `export_model.py`, `requirements.txt`, dataset CSV, evaluation report, `priority_model.tflite`, and `model_metadata.json` containing version, feature order, normalization, shapes and training assumptions.
- Python is only a development-time tool. No Python process runs in production. Retraining is offline and a new model is bundled in a new app release.

### 10.4 Flutter inference integration

Register `assets/models/priority_model.tflite` and `assets/models/model_metadata.json` in pubspec.yaml. Implement `PriorityModelService` using `Interpreter.fromAsset('assets/models/priority_model.tflite')`, initialize once, validate tensor shapes and types, run with an input nested list of eight normalized doubles and a [1,1] output buffer, clamp finite results to 0–100 and close the interpreter on disposal. Handle initialization failure, invalid input, nonfinite output and incompatible model versions. Use a deterministic Dart baseline fallback and show the active scoring method. Use baseline scoring when administrator weights differ from the bundled model training policy. Keep inference off the UI thread if profiling shows jank. Test on an actual Android device and verify iOS compatibility if building iOS.

### 10.5 Demand and food suitability

Maintain configurable `nutrition_rules` with category, item, daily requirement, unit, suitability conditions, dietary restrictions, version and approval status. Use synthetic demonstration values only, not clinical advice. Compute eligible gross demand from unique occupants and approved rules for the selected period. Subtract usable camp stock and already committed incoming stock without double counting. Track item-specific eligible demand; do not allocate restricted food to incompatible recipients. Specialized medical nutrition and infant formula require an explicitly approved requirement. Include provisional residents in basic demand. Use integer base units and package multiples.

### 10.6 Dart allocation algorithm

For each selected item:

1. Fetch current camp summaries, eligible stock batches, requests, incoming commitments and approved rules from Firestore.
2. Calculate net demand and local ML priority for each camp. Exclude zero-demand camps and expired or incompatible batches.
3. Convert quantities to integer allocatable units. Establish a feasible minimum share using proportional unmet demand when stock is scarce; use largest-remainder rounding with deterministic camp-ID tie breaking. When fewer units than camps exist, rotate equal-priority ties using delivery history.
4. Allocate the remaining stock using weighted unmet demand and priority, capped by each camp's remaining eligible demand. Recalculate after caps are reached and redistribute remaining units until no eligible demand or stock remains.
5. Assign batches using first-expiry-first-out, excluding stock that expires before expected delivery. Never exceed available stock or demand; never produce negative or fractional package counts.
6. Return per-camp score, eligible demand, existing and incoming stock, recommended quantity, coverage, shortage, selected batches, model version, scoring method and explanation based on input factors (not claimed model internals).
7. Show preview and permit authorized manual adjustments with mandatory reason. Validate again before approval.

The Dart algorithm is a transparent heuristic, not a claim of globally optimal mathematical optimization. ML provides advisory scores; deterministic rules enforce safety and fairness.

### 10.7 Firebase approval and transaction boundary

Local inference and preview may use cached data but must be labelled stale/offline. On approval call a Firebase callable function with allocation lines, request ID, source versions, model version and override reason. The function verifies Auth, role, godown and camp permissions, current stock, expiry, package sizes, eligibility and remaining demand. Treat all client inputs and scores as untrusted. Use Firestore transactions and idempotency keys to reserve stock and create allocation/audit records atomically. Reject stale or conflicting proposals and require a fresh preview. No ML inference in Cloud Functions. Shipment dispatch consumes reserved stock exactly once; receipt updates camp inventory exactly once. Never expose Firebase Admin credentials in Flutter.

### 10.8 Model and allocation tests

Test feature order, normalization, tensor shapes, finite scores, fallback, zero population, missing history, equal priorities, insufficient stock, package rounding, dietary compatibility, expired batches, stale previews and concurrent approvals. Record actual measured model metrics and inference latency in documentation. Synthetic results are not evidence of real-world accuracy.

## 11. Firebase Firestore Database Structure

Create the following collections:

| Collection | Purpose |

|---|---|

| users | Authentication-linked user profiles |

| districts | District information |

| blocks | Administrative blocks |

| local_bodies | Local body information |

| wards | Ward information |

| households | Household records |

| citizens | Verified citizen records |

| citizen_private | Restricted personal information |

| citizen_health | Restricted health information |

| citizen_requests | New citizen verification requests |

| camps | Relief camp information |

| camp_assignments | Volunteer assignments |

| camp_members | Camp admissions and discharge history |

| godowns | Godown information |

| items | Food and supply item catalog |

| stock_batches | Godown inventory batches |

| stock_transactions | Inventory movement history |

| camp_inventory | Available camp inventory |

| supply_requests | Camp supply requests |

| allocations | Approved supply allocations |

| allocation_items | Individual allocation line items |

| shipments | Shipment information |

| shipment_events | Delivery tracking history |

| distributions | Citizen and household distribution history |

| nutrition_rules | Configurable nutritional requirements |

| priority_settings | Allocation priority configuration |

| demand_history | Historical food consumption and demonstration evaluation data |

| notifications | User notifications |

| audit_logs | Important system activities |

| app_settings | Application configuration |

Use Firestore document IDs for references.

Every relevant document must include:

- createdAt

- updatedAt

- createdBy

- updatedBy

- status

Use Firebase server timestamps.

Create required Firestore composite indexes.

## 12. Firebase Cloud Functions

Implement secure Cloud Functions for:

- Creating staff accounts

- Assigning user roles

- Approving citizen registration

- Linking citizen accounts

- Camp admission

- Camp discharge

- Camp transfer

- Supply request submission

- Allocation approval

- Stock reservation

- Shipment creation

- Shipment dispatch

- Shipment receipt confirmation

- Camp inventory updates

- Personal food distribution

- FCM notification delivery

- Audit log creation

Use Firestore transactions for all critical inventory operations.

Ensure repeated requests do not create duplicate allocations, duplicate stock deductions, or duplicate receipts.

## 13. Firebase Cloud Messaging

Implement push notifications and an in-app notification center.

Notification events:

| Event | Recipient |

|---|---|

| New citizen verification request | Administrator |

| Citizen registration approved | Volunteer and citizen |

| New supply request | Godown manager |

| Critical stock shortage | Administrator and godown manager |

| Supply allocated | Volunteer |

| Shipment dispatched | Volunteer |

| Shipment status updated | Volunteer |

| Shipment received | Godown manager |

| Personal food distributed | Citizen |

| Camp admission or transfer | Citizen |

| Camp announcement | Assigned camp members |

Support foreground, background, and terminated application notification handling.

Implement notification deep linking to the relevant screen.

Do not include sensitive personal or medical information in notification payloads.

## 14. Role-Based Security

Implement Firebase Security Rules and callable function authorization.

### Administrator

- Manage system configuration

- Manage users and camps

- Review citizen verification

- Monitor allocations and shipments

### Government Officer

- Access assigned local bodies

- Register and update authorized citizen records

- View relevant population information

### Volunteer

- Access assigned camps

- Manage camp admissions

- Submit citizen verification requests

- Request supplies

- Confirm deliveries

- Record personal food distribution

### Godown Manager

- Access assigned godowns

- Manage inventory

- Generate allocation recommendations

- Approve authorized allocations

- Manage shipments

- Access aggregated camp population information

### Citizen

- Access own profile

- Access authorized household information

- View own camp history

- View own food distribution history

Do not expose complete citizen records to godown managers.

Protect identity and health information using separate restricted collections.

Do not store real Aadhaar numbers, government identity documents, or actual medical records in the demonstration dataset.

Use Firebase custom claims and Firebase-managed callable functions for privileged operations.

## 15. Project structure

```text
relief_camp_system/
  mobile/
    lib/
      main.dart
      firebase_options.dart
      app.dart
      core/
        constants/
        theme/
        utils/
        routes/
      models/
      services/
        auth_service.dart
        firestore_service.dart
        notification_service.dart
        storage_service.dart
        priority_model_service.dart
        allocation_service.dart
        demand_service.dart
      screens/
        auth/
        admin/
        government/
        volunteer/
        godown/
        citizen/
      widgets/
      forms/
    assets/models/
      priority_model.tflite
      model_metadata.json
    test/
    pubspec.yaml
  ml_training/
    datasets/
    scripts/
      generate_dataset.py
      train_model.py
      evaluate_model.py
      export_model.py
    requirements.txt
    evaluation_report.md
  firebase/
    functions/src/
    firestore.rules
    firestore.indexes.json
    storage.rules
    firebase.json
  documentation/
  IMPLEMENTATION_PLAN.md
  README.md
  .gitignore
```

Use straightforward feature-based organization, direct Flutter state management, and meaningful file names. Keep UI, inference, demand calculation and Firebase operations separate. Do not create a backend server directory.

## 16. UI/UX Requirements

Create a professional, minimal, government-service-style mobile application.

### Design Guidelines

- Material Design 3

- White and neutral backgrounds

- Deep blue primary color

- Green for successful operations

- Amber for pending operations

- Red for critical shortages

- Consistent typography

- Minimal border radius

- Clean cards

- Simple icons

- No unnecessary gradients

- No excessive animations

- Accessible text sizes

- Large touch targets

- Responsive layouts

### Common Components

- Dashboard statistics cards

- Search bar

- Filter bottom sheets

- Status indicators

- Data list cards

- Empty states

- Loading indicators

- Error states

- Confirmation dialogs

- Reusable form fields

- Tracking timeline

- Inventory quantity selector

- Allocation comparison cards

- Notification list

### Navigation

Administrator:

- Home

- Camps

- Management

- Supplies

- Profile

Government Officer:

- Home

- Citizens

- Local Bodies

- Profile

Volunteer:

- Home

- Members

- Supplies

- Notifications

- Profile

Godown Manager:

- Home

- Inventory

- Allocate

- Shipments

- Profile

Citizen:

- Home

- Supplies

- Camp History

- Profile

## 17. Application Reliability

Support basic offline operation because relief camps may have unstable internet connectivity.

Implement:

- Firestore offline persistence

- Cached camp information

- Cached citizen search results where authorized

- Draft registration forms

- Pending synchronization indicators

- Network error handling

- Retry functionality

Do not confirm stock reservation, shipment receipt, or final allocation approval while offline.

Critical inventory operations require server confirmation.

## 18. Demonstration Dataset

Generate realistic synthetic demonstration data.

Include:

- 3 districts

- 5 blocks

- 10 local bodies

- 30 wards

- 100 households

- 500 citizens

- 5 relief camps

- 10 volunteers

- 3 government officers

- 2 godowns

- 2 godown managers

- 25 food and essential supply items

- 50 inventory batches

- 30 supply requests

- 20 historical allocations

- 15 shipments

- 90 days of synthetic consumption history

Include citizens with different age groups, dietary restrictions, pregnancy status, disabilities, and medical conditions.

Generate seed scripts that can be executed against the Firebase Emulator Suite.

Provide demonstration accounts for all five user roles.

Do not hardcode production passwords or secrets.

## 19. Testing Requirements

Implement tests for:

- Age calculation

- Population categorization

- Duplicate citizen detection

- Role-based authorization

- Citizen verification

- Camp admission

- Camp discharge

- Camp transfer

- Capacity validation

- Priority score calculation

- Food suitability

- Allocation constraints

- Inventory reservation

- Stock deduction

- Shipment status transitions

- Delivery confirmation

- Personal food distribution

- Notification generation

Test allocation scenarios:

- Sufficient warehouse stock

- Insufficient warehouse stock

- Multiple camps with equal priority

- Camp with critical shortage

- Camp with existing supplies

- Camp with no occupants

- Citizen belonging to multiple vulnerability categories

- Expired inventory

- Incompatible dietary items

- Partial allocation

- Concurrent allocation requests

## 20. Coding Standards

Follow these instructions throughout implementation:

- Do not include unnecessary code comments.

- Do not generate tutorial-style comments.

- Use descriptive variable and function names.

- Do not name functions, classes, or files using student names, college names, or project submission references.

- Do not include AI-generated attribution inside source code.

- Do not use placeholder implementations for core features.

- Do not create non-functional buttons.

- Do not hardcode dashboard statistics.

- Do not hardcode allocation results.

- Do not store secrets in source code.

- Do not introduce unnecessary design patterns.

- Use Dart null safety.

- Handle asynchronous operations correctly.

- Dispose controllers and listeners.

- Validate all form inputs.

- Handle local inference and Firebase errors.

- Use reusable widgets where appropriate.

- Use proper naming conventions.

- Maintain a consistent UI across all modules.

- Use simple and understandable implementation patterns.

Keep necessary setup and implementation explanations in README.md instead of inline source comments.

## 21. Implementation Phases

### Phase 1 — Project Foundation

- Initialize Flutter project.

- Configure Firebase.

- Configure authentication.

- Create role-based navigation.

- Create shared themes and widgets.

- Configure Firestore collections.

- Configure security rules.

- Initialize the offline ML training workspace and Flutter model asset configuration.

### Phase 2 — Administration

- Administrator dashboard

- Local body management

- Government officer management

- Camp management

- Volunteer management

- Godown management

### Phase 3 — Citizen Management

- Government officer dashboard

- Citizen registration

- Household management

- Automatic age categorization

- Medical and dietary information

- Citizen search and filtering

### Phase 4 — Camp Operations

- Volunteer dashboard

- Existing citizen admission

- New citizen verification request

- Administrator verification

- Camp member management

- Discharge and transfer

- Camp history

### Phase 5 — Inventory Management

- Godown dashboard

- Food item catalog

- Batch-based inventory

- Stock movements

- Expiry management

- Camp supply requests

### Phase 6 — Intelligent Allocation

- Camp demand calculation

- Priority scoring

- Food compatibility rules

- Dart constrained allocation algorithm

- On-device TensorFlow Lite inference

- Flutter allocation wizard

- Recommendation review

- Stock reservation

- Train, export and evaluate the bundled priority model

### Phase 7 — Logistics and Tracking

- Shipment creation

- Packing and dispatch

- Tracking timeline

- Delivery confirmation

- Camp inventory update

- Delivery discrepancy reporting

### Phase 8 — Citizen Application

- Citizen authentication

- Citizen dashboard

- Personal food allocation history

- Current camp information

- Previous camp history

- Profile correction requests

### Phase 9 — Notifications and Reports

- Firebase Cloud Messaging

- In-app notifications

- Dashboard charts

- Camp reports

- Inventory reports

- Allocation reports

### Phase 10 — Testing and Final Delivery

- Generate synthetic data.

- Test all five user roles.

- Test complete allocation workflow.

- Test Firebase security rules.

- Test concurrent inventory operations.

- Evaluate the priority model and verify on-device inference.

- Fix application errors.

- Generate Android APK.

- Prepare deployment instructions.

- Complete README documentation.

## 22. Complete End-to-End Workflow

1. Administrator creates local bodies.

2. Administrator creates government officer accounts.

3. Government officers register citizens.

4. Administrator creates relief camps.

5. Administrator assigns volunteers.

6. Volunteers admit existing citizens.

7. Volunteers submit new citizen registration requests.

8. Administrator verifies new citizens.

9. System calculates camp population requirements.

10. Administrator creates godowns and assigns managers.

11. Godown managers register available food stock.

12. Volunteers submit supply requests.

13. Godown manager selects available supplies and destination camps.

14. Intelligent allocation engine calculates priority and recommended quantities.

15. Godown manager reviews and approves allocation.

16. System reserves warehouse stock.

17. Godown manager creates and dispatches shipments.

18. Volunteers receive shipment tracking notifications.

19. Volunteers confirm actual received supplies.

20. System updates camp inventory.

21. Volunteers distribute supplies to citizens.

22. Citizens view personal distribution history.

23. Volunteers discharge or transfer citizens.

24. System maintains complete camp and distribution history.

## 23. Final Deliverables

Deliver the following:

- Complete Flutter mobile application source code

- Five functional role-based interfaces

- Firebase Authentication integration

- Cloud Firestore database

- Firebase Cloud Functions

- Firebase Security Rules

- Firebase Cloud Messaging integration

- Offline Python model training scripts (no hosted service)

- Google Dart constrained allocation algorithm implementation

- Trained TensorFlow Lite priority model and metadata

- Synthetic demonstration dataset

- Firebase seed scripts

- Automated tests

- Firebase callable function and local model interface documentation

- Database documentation

- System architecture documentation

- Setup and deployment instructions

- Android APK build instructions

## 24. Instructions for the AI Coding Agent

Before starting implementation, inspect the existing repository.

If the repository is empty, initialize the project using the specified folder structure.

Create an IMPLEMENTATION_PLAN.md file containing the implementation phases and task checklist.

Implement each phase sequentially.

After completing each phase:

1. Run relevant tests.

2. Run Flutter static analysis.

3. Fix identified errors.

4. Update the implementation checklist.

5. Verify completed functionality before proceeding.

Do not stop after generating the UI.

Implement all database operations, authentication flows, security rules, allocation calculations, inventory transactions, tracking updates, and notifications.

Use Firebase Emulator Suite for development where possible.

If external credentials or deployment configuration are unavailable, create environment configuration templates and document the required setup.

The final application must demonstrate a complete working workflow from citizen registration to intelligent food allocation, shipment delivery, and individual food distribution.

Build a functional engineering project with straightforward implementation, understandable source code, and a demonstrable intelligent resource allocation engine.
## 25. Acceptance criteria and Firebase setup

- Configure FlutterFire for Android and iOS as applicable, enable email/password and phone authentication, configure test phone numbers, Firestore, Storage, FCM and callable functions. Document Android signing fingerprints and iOS APNs setup. Cloud Functions deployment generally requires Firebase billing; use Emulator Suite for local development.
- Provide scoped Firestore and Storage rules, deny unauthorized direct writes to inventory, roles and audit logs, and expose only minimal citizen lookup data to assigned volunteers. Use server-side authorization for every callable operation.
- Add `camp_demand_summaries` for aggregated item-level requirements and `model_metadata` for approved model versions; protect summary writes and refresh them after admissions, discharge and stock changes.
- Use trusted Firebase functions to send FCM; never embed service account keys or FCM server credentials in the app.
- Verify all five roles end-to-end with synthetic data, including real local model inference, fallback, allocation preview, transactional approval, dispatch, receipt and citizen distribution.
- Deliver actual working source code, not only screens or pseudocode. Run Flutter analyze, Flutter tests, Firebase emulator tests and model evaluation; report failures or unavailable credentials accurately. No separate API server or ML hosting is required.
