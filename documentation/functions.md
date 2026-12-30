# Operations and model interface

The app runs these itself, in `mobile/lib/services/operations/`, as Firestore transactions. Quantities are integers in base units (g, ml, pieces).

| Operation | Roles | Main input |
|---|---|---|
| `createStaffAccount` | admin | role, email, password, name, phone, assignments |
| `updateStaffAccount` | admin | uid, changed fields, status |
| `linkCitizenAccount` | phone user | citizenId, dob |
| `saveCitizen` | admin, officer | person fields, citizenId to update, confirmDistinct |
| `searchCitizens` | admin, officer, volunteer | query; returns minimal fields |
| `submitCitizenRequest` | volunteer | requestId, person fields, id to resubmit |
| `reviewCitizenRequest` | admin | id, action, note, confirmDistinct |
| `submitCorrectionRequest` | citizen | message |
| `resolveCorrection` | admin | id, status, note |
| `sendAnnouncement` | admin, volunteer | campId, message |
| `admitCitizens` | admin, volunteer | campId, citizenIds, admissionReason, identityVerified |
| `updateAdmission` | admin, volunteer | memberId, admissionReason, specialRequirements |
| `dischargeMember` | admin, volunteer | memberId, reason |
| `requestTransfer` | volunteer | memberId, toCampId, reason |
| `decideTransfer` | admin, destination volunteer | memberId, accept |
| `stockOperation` | admin, godown | requestId, type, godownId, packages, itemId or batchId |
| `submitSupplyRequest` | admin, volunteer | requestId, campId, items, urgency, requiredBy, reason |
| `updateSupplyRequest` | admin, volunteer, godown | id, status |
| `approveAllocation` | admin, godown | requestId, godownId, periodDays, expectedDelivery, method, modelVersion, lines |
| `createShipment` | admin, godown | requestId, allocationId, campId, vehicle and driver |
| `updateShipment` | admin, godown | requestId, shipmentId, stage, location, notes, photoUrl, packed |
| `confirmReceipt` | admin, volunteer | requestId, shipmentId, items {received, missing, damaged} |
| `distributeSupplies` | admin, volunteer | requestId, campId, memberId, itemId, quantity, type |

New staff logins are created through a second Firebase app instance, so the administrator stays signed in.

## Model interface

Input: float32 `[1, 8]`, each value in `[0, 1]`, in the order given by `assets/models/model_metadata.json`. Output: float32 `[1, 1]`, multiplied by 100.

| Index | Feature | Normalisation |
|---|---|---|
| 0 | Shortage severity | net demand / gross demand |
| 1 | Vulnerable unmet need | eligible people with special requirements / population, when need remains |
| 2 | Request urgency | normal 0, high 0.5, critical 1 |
| 3 | Time since delivery | min(hours / 72, 1); 72 h when there is no history |
| 4 | Population demand | min(population / 500, 1) |
| 5 | Recent admissions | min(admissions in 24 h / population, 1) |
| 6 | Stock coverage | min((camp + incoming) / gross, 1) |
| 7 | Outstanding requests | min(unallocated requested / gross, 1) |
