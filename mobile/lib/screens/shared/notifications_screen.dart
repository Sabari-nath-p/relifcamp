import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/routes/routes.dart';
import '../../core/utils/format.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Notifications')), body: const NotificationsList());
}

class NotificationsList extends StatelessWidget {
  const NotificationsList({super.key});

  @override
  Widget build(BuildContext context) => AsyncView(
        load: notificationService.audiences,
        builder: (context, audiences, reload) => QueryList(
          query: notificationService.query(audiences),
          emptyText: 'No notifications',
          itemBuilder: (context, id, data) {
            final read = (data['readBy'] as List? ?? const []).contains(session.uid);
            return Card(
              child: ListTile(
                leading: Icon(read ? Icons.notifications_none : Icons.notifications_active),
                title: Text(data['title'] ?? '', style: TextStyle(fontWeight: read ? FontWeight.normal : FontWeight.w700)),
                subtitle: Text('${data['body']}\n${formatDateTime(data['createdAt'])}'),
                isThreeLine: true,
                onTap: () {
                  if (!read) {
                    store.col('notifications').doc(id).update({
                      'readBy': FieldValue.arrayUnion([session.uid]),
                    });
                  }
                  if (data['route'] != 'notifications') openRoute(data['route'] ?? '', data['refId'] ?? '');
                },
              ),
            );
          },
        ),
      );
}
