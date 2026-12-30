int ageInYears(DateTime birthDate, [DateTime? today]) {
  final now = today ?? DateTime.now();
  var age = now.year - birthDate.year;
  if (now.month < birthDate.month || (now.month == birthDate.month && now.day < birthDate.day)) age--;
  return age < 0 ? 0 : age;
}

String ageCategory(DateTime birthDate, [DateTime? today]) {
  final age = ageInYears(birthDate, today);
  if (age < 1) return 'infant';
  if (age < 3) return 'toddler';
  if (age < 6) return 'preschool';
  if (age < 13) return 'child';
  if (age < 18) return 'adolescent';
  if (age < 60) return 'adult';
  return 'senior';
}

Set<String> vulnerabilityFlags(Map<String, dynamic> health) {
  final conditions = List<String>.from(health['conditions'] ?? const []);
  final restrictions = List<String>.from(health['restrictions'] ?? const []);
  final allergies = List<String>.from(health['allergies'] ?? const []);
  final special = (health['specialNutrition'] ?? '').toString().trim();
  return {
    if (health['pregnant'] == true) 'pregnant',
    if (health['lactating'] == true) 'lactating',
    if (conditions.contains('diabetes')) 'diabetic',
    if (health['disability'] == true) 'disability',
    if (conditions.isNotEmpty) 'chronic',
    if (restrictions.isNotEmpty || allergies.isNotEmpty || special.isNotEmpty) 'specialDiet',
  };
}
