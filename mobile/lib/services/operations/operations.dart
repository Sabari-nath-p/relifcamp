import 'account_operations.dart';
import 'allocation_operations.dart';
import 'camp_operations.dart';
import 'citizen_operations.dart';
import 'inventory_operations.dart';
import 'operation.dart';
import 'shipment_operations.dart';

class Operations extends OperationBase with CampOperations, CitizenOperations, InventoryOperations, AllocationOperations, ShipmentOperations, AccountOperations {
  Operations(super.db, super.actor, {required this.createLogin, this.phoneNumber, super.recorder});

  @override
  final CreateLogin createLogin;
  @override
  final String? phoneNumber;

  Future<Json> run(String name, Json data) {
    final handlers = <String, Future<Json> Function(Json)>{
      'createStaffAccount': createStaffAccount,
      'updateStaffAccount': updateStaffAccount,
      'linkCitizenAccount': linkCitizenAccount,
      'saveCitizen': saveCitizen,
      'searchCitizens': searchCitizens,
      'submitCitizenRequest': submitCitizenRequest,
      'reviewCitizenRequest': reviewCitizenRequest,
      'submitCorrectionRequest': submitCorrectionRequest,
      'resolveCorrection': resolveCorrection,
      'sendAnnouncement': sendAnnouncement,
      'admitCitizens': admitCitizens,
      'updateAdmission': updateAdmission,
      'dischargeMember': dischargeMember,
      'requestTransfer': requestTransfer,
      'decideTransfer': decideTransfer,
      'stockOperation': stockOperation,
      'submitSupplyRequest': submitSupplyRequest,
      'updateSupplyRequest': updateSupplyRequest,
      'distributeSupplies': distributeSupplies,
      'approveAllocation': approveAllocation,
      'createShipment': createShipment,
      'updateShipment': updateShipment,
      'confirmReceipt': confirmReceipt,
    };
    return handlers[name]!(data);
  }
}
