import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/format.dart';
import '../widgets/common.dart';

enum FieldType { text, multiline, password, integer, decimal, date, choice, multi, toggle, section }

class FieldSpec {
  const FieldSpec(
    this.key,
    this.label, {
    this.type = FieldType.text,
    this.required = false,
    this.options,
    this.visibleIf,
    this.validator,
    this.futureDates = false,
    this.readOnly = false,
  });

  const FieldSpec.section(this.label)
      : key = '',
        type = FieldType.section,
        required = false,
        options = null,
        visibleIf = null,
        validator = null,
        futureDates = false,
        readOnly = false;

  final String key;
  final String label;
  final FieldType type;
  final bool required;
  final Map<String, String>? options;
  final bool Function(Map<String, dynamic> values)? visibleIf;
  final String? Function(String value)? validator;
  final bool futureDates;
  final bool readOnly;
}

class FormPage extends StatefulWidget {
  const FormPage({
    super.key,
    required this.title,
    required this.fields,
    required this.onSubmit,
    this.initial = const {},
    this.submitLabel = 'Save',
    this.success = 'Saved',
    this.draftKey,
  });

  final String title;
  final List<FieldSpec> fields;
  final Future<void> Function(Map<String, dynamic> values) onSubmit;
  final Map<String, dynamic> initial;
  final String submitLabel;
  final String success;
  final String? draftKey;

  @override
  State<FormPage> createState() => _FormPageState();
}

class _FormPageState extends State<FormPage> {
  final _form = GlobalKey<FormState>();
  final _values = <String, dynamic>{};
  final _controllers = <String, TextEditingController>{};
  bool _draftRestored = false;

  static const _textTypes = {FieldType.text, FieldType.multiline, FieldType.password, FieldType.integer, FieldType.decimal};

  @override
  void initState() {
    super.initState();
    _apply(widget.initial);
    _restoreDraft();
  }

  void _apply(Map<String, dynamic> source) {
    for (final field in widget.fields) {
      if (field.type == FieldType.section) continue;
      final value = source[field.key];
      if (_textTypes.contains(field.type)) {
        (_controllers[field.key] ??= TextEditingController()).text = value == null ? '' : '$value';
        _values[field.key] = _controllers[field.key]!.text;
      } else {
        _values[field.key] = switch (field.type) {
          FieldType.multi => List<String>.from(value ?? const []),
          FieldType.toggle => value == true,
          _ => value?.toString() ?? '',
        };
      }
    }
  }

  Future<void> _restoreDraft() async {
    if (widget.draftKey == null) return;
    final saved = (await SharedPreferences.getInstance()).getString('draft_${widget.draftKey}');
    if (saved == null || !mounted) return;
    setState(() {
      _apply(jsonDecode(saved) as Map<String, dynamic>);
      _draftRestored = true;
    });
  }

  Future<void> _saveDraft() async {
    if (widget.draftKey == null) return;
    final values = Map<String, dynamic>.from(_values);
    for (final field in widget.fields.where((f) => f.type == FieldType.password)) {
      values.remove(field.key);
    }
    await (await SharedPreferences.getInstance()).setString('draft_${widget.draftKey}', jsonEncode(values));
  }

  Future<void> _discardDraft() async {
    await (await SharedPreferences.getInstance()).remove('draft_${widget.draftKey}');
    if (!mounted) return;
    setState(() {
      _apply(widget.initial);
      _draftRestored = false;
    });
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _set(String key, dynamic value) {
    setState(() => _values[key] = value);
    _saveDraft();
  }

  Future<void> _submit() async {
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      Scrollable.ensureVisible(invalid.first.context, alignment: 0.1, duration: const Duration(milliseconds: 250));
      showMessage(context, 'Check the highlighted fields');
      return;
    }
    final result = <String, dynamic>{};
    for (final field in widget.fields) {
      if (field.type == FieldType.section) continue;
      final value = _values[field.key];
      result[field.key] = switch (field.type) {
        FieldType.integer => int.tryParse('$value'.trim()),
        FieldType.decimal => double.tryParse('$value'.trim()),
        FieldType.text || FieldType.multiline => '$value'.trim(),
        _ => value,
      };
    }
    final ok = await runAction(context, () => widget.onSubmit(result), success: widget.success);
    if (!ok || !mounted) return;
    if (widget.draftKey != null) await (await SharedPreferences.getInstance()).remove('draft_${widget.draftKey}');
    if (mounted) Navigator.pop(context, true);
  }

