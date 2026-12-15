Map<String, dynamic> caregiverActor({String householdCode = 'AAAA-BBBB'}) => {
  'user_id': '11111111-1111-1111-1111-111111111111',
  'full_name': 'Synthetic Caregiver',
  'role': 'CAREGIVER',
  'household_id': '22222222-2222-2222-2222-222222222222',
  'household_name': 'Synthetic Household',
  'household_code': householdCode,
  'patient_id': null,
};

const bootstrapToken = '33333333-3333-3333-3333-333333333333.header.claims.signature';

Map<String, dynamic> pendingLogin({DateTime? expiresAt}) => {
  'setup_required': true,
  'bootstrap_token': bootstrapToken,
  'token_type': 'bearer',
  'expires_at': (expiresAt ?? DateTime.now().toUtc().add(const Duration(minutes: 20))).toIso8601String(),
  'actor': caregiverActor(),
  'email': 'care@example.test',
  'phone_number': '09123456789',
};

const permanentPassword = 'new-fictional-password';
