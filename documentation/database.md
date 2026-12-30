# Database

Documents carry `status`, `createdAt`, `createdBy`, `updatedAt` and `updatedBy`. References are document IDs.

| Collection | Key fields | Readable by |
|---|---|---|
| `users` | role, name, campId, godownIds, localBodyIds, citizenId, dob (citizens) | self, admin |
| `districts`, `blocks`, `local_bodies`, `wards` | names and hierarchy | signed-in users |
| `households` | headName, memberIds, localBodyId | admin, officer, own household |
| `citizens` | name, dob, address, householdId, currentCampId | admin, officer, own household |
| `citizen_directory` | searchable name, date of birth, hashed phone and ID reference, current camp | admin, officer of the area, volunteer |
| `citizen_private` | ID reference, masked Aadhaar, contacts | admin, officer, self |
| `citizen_health` | conditions, allergies, restrictions | admin, officer, self; volunteer by ID only |
| `citizen_requests` | submitted data, status, history | admin, submitting camp or citizen |
| `camps` | capacity, occupancy, facilities, volunteerContacts | signed-in users |
| `camp_assignments` | volunteer and camp history | admin, self |
| `camp_members` | admission, discharge, transfer, flags | admin, camp volunteer, officer, self |
| `camp_demand_summaries` | population, anonymous cohorts, version | admin, godown, camp volunteer |
| `camp_inventory` | quantity, lastDeliveryAt | admin, godown, camp volunteer |
| `godowns`, `items` | catalogue and locations | staff (`items`: all users) |
| `stock_batches`, `stock_transactions` | quantities, expiry, movements | admin, assigned godown |
| `supply_requests` | items with requested, allocated, received | admin, godown, camp volunteer |
| `allocations`, `allocation_items` | decisions, batches, explanations | admin, godown, camp volunteer |
| `shipments`, `shipment_events` | stages, vehicle, receipt | admin, assigned godown, camp volunteer |
| `distributions` | who received what | admin, camp volunteer, recipient household |
| `demand_history` | daily consumption | admin, godown |
| `nutrition_rules`, `priority_settings`, `model_metadata` | allocation configuration | admin, godown |
| `notifications` | audience, title, body, route, readBy | members of the audience |
| `audit_logs` | action, actor, target | admin |
| `app_settings` | application configuration | signed-in users |

Bookkeeping collections: `identity_keys` (duplicate detection hashes, staff), `active_admissions` (one active admission per person, admin and volunteer) and `idempotency` (owner only).

Godown managers cannot read citizen, private, health or member records. Cohort counts in summaries carry no names, though very small groups could still be recognisable in a small camp.

An audience is `uid:<id>`, `role:<role>`, `camp:<id>`, `citizen:<id>`, `household:<id>` or `members:<camp id>`.

Composite indexes are in `firebase/firestore.indexes.json`.
