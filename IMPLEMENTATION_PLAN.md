# Implementation Plan

Source of requirements: `Relief_Camp_Complete_Updated_Requirements.md`. The workspace root is the project root.

## Decisions

- No server code. The app writes Firebase directly; multi-document changes are transactions in `mobile/lib/services/operations/`, and the security rules enforce permissions.
- Stock is held in integer base units (g, ml, pieces) and always in whole packages.
- Godown managers see `camp_demand_summaries`: counts of anonymous cohorts, never names or records.
- Demand is computed in Dart for previews and recomputed inside the approval operation before anything is written.
- A summary `version` counter rejects stale or concurrent allocation approvals.
- Development uses the Emulator Suite with the project ID `demo-relief-camp`.

## Phases

A checked box means the code is written and passes analysis. "Runtime" says what has been exercised.

| Done | Phase | Runtime |
|---|---|---|
| [x] | 1. Foundation: Firebase setup, auth, role navigation, theme, rules | Rules tested on emulator; screens not run |
| [x] | 2. Administration | Staff operations tested; screens not run |
| [x] | 3. Citizen management | Registration and duplicates tested; screens not run |
| [x] | 4. Camp operations | Admission, verification, discharge, transfer tested |
| [x] | 5. Inventory | Stock and requests tested |
| [x] | 6. Intelligent allocation | Algorithm and approval tested; model not run on a device |
| [x] | 7. Logistics and tracking | Shipment, receipt, distribution tested |
| [x] | 8. Citizen application | Account linking and access tested; screens not run |
| [x] | 9. Notifications and reports | Notification documents tested; in-app only; reports not run |
| [ ] | 10. Final verification | Open items below |

## Open items

- [ ] Run all five roles on a device or emulator and fix what appears
- [x] Run `integration_test/model_test.dart`: passes on the iOS simulator, about 84 µs
- [ ] Record model latency on a phone
- [ ] Build the APK from the current source
- [ ] Try phone OTP and photo upload against a real project
- [ ] Add Storage rules tests
- [x] Build and launch on the iOS simulator
