import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/utils/format.dart';
import '../../forms/citizen_fields.dart';
import '../../forms/form_page.dart';
import '../../services/firestore_service.dart';
import '../shared/entity_screen.dart';

const activeStatus = FieldSpec('status', 'Status', type: FieldType.choice, options: activeStatusLabels, required: true);

const location = [
  FieldSpec('latitude', 'Latitude', type: FieldType.decimal, validator: latitude),
  FieldSpec('longitude', 'Longitude', type: FieldType.decimal, validator: longitude),
];

String? latitude(String v) => (double.tryParse(v)?.abs() ?? 999) <= 90 ? null : 'Between -90 and 90';
String? longitude(String v) => (double.tryParse(v)?.abs() ?? 999) <= 180 ? null : 'Between -180 and 180';
String? positive(String v) => (num.tryParse(v) ?? 0) > 0 ? null : 'Must be more than zero';

Widget districtsScreen() => EntityScreen(
      title: 'District',
      collection: 'districts',
      titleOf: (d) => '${d['name']}',
      subtitleOf: (d) => '${d['state']}',
      defaults: const {'status': 'active'},
      fields: (_) => const [FieldSpec('name', 'District name', required: true), FieldSpec('state', 'State', required: true), activeStatus],
    );

Widget blocksScreen(Map<String, String> districts) => EntityScreen(
      title: 'Block',
      collection: 'blocks',
      titleOf: (d) => '${d['name']}',
      subtitleOf: (d) => '${d['district']}',
      defaults: const {'status': 'active'},
      fields: (_) => [
        const FieldSpec('name', 'Block name', required: true),
        FieldSpec('district', 'District', type: FieldType.choice, options: {for (final n in districts.values) n: n}, required: true),
        activeStatus,
      ],
    );

Widget localBodiesScreen(Map<String, String> districts, Map<String, String> blocks, Map<String, String> officers) => EntityScreen(
      title: 'Local body',
      collection: 'local_bodies',
      titleOf: (d) => '${d['name']}',
      subtitleOf: (d) => '${localBodyTypeLabels[d['type']] ?? ''} · ${d['district']}',
      defaults: const {'status': 'active'},
      fields: (_) => [
        const FieldSpec('name', 'Local body name', required: true),
        const FieldSpec('type', 'Type', type: FieldType.choice, options: localBodyTypeLabels, required: true),
        FieldSpec('district', 'District', type: FieldType.choice, options: {for (final n in districts.values) n: n}, required: true),
        FieldSpec('block', 'Block (where applicable)', type: FieldType.choice, options: {for (final n in blocks.values) n: n}),
        const FieldSpec('address', 'Address', type: FieldType.multiline, required: true),
        const FieldSpec('contact', 'Contact number', validator: phoneValidator, required: true),
        FieldSpec('officerName', 'Responsible officer', type: FieldType.choice, options: {for (final n in officers.values) n: n}),
        ...location,
        activeStatus,
      ],
    );

Widget wardsScreen(Map<String, String> bodies) => EntityScreen(
      title: 'Ward',
      collection: 'wards',
      titleOf: (d) => '${bodies[d['localBodyId']] ?? ''} · ${d['name']}',
      subtitleOf: (d) => 'Ward number ${d['number']}',
      defaults: const {'status': 'active'},
      fields: (_) => [
        FieldSpec('localBodyId', 'Local body', type: FieldType.choice, options: bodies, required: true),
        const FieldSpec('name', 'Ward name', required: true),
        const FieldSpec('number', 'Ward number', type: FieldType.integer, required: true, validator: positive),
        activeStatus,
      ],
    );

Widget godownsScreen(Map<String, String> districts, Map<String, String> bodies, {void Function(BuildContext, String, Json, VoidCallback)? onOpen}) => EntityScreen(
      title: 'Godown',
      collection: 'godowns',
      titleOf: (d) => '${d['name']}',
      subtitleOf: (d) => '${d['district']} · Manager: ${d['managerName'] ?? 'not assigned'}',
      defaults: const {'status': 'active'},
      onOpen: onOpen,
      fields: (_) => [
        const FieldSpec('name', 'Godown name', required: true),
        const FieldSpec('address', 'Address', type: FieldType.multiline, required: true),
        FieldSpec('district', 'District', type: FieldType.choice, options: {for (final n in districts.values) n: n}, required: true),
        FieldSpec('localBodyId', 'Local body', type: FieldType.choice, options: bodies, required: true),
        const FieldSpec('contact', 'Contact number', validator: phoneValidator, required: true),
        ...location,
        const FieldSpec('storageCapacity', 'Storage capacity (kg)', type: FieldType.integer, required: true, validator: positive),
        activeStatus,
      ],
    );

