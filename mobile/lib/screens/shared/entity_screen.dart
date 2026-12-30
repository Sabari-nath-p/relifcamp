import 'package:flutter/material.dart';

import '../../forms/form_page.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common.dart';
import '../../widgets/query_list.dart';

class EntityScreen extends StatelessWidget {
  const EntityScreen({
    super.key,
    required this.title,
    required this.collection,
    required this.fields,
    required this.titleOf,
    this.subtitleOf,
    this.toForm,
    this.fromForm,
    this.defaults = const {},
    this.canEdit = true,
    this.defaultStatus = 'active',
    this.documentId,
    this.onOpen,
    this.embedded = false,
  });

  final String title;
  final String collection;
  final List<FieldSpec> Function(bool creating) fields;
  final String Function(Json data) titleOf;
  final String Function(Json data)? subtitleOf;
  final Json Function(Json data)? toForm;
  final Json Function(Json values, bool creating)? fromForm;
  final Json defaults;
  final bool canEdit;
  final String defaultStatus;
  final String Function(Json values)? documentId;
  final void Function(BuildContext context, String id, Json data, VoidCallback edit)? onOpen;
  final bool embedded;

  Future<void> _edit(BuildContext context, String? id, Json data) => push(
        context,
        FormPage(
          title: id == null ? 'Add ${title.toLowerCase()}' : 'Edit ${title.toLowerCase()}',
          initial: id == null ? defaults : (toForm?.call(data) ?? data),
          fields: fields(id == null),
          onSubmit: (values) async {
            final record = fromForm?.call(values, id == null) ?? values;
            if (id == null && documentId != null) {
              await store.col(collection).doc(documentId!(record)).set({
                ...record,
                'status': record['status'] ?? defaultStatus,
                ...stampNew(),
              });
            } else {
              await store.save(collection, id, record, status: data['status'] ?? defaultStatus);
            }
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final body = Scaffold(
      floatingActionButton: canEdit
          ? FloatingActionButton(heroTag: collection, onPressed: () => _edit(context, null, const {}), tooltip: 'Add $title', child: const Icon(Icons.add))
          : null,
      body: QueryList(
        query: store.col(collection),
        searchText: (d) => '${titleOf(d)} ${subtitleOf?.call(d) ?? ''}',
        sort: (a, b) => titleOf(a).compareTo(titleOf(b)),
        itemBuilder: (context, id, data) => RecordTile(
          title: titleOf(data),
          subtitle: subtitleOf?.call(data),
          status: data['status'],
          onTap: onOpen != null
              ? () => onOpen!(context, id, data, () => _edit(context, id, data))
              : canEdit
                  ? () => _edit(context, id, data)
                  : null,
        ),
      ),
    );
    return embedded ? body : Scaffold(appBar: AppBar(title: Text(title)), body: body);
  }
}
