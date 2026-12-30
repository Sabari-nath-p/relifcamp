import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../services/operations/operation.dart';

Color statusColor(String status) => switch (status) {
      'active' || 'approved' || 'fulfilled' || 'received' || 'verified' || 'distributed' => AppColors.success,
      'critical' || 'rejected' || 'inactive' || 'closed' || 'full' || 'cancelled' => AppColors.critical,
      'pending' || 'under_review' || 'correction_required' || 'high' || 'partially_allocated' || 'reserved' || 'packing' || 'packed' || 'dispatched' || 'in_transit' || 'arrived' || 'allocated' => AppColors.pending,
      _ => AppColors.neutral,
    };

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key, this.label});

  final String status;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(border: Border.all(color: color), borderRadius: BorderRadius.circular(4)),
      child: Text(label ?? status.replaceAll('_', ' '), style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {super.key, this.icon = Icons.inbox_outlined});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 40, color: AppColors.neutral),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
          ]),
        ),
      );
}

class ErrorState extends StatelessWidget {
  const ErrorState(this.error, {super.key, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 40, color: AppColors.critical),
            const SizedBox(height: 8),
            Text(errorMessage(error), textAlign: TextAlign.center),
            if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Retry')),
          ]),
        ),
      );
}

String errorMessage(Object error) {
  if (error is OperationError) return error.message;
  if (error is FirebaseAuthException) return error.message ?? error.code;
  if (error is FirebaseException) {
    if (error.code == 'permission-denied') return 'You do not have permission to view or change this.';
    if (error.code == 'unavailable' || error.code == 'deadline-exceeded') return 'No connection to Firebase. This needs to be online.';
    if (error.code == 'aborted') return 'Someone else changed this at the same time. Try again.';
    return error.message ?? error.code;
  }
  return error.toString().replaceFirst('Bad state: ', '');
}

void showMessage(BuildContext context, String message, {VoidCallback? retry}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(message),
    action: retry == null ? null : SnackBarAction(label: 'Retry', onPressed: retry),
  ));
}

Future<bool> runAction(BuildContext context, Future<void> Function() action, {String success = 'Saved'}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.of(context);
  showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const PopScope(canPop: false, child: Center(child: CircularProgressIndicator())));
  try {
    await action();
    navigator.pop();
    messenger.showSnackBar(SnackBar(content: Text(success)));
    return true;
  } catch (error) {
    navigator.pop();
    messenger.showSnackBar(SnackBar(
      content: Text(errorMessage(error)),
      backgroundColor: AppColors.critical,
      action: SnackBarAction(label: 'Retry', textColor: Colors.white, onPressed: () {
        if (context.mounted) runAction(context, action, success: success);
      }),
    ));
    return false;
  }
}

Future<bool> confirm(BuildContext context, String title, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm')),
        ],
      ),
    ) ??
    false;

Future<T?> push<T>(BuildContext context, Widget page) => Navigator.push<T>(context, MaterialPageRoute(builder: (_) => page));

/// Keeps a screen's main actions pinned to the bottom, above the keyboard.
class BottomActions extends StatelessWidget {
  const BottomActions(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        elevation: 8,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      );
}

class InfoCard extends StatelessWidget {
  const InfoCard(this.rows, {super.key});

  final Map<String, Object?> rows;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              for (final (i, row) in rows.entries.indexed) ...[
                if (i > 0) const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 2, child: Text(row.key, style: const TextStyle(color: AppColors.neutral))),
                    Expanded(flex: 3, child: Text(row.value == null || '${row.value}'.isEmpty ? '-' : '${row.value}')),
                  ]),
                ),
              ],
            ],
          ),
        ),
      );
}

class Stat {
  const Stat(this.label, this.value, this.icon, {this.color = AppColors.primary, this.onTap});

  final String label;
  final Object value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
}

/// A titled group of figures, one per row, so labels are never squeezed or cut off.
class StatList extends StatelessWidget {
  const StatList(this.title, this.stats, {super.key});

  final String title;
  final List<Stat> stats;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionTitle(title),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (i, stat) in stats.indexed) ...[
              if (i > 0) const Divider(height: 1, indent: 68),
              ListTile(
                onTap: stat.onTap,
                leading: CircleAvatar(backgroundColor: stat.color.withValues(alpha: 0.1), child: Icon(stat.icon, color: stat.color, size: 22)),
                title: Text(stat.label),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('${stat.value}', style: Theme.of(context).textTheme.titleLarge?.copyWith(color: stat.color, fontWeight: FontWeight.w700)),
                  if (stat.onTap != null) const Icon(Icons.chevron_right, color: AppColors.neutral),
                ]),
              ),
            ],
          ]),
        ),
      ]);
}

class BarSummary extends StatelessWidget {
  const BarSummary(this.title, this.values, {super.key});

  final String title;
  final Map<String, num> values;

  @override
  Widget build(BuildContext context) {
    final maximum = values.values.fold<double>(0, (m, v) => v > m ? v.toDouble() : m);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(title),
      Card(
        child: maximum == 0
            ? const EmptyState('No data yet')
            : Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  for (final entry in values.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(child: Text(entry.key)),
                          const SizedBox(width: 12),
                          Text('${entry.value}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(value: entry.value / maximum, minHeight: 8, borderRadius: BorderRadius.circular(4), backgroundColor: const Color(0xFFE8EBF0)),
                      ]),
                    ),
                ]),
              ),
      ),
    ]);
  }
}

class AsyncView<T> extends StatefulWidget {
  const AsyncView({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, VoidCallback reload) builder;

  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _future = widget.load();

  void _reload() => setState(() {
        _future = widget.load();
      });

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) return ErrorState(snapshot.error!, onRetry: _reload);
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _future;
            },
            child: widget.builder(context, snapshot.data as T, _reload),
          );
        },
      );
}