Widget itemsScreen({bool embedded = false}) => EntityScreen(
      title: 'Item',
      collection: 'items',
      embedded: embedded,
      titleOf: (d) => '${d['name']}',
      subtitleOf: (d) => '${itemCategoryLabels[d['category']] ?? ''} · package ${formatQuantity(d['packageSize'] ?? 0, d['unit'])}',
      defaults: const {'status': 'active', 'unit': 'g'},
      toForm: (d) {
        final factor = d['unit'] == 'pcs' ? 1 : 1000;
        return {...d, 'packageSize': (d['packageSize'] as num) / factor, 'minStock': (d['minStock'] as num? ?? 0) / factor};
      },
      fromForm: (values, creating) {
        final factor = values['unit'] == 'pcs' ? 1 : 1000;
        final record = {
          ...values,
          'packageSize': ((values['packageSize'] as double) * factor).round(),
          'minStock': (((values['minStock'] as double?) ?? 0) * factor).round(),
        };
        if (!creating) {
          record.remove('packageSize');
          record.remove('unit');
        }
        return record;
      },
      fields: (creating) => [
        const FieldSpec('name', 'Item name', required: true),
        const FieldSpec('category', 'Category', type: FieldType.choice, options: itemCategoryLabels, required: true),
        const FieldSpec('description', 'Description', type: FieldType.multiline),
        FieldSpec('unit', 'Unit', type: FieldType.choice, options: baseUnitLabels, required: true, readOnly: !creating),
        FieldSpec('packageSize', 'Package size (kg, litres or pieces)', type: FieldType.decimal, required: true, validator: positive, readOnly: !creating),
        const FieldSpec('minStock', 'Minimum stock level (kg, litres or pieces)', type: FieldType.decimal),
        const FieldSpec('storage', 'Storage requirements'),
        const FieldSpec('nutrition', 'Nutritional information'),
        const FieldSpec('allergens', 'Allergens', type: FieldType.multi, options: allergenLabels),
        const FieldSpec('suitableFor', 'Suitable for these diets', type: FieldType.multi, options: restrictionLabels),
        const FieldSpec('perishable', 'Perishable (expiry date required)', type: FieldType.toggle),
        activeStatus,
      ],
    );

Widget rulesScreen(Map<String, Json> items) => EntityScreen(
      title: 'Nutrition rule',
      collection: 'nutrition_rules',
      titleOf: (d) => '${items[d['itemId']]?['name'] ?? d['itemId']}',
      subtitleOf: (d) => '${formatQuantity(d['dailyRequirement'], d['unit'])} per person per day · v${d['version']} · ${d['approved'] == true ? 'approved' : 'not approved'}',
      fields: (_) => [
        FieldSpec('itemId', 'Item', type: FieldType.choice, required: true, options: {for (final e in items.entries) e.key: '${e.value['name']}'}),
        const FieldSpec('dailyRequirement', 'Daily requirement in g, ml or pieces (demonstration value)', type: FieldType.integer, required: true, validator: positive),
        const FieldSpec('ageCategories', 'Age categories (none means all)', type: FieldType.multi, options: ageCategoryLabels),
        const FieldSpec('requiredFlags', 'Only for these groups (none means all)', type: FieldType.multi, options: vulnerabilityLabels),
        const FieldSpec('excludedFlags', 'Never for these groups', type: FieldType.multi, options: vulnerabilityLabels),
        const FieldSpec('approved', 'Approved for use in allocation', type: FieldType.toggle),
      ],
      toForm: (d) => d,
      fromForm: (values, creating) => {
        ...values,
        'category': items[values['itemId']]?['category'],
        'unit': items[values['itemId']]?['unit'],
        'version': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      },
    );

List<FieldSpec> campFields(Map<String, String> bodies, Map<String, String> wards, Map<String, String> coordinators) => [
      const FieldSpec('name', 'Camp name', required: true),
      const FieldSpec('registrationNumber', 'Registration number', required: true),
      FieldSpec('localBodyId', 'Primary local body', type: FieldType.choice, options: bodies, required: true),
      FieldSpec('localBodyIds', 'Associated local bodies', type: FieldType.multi, options: bodies),
      FieldSpec('wardIds', 'Associated wards', type: FieldType.multi, options: wards),
      const FieldSpec('address', 'Camp address', type: FieldType.multiline, required: true),
      ...location,
      const FieldSpec('contact', 'Contact number', required: true, validator: phoneValidator),
      FieldSpec('coordinator', 'Camp coordinator', type: FieldType.choice, options: {for (final n in coordinators.values) n: n}),
      const FieldSpec('maxCapacity', 'Maximum capacity', type: FieldType.integer, required: true, validator: positive),
      const FieldSpec('openingDate', 'Opening date', type: FieldType.date, required: true, futureDates: true),
      const FieldSpec('closingDate', 'Expected closing date', type: FieldType.date, futureDates: true),
      const FieldSpec('facilities', 'Available facilities', type: FieldType.multi, options: facilityLabels),
      const FieldSpec('status', 'Status', type: FieldType.choice, options: campStatusLabels, required: true),
    ];
