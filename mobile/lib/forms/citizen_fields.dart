import '../core/constants/constants.dart';
import '../services/firestore_service.dart';
import 'form_page.dart';

String? phoneValidator(String value) => value.replaceAll(RegExp(r'\D'), '').length >= 10 ? null : 'Enter at least 10 digits';

class CitizenFormOptions {
  CitizenFormOptions(this.localBodies, this.wards);

  final Map<String, Json> localBodies;
  final Map<String, Json> wards;

  static Future<CitizenFormOptions> load([List<String>? only]) async {
    final bodies = await store.map(store.col('local_bodies'));
    if (only != null) bodies.removeWhere((id, _) => !only.contains(id));
    return CitizenFormOptions(bodies, await store.map(store.col('wards')));
  }

  Map<String, String> get bodyNames => {for (final e in localBodies.entries) e.key: '${e.value['name']}'};

  Map<String, String> get wardNames => {
        for (final e in wards.entries)
          if (localBodies.containsKey(e.value['localBodyId'])) e.key: '${localBodies[e.value['localBodyId']]!['name']} - ${e.value['name']}',
      };

  Map<String, dynamic> complete(Map<String, dynamic> values) {
    final body = localBodies[values['localBodyId']];
    return {...values, 'district': body?['district'] ?? '', 'block': body?['block'] ?? ''};
  }
}

List<FieldSpec> citizenFields(CitizenFormOptions options) {
  bool female(Map<String, dynamic> v) => v['gender'] == 'female';
  return [
    const FieldSpec.section('Personal information'),
    const FieldSpec('fullName', 'Full name', required: true),
    const FieldSpec('dob', 'Date of birth', type: FieldType.date, required: true),
    const FieldSpec('gender', 'Gender', type: FieldType.choice, options: genderLabels, required: true),
    const FieldSpec('phone', 'Phone number', validator: phoneValidator),
    const FieldSpec('altPhone', 'Alternative phone'),
    const FieldSpec('emergencyContact', 'Emergency contact'),
    const FieldSpec('bloodGroup', 'Blood group'),
    const FieldSpec('govIdType', 'Government ID type', type: FieldType.choice, options: govIdTypeLabels),
    const FieldSpec('govIdRef', 'Government ID reference (synthetic)'),
    FieldSpec('maskedAadhaar', 'Masked Aadhaar (optional)', validator: (v) => RegExp(r'^X{4}-X{4}-\d{4}$').hasMatch(v) ? null : 'Use XXXX-XXXX-1234'),
    const FieldSpec.section('Address'),
    const FieldSpec('houseName', 'House name'),
    const FieldSpec('houseNumber', 'House number'),
    const FieldSpec('street', 'Street'),
    FieldSpec('localBodyId', 'Local body', type: FieldType.choice, options: options.bodyNames, required: true),
    FieldSpec('wardId', 'Ward', type: FieldType.choice, options: options.wardNames, required: true),
    const FieldSpec('postalCode', 'Postal code'),
    const FieldSpec('address', 'Complete address', type: FieldType.multiline, required: true),
    const FieldSpec.section('Household'),
    const FieldSpec('householdId', 'Existing household ID (blank creates one)'),
    const FieldSpec('relationship', 'Relationship to family head (Self for the head)'),
    const FieldSpec.section('Health and diet (as reported)'),
    FieldSpec('pregnant', 'Pregnant', type: FieldType.toggle, visibleIf: female),
    FieldSpec('lactating', 'Lactating mother', type: FieldType.toggle, visibleIf: female),
    const FieldSpec('disability', 'Person with disability', type: FieldType.toggle),
    const FieldSpec('mobility', 'Needs mobility assistance', type: FieldType.toggle),
    const FieldSpec('conditions', 'Medical conditions', type: FieldType.multi, options: conditionLabels),
    const FieldSpec('allergies', 'Food allergies', type: FieldType.multi, options: allergenLabels),
    const FieldSpec('restrictions', 'Dietary restrictions', type: FieldType.multi, options: restrictionLabels),
    const FieldSpec('specialNutrition', 'Special nutritional requirements'),
    const FieldSpec('notes', 'Additional medical notes', type: FieldType.multiline),
  ];
}