  String? _validate(FieldSpec field, String value) {
    final text = value.trim();
    if (text.isEmpty) return field.required ? '${field.label} is required' : null;
    if (field.type == FieldType.integer && int.tryParse(text) == null) return 'Enter a whole number';
    if (field.type == FieldType.decimal && double.tryParse(text) == null) return 'Enter a number';
    return field.validator?.call(text);
  }

  Widget _build(FieldSpec field) {
    final label = field.required ? '${field.label} *' : field.label;
    switch (field.type) {
      case FieldType.section:
        return SectionTitle(field.label);
      case FieldType.toggle:
        return SwitchListTile(title: Text(field.label), value: _values[field.key] == true, onChanged: (v) => _set(field.key, v));
      case FieldType.choice:
        final options = field.options ?? const {};
        final current = '${_values[field.key]}';
        return DropdownButtonFormField<String>(
          key: ValueKey('${field.key}$current${options.length}'),
          isExpanded: true,
          initialValue: options.containsKey(current) ? current : null,
          decoration: InputDecoration(labelText: label),
          items: [for (final o in options.entries) DropdownMenuItem(value: o.key, child: Text(o.value, overflow: TextOverflow.ellipsis))],
          onChanged: field.readOnly ? null : (v) => _set(field.key, v ?? ''),
          validator: (v) => field.required && v == null ? '${field.label} is required' : null,
        );
      case FieldType.multi:
        final selected = List<String>.from(_values[field.key] ?? const []);
        return InputDecorator(
          decoration: InputDecoration(labelText: label),
          child: Wrap(spacing: 6, children: [
            for (final o in (field.options ?? const <String, String>{}).entries)
              FilterChip(
                label: Text(o.value),
                selected: selected.contains(o.key),
                onSelected: (on) => _set(field.key, on ? [...selected, o.key] : selected.where((v) => v != o.key).toList()),
              ),
          ]),
        );
      case FieldType.date:
        return FormField<String>(
          key: ValueKey('${field.key}${_values[field.key]}'),
          validator: (_) => field.required && '${_values[field.key]}'.isEmpty ? '${field.label} is required' : null,
          builder: (state) => InkWell(
            onTap: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: DateTime.tryParse('${_values[field.key]}') ?? now,
                firstDate: DateTime(1900),
                lastDate: field.futureDates ? DateTime(now.year + 5) : now,
              );
              if (picked != null) _set(field.key, isoDate(picked));
            },
            child: InputDecorator(
              decoration: InputDecoration(labelText: label, errorText: state.errorText, suffixIcon: const Icon(Icons.calendar_today)),
              child: Text('${_values[field.key]}'),
            ),
          ),
        );
      default:
        final number = field.type == FieldType.integer || field.type == FieldType.decimal;
        return TextFormField(
          controller: _controllers[field.key],
          readOnly: field.readOnly,
          obscureText: field.type == FieldType.password,
          maxLines: field.type == FieldType.multiline ? 3 : 1,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
          decoration: InputDecoration(labelText: label),
          validator: (v) => _validate(field, v ?? ''),
          onChanged: (v) {
            _values[field.key] = v;
            _saveDraft();
          },
        );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Form(
          key: _form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_draftRestored)
                Card(child: ListTile(title: const Text('Saved draft restored'), trailing: TextButton(onPressed: _discardDraft, child: const Text('Discard')))),
              for (final field in widget.fields)
                if (field.visibleIf?.call(_values) ?? true) Padding(padding: const EdgeInsets.only(bottom: 12), child: _build(field)),
            ]),
          ),
        ),
        bottomNavigationBar: BottomActions([FilledButton(onPressed: _submit, child: Text(widget.submitLabel))]),
      );
}
