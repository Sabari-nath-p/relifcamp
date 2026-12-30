import 'package:cloud_firestore/cloud_firestore.dart';

DateTime? toDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value);
  return null;
}

String _two(int value) => value.toString().padLeft(2, '0');

String formatDate(Object? value) {
  final date = toDate(value)?.toLocal();
  return date == null ? '-' : '${_two(date.day)}/${_two(date.month)}/${date.year}';
}

String formatDateTime(Object? value) {
  final date = toDate(value)?.toLocal();
  return date == null ? '-' : '${formatDate(date)} ${_two(date.hour)}:${_two(date.minute)}';
}

String isoDate(DateTime date) => '${date.year}-${_two(date.month)}-${_two(date.day)}';

String _trim(double value) => value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(2);

String formatQuantity(num quantity, String? unit) {
  if (unit == 'g') return quantity.abs() >= 1000 ? '${_trim(quantity / 1000)} kg' : '${_trim(quantity.toDouble())} g';
  if (unit == 'ml') return quantity.abs() >= 1000 ? '${_trim(quantity / 1000)} L' : '${_trim(quantity.toDouble())} ml';
  return '${_trim(quantity.toDouble())} pcs';
}

String formatPackages(num quantity, String? unit, num? packageSize) {
  final text = formatQuantity(quantity, unit);
  if (packageSize == null || packageSize <= 1) return text;
  return '$text (${_trim(quantity / packageSize)} × ${formatQuantity(packageSize, unit)})';
}
