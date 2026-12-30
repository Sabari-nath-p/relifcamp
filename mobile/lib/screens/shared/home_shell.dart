import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/routes/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../services/auth_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/common.dart';
import '../admin/admin_dashboard.dart';
import '../admin/management_screens.dart';
import '../citizen/citizen_screens.dart';
import '../godown/allocation_wizard.dart';
import '../godown/godown_screens.dart';
import '../government/officer_screens.dart';
import '../volunteer/member_screens.dart';
import '../volunteer/volunteer_screens.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';

class Destination {
  const Destination(this.label, this.icon, this.page, {this.routes = const []});

  final String label;
  final IconData icon;
  final Widget page;
  final List<String> routes;
}

List<Destination> destinationsFor(String role) => switch (role) {
      Roles.admin => const [
          Destination('Home', Icons.dashboard_outlined, AdminDashboard(), routes: ['home']),
          Destination('Camps', Icons.cabin_outlined, CampsScreen()),
          Destination('Management', Icons.tune, ManagementScreen()),
          Destination('Supplies', Icons.local_shipping_outlined, AdminSupplies(), routes: ['supplies', 'inventory', 'requests']),
          Destination('Profile', Icons.person_outline, ProfileScreen(), routes: ['profile']),
        ],
      Roles.officer => const [
          Destination('Home', Icons.dashboard_outlined, OfficerDashboard(), routes: ['home']),
          Destination('Citizens', Icons.people_outline, CitizensScreen()),
          Destination('Local Bodies', Icons.location_city_outlined, OfficerLocalBodies()),
          Destination('Profile', Icons.person_outline, ProfileScreen(), routes: ['profile']),
        ],
      Roles.volunteer => const [
          Destination('Home', Icons.dashboard_outlined, VolunteerDashboard(), routes: ['home']),
          Destination('Members', Icons.people_outline, MembersScreen()),
          Destination('Supplies', Icons.inventory_2_outlined, VolunteerSupplies(), routes: ['supplies']),
          Destination('Notifications', Icons.notifications_outlined, NotificationsList()),
          Destination('Profile', Icons.person_outline, ProfileScreen(), routes: ['profile']),
        ],
      Roles.godown => const [
          Destination('Home', Icons.dashboard_outlined, GodownDashboard(), routes: ['home']),
          Destination('Inventory', Icons.inventory_2_outlined, InventoryScreen(), routes: ['inventory']),
          Destination('Allocate', Icons.account_tree_outlined, AllocateTab(), routes: ['requests']),
          Destination('Shipments', Icons.local_shipping_outlined, ShipmentsTab(), routes: ['supplies']),
          Destination('Profile', Icons.person_outline, ProfileScreen(), routes: ['profile']),
        ],
      _ => const [
          Destination('Home', Icons.home_outlined, CitizenHome(), routes: ['home']),
          Destination('Supplies', Icons.restaurant_outlined, CitizenSupplies(), routes: ['supplies']),
          Destination('Camp History', Icons.history, CitizenHistory(), routes: ['history']),
          Destination('Profile', Icons.person_outline, CitizenProfile(), routes: ['profile']),
        ],
    };

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late final List<Destination> _destinations = destinationsFor(session.role);
  late final Stream<int> _unread = Stream.fromFuture(notificationService.audiences())
      .asyncExpand((audiences) => notificationService.query(audiences).snapshots())
      .map((snapshot) => snapshot.docs.where((d) => !(d.data()['readBy'] as List? ?? const []).contains(session.uid)).length)
      .asBroadcastStream();
  StreamSubscription<List<ConnectivityResult>>? _connectivity;
  int _index = 0;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    tabRequest.addListener(_openRequestedTab);
    notificationService.start(messengerKey, openRoute);
    _connectivity = Connectivity().onConnectivityChanged.listen((results) => setState(() => _offline = results.every((r) => r == ConnectivityResult.none)));
  }

  void _openRequestedTab() {
    final index = _destinations.indexWhere((d) => d.routes.contains(tabRequest.value));
    if (index >= 0) setState(() => _index = index);
    tabRequest.value = null;
  }

  @override
  void dispose() {
    tabRequest.removeListener(_openRequestedTab);
    _connectivity?.cancel();
    notificationService.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final destination = _destinations[_index];
    return Scaffold(
      appBar: AppBar(
        title: Text(destination.label == 'Home' ? roleLabels[session.role] ?? 'Home' : destination.label),
        actions: [
          if (destination.label != 'Notifications')
            StreamBuilder<int>(
              stream: _unread,
              builder: (context, snapshot) => IconButton(
                tooltip: 'Notifications',
                icon: Badge(
                  isLabelVisible: (snapshot.data ?? 0) > 0,
                  label: Text('${snapshot.data ?? 0}'),
                  child: const Icon(Icons.notifications_outlined),
                ),
                onPressed: () => push(context, const NotificationsScreen()),
              ),
            ),
        ],
      ),
      body: Column(children: [
        if (_offline)
          Container(
            width: double.infinity,
            color: AppColors.pending,
            padding: const EdgeInsets.all(8),
            child: const Text('Offline. Saved data is shown; approvals and stock changes need a connection.', style: TextStyle(color: Colors.white)),
          ),
        Expanded(child: KeyedSubtree(key: ValueKey(destination.label), child: destination.page)),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (index) => setState(() => _index = index),
        destinations: [for (final d in _destinations) NavigationDestination(icon: Icon(d.icon), label: d.label)],
      ),
    );
  }
}
