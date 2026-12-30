import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../services/firestore_service.dart';
import 'common.dart';

class ListFilter {
  const ListFilter(this.label, this.options, this.matches);

  final String label;
  final Map<String, String> options;
  final bool Function(String id, Json data, String value) matches;
}

class QueryList extends StatefulWidget {
  const QueryList({
    super.key,
    required this.query,
    required this.itemBuilder,
    this.where,
    this.searchText,
    this.sort,
    this.filters = const [],
    this.emptyText = 'Nothing here yet',
  });

  final JsonQuery query;
  final Widget Function(BuildContext context, String id, Json data) itemBuilder;
  final bool Function(String id, Json data)? where;
  final String Function(Json data)? searchText;
  final int Function(Json a, Json b)? sort;
  final List<ListFilter> filters;
  final String emptyText;

  @override
  State<QueryList> createState() => _QueryListState();
}

class _QueryListState extends State<QueryList> {
  final _search = TextEditingController();
  final _selected = <String, String>{};
  StreamSubscription<QuerySnapshot<Json>>? _subscription;
  QuerySnapshot<Json>? _snapshot;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(QueryList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) _listen();
  }

  void _listen() {
    _subscription?.cancel();
    _error = null;
    _subscription = widget.query.snapshots(includeMetadataChanges: true).listen(
          (snapshot) => setState(() => _snapshot = snapshot),
          onError: (Object error) => setState(() => _error = error),
        );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _showFilters() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final filter in widget.filters)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selected[filter.label] ?? '',
                      decoration: InputDecoration(labelText: filter.label),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('All')),
                        for (final option in filter.options.entries) DropdownMenuItem(value: option.key, child: Text(option.value)),
                      ],
                      onChanged: (value) {
                        setState(() => value == null || value.isEmpty ? _selected.remove(filter.label) : _selected[filter.label] = value);
                        update(() {});
                      },
                    ),
                  ),
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_error != null) return ErrorState(_error!, onRetry: () => setState(_listen));
    final snapshot = _snapshot;
    if (snapshot == null) return const Center(child: CircularProgressIndicator());
    final term = _search.text.trim().toLowerCase();
    final docs = snapshot.docs.where((doc) {
      final data = doc.data();
      if (widget.where != null && !widget.where!(doc.id, data)) return false;
      if (term.isNotEmpty && !'${doc.id} ${widget.searchText?.call(data) ?? ''}'.toLowerCase().contains(term)) return false;
      return widget.filters.every((f) => _selected[f.label] == null || f.matches(doc.id, data, _selected[f.label]!));
    }).toList();
    if (widget.sort != null) docs.sort((a, b) => widget.sort!(a.data(), b.data()));
    return Column(children: [
      if (snapshot.metadata.hasPendingWrites)
        const ListTile(dense: true, leading: Icon(Icons.sync, color: AppColors.pending), title: Text('Changes waiting to synchronise'))
      else if (snapshot.metadata.isFromCache)
        const ListTile(dense: true, leading: Icon(Icons.cloud_off, color: AppColors.pending), title: Text('Showing saved data')),
      if (widget.searchText != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: widget.filters.isEmpty
                  ? null
                  : IconButton(icon: Badge(isLabelVisible: _selected.isNotEmpty, child: const Icon(Icons.filter_list)), onPressed: _showFilters, tooltip: 'Filter'),
            ),
          ),
        ),
      Expanded(
        child: docs.isEmpty
            ? EmptyState(widget.emptyText)
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                itemCount: docs.length,
                itemBuilder: (context, index) => widget.itemBuilder(context, docs[index].id, docs[index].data()),
              ),
      ),
    ]);
  }
}

class RecordTile extends StatelessWidget {
  const RecordTile({super.key, required this.title, this.subtitle, this.status, this.statusLabel, this.onTap, this.trailing});

  final String title;
  final String? subtitle;
  final String? status;
  final String? statusLabel;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle!),
          onTap: onTap,
          trailing: trailing ?? (status == null ? null : StatusChip(status!, label: statusLabel)),
        ),
      );
}

int newestFirst(Json a, Json b) {
  int millis(Object? value) => value is Timestamp ? value.millisecondsSinceEpoch : 1 << 52;
  return millis(b['createdAt']).compareTo(millis(a['createdAt']));
}
