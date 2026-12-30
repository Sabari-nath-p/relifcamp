class Roles {
  static const admin = 'admin';
  static const officer = 'officer';
  static const volunteer = 'volunteer';
  static const godown = 'godown_manager';
  static const citizen = 'citizen';
}

const roleLabels = {
  Roles.admin: 'Administrator',
  Roles.officer: 'Government Officer',
  Roles.volunteer: 'Volunteer',
  Roles.godown: 'Godown Manager',
  Roles.citizen: 'Citizen',
};

const ageCategoryLabels = {
  'infant': 'Infant (under 1)',
  'toddler': 'Toddler (1-2)',
  'preschool': 'Preschool (3-5)',
  'child': 'Child (6-12)',
  'adolescent': 'Adolescent (13-17)',
  'adult': 'Adult (18-59)',
  'senior': 'Senior (60+)',
};

const vulnerabilityLabels = {
  'pregnant': 'Pregnant woman',
  'lactating': 'Lactating mother',
  'diabetic': 'Diabetic',
  'disability': 'Person with disability',
  'chronic': 'Chronic illness',
  'specialDiet': 'Special dietary needs',
};

const conditionLabels = {
  'diabetes': 'Diabetes',
  'hypertension': 'Hypertension',
  'cardiac': 'Cardiac disease',
  'kidney': 'Kidney disease',
  'respiratory': 'Respiratory disease',
  'otherChronic': 'Other chronic condition',
};

const restrictionLabels = {
  'vegetarian': 'Vegetarian',
  'vegan': 'Vegan',
  'lowSugar': 'Low sugar',
  'lowSalt': 'Low salt',
  'glutenFree': 'Gluten free',
};

const allergenLabels = {
  'dairy': 'Dairy',
  'gluten': 'Gluten',
  'nuts': 'Nuts',
  'soy': 'Soy',
  'egg': 'Egg',
  'fish': 'Fish',
};

const facilityLabels = {
  'water': 'Drinking water',
  'electricity': 'Electricity',
  'medical': 'Medical support',
  'toilets': 'Toilets',
  'kitchen': 'Kitchen',
  'sleeping': 'Sleeping facilities',
  'accessibility': 'Accessibility facilities',
};

const campStatusLabels = {
  'planned': 'Planned',
  'active': 'Active',
  'full': 'Full',
  'temporarily_closed': 'Temporarily closed',
  'closed': 'Closed',
};

const activeStatusLabels = {'active': 'Active', 'inactive': 'Inactive'};

const localBodyTypeLabels = {
  'grama_panchayat': 'Grama Panchayat',
  'municipality': 'Municipality',
  'corporation': 'Municipal Corporation',
};

const itemCategoryLabels = {
  'grains': 'Grains',
  'pulses': 'Pulses',
  'vegetables': 'Vegetables',
  'fruits': 'Fruits',
  'dairy': 'Dairy products',
  'packaged': 'Packaged food',
  'water': 'Drinking water',
  'infant': 'Infant nutrition',
  'supplementary': 'Approved supplementary food',
  'hygiene': 'Hygiene products',
  'other': 'Other essential supplies',
};

const baseUnitLabels = {'g': 'Grams / kilograms', 'ml': 'Millilitres / litres', 'pcs': 'Pieces / packets / boxes'};

const stockSourceLabels = {
  'government': 'Government supply',
  'ngo': 'NGO donation',
  'public': 'Public donation',
  'purchased': 'Purchased stock',
  'transferred': 'Transferred stock',
};

const urgencyLabels = {'normal': 'Normal', 'high': 'High', 'critical': 'Critical'};

const requestStatusLabels = {
  'pending': 'Pending',
  'under_review': 'Under review',
  'correction_required': 'Correction required',
  'approved': 'Approved',
  'rejected': 'Rejected',
  'partially_allocated': 'Partially allocated',
  'allocated': 'Allocated',
  'in_transit': 'In transit',
  'fulfilled': 'Fulfilled',
  'cancelled': 'Cancelled',
};

const shipmentStages = {
  'requested': 'Supply requested',
  'approved': 'Allocation approved',
  'reserved': 'Stock reserved',
  'packing': 'Packing started',
  'packed': 'Packed',
  'dispatched': 'Dispatched',
  'in_transit': 'In transit',
  'arrived': 'Arrived at camp',
  'received': 'Receipt confirmed',
};

const shipmentTransitions = {
  'reserved': ['packing'],
  'packing': ['packed'],
  'packed': ['dispatched'],
  'dispatched': ['in_transit', 'arrived'],
  'in_transit': ['in_transit', 'arrived'],
  'arrived': <String>[],
  'received': <String>[],
};

const distributionTypeLabels = {'individual': 'Individual', 'household': 'Household'};

const genderLabels = {'female': 'Female', 'male': 'Male', 'other': 'Other'};

const govIdTypeLabels = {
  'none': 'No identity document',
  'voter': 'Voter ID (synthetic)',
  'ration': 'Ration card (synthetic)',
  'driving': 'Driving licence (synthetic)',
  'other': 'Other (synthetic)',
};
