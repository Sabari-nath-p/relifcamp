import 'package:flutter/material.dart';

import '../../screens/admin/verification_screen.dart';
import '../../screens/shared/notifications_screen.dart';
import '../../screens/shared/shipment_screens.dart';
import '../../screens/volunteer/member_screens.dart';
import '../../services/auth_service.dart';
import '../constants/constants.dart';

final navigatorKey = GlobalKey<NavigatorState>();
final messengerKey = GlobalKey<ScaffoldMessengerState>();
final tabRequest = ValueNotifier<String?>(null);

void openRoute(String route, String refId) {
  final navigator = navigatorKey.currentState;
  if (navigator == null || sessionNotifier.value == null) return;
  void show(Widget page) => navigator.push(MaterialPageRoute(builder: (_) => page));
  switch (route) {
    case 'shipment' when refId.isNotEmpty:
      show(ShipmentDetailScreen(shipmentId: refId));
    case 'verification' || 'request' when session.role == Roles.admin:
      show(const VerificationScreen());
    case 'request' when session.role == Roles.volunteer:
      show(const RegistrationRequestsScreen());
    case 'transfers' when session.role != Roles.citizen:
      show(const TransfersScreen());
    case 'notifications':
      show(const NotificationsScreen());
    default:
      navigator.popUntil((r) => r.isFirst);
      tabRequest.value = route;
  }
}
