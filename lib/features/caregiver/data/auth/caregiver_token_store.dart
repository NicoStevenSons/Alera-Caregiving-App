import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'caregiver_auth_api.dart';

enum SessionType { caregiver, elderlyPatient }

class StoredSession {
  final String token;
  final SessionType type;
  final String? householdCode;
  final String? patientId;
  final bool verifiedCaregiver;

  const StoredSession(
    this.token,
    this.type, {
    this.householdCode,
    this.patientId,
    this.verifiedCaregiver = false,
  });
}

abstract interface class CaregiverTokenStore {
  Future<StoredSession?> readSession();
  Future<void> writeSession(StoredSession session);
  Future<void> clearSession();
}

class SecureCaregiverTokenStore implements CaregiverTokenStore {
  static const String _sessionKey = 'alera_session';
  static const String _legacyTokenKey = 'caregiver_access_token';
  final FlutterSecureStorage _storage;

  SecureCaregiverTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  @override
  Future<StoredSession?> readSession() async {
    final raw = await _storage.read(key: _sessionKey);
    if (raw == null) {
      // Untyped legacy tokens cannot establish a caregiver role.
      await clearSession();
      return null;
    }
    try {
      final value = jsonDecode(raw);
      if (value is! Map<String, dynamic>) throw const FormatException();
      final token = value['token'];
      final type = switch (value['type']) {
        'caregiver' => SessionType.caregiver,
        'elderly_patient' => SessionType.elderlyPatient,
        _ => null,
      };
      if (token is! String || token.trim().isEmpty || type == null) {
        throw const FormatException();
      }

      if (type == SessionType.caregiver &&
          (value['role'] != 'CAREGIVER' || isCaregiverBootstrapToken(token))) {
        throw const FormatException();
      }
      final householdCode = value['household_code'];
      final patientId = value['patient_id'];

      if (type == SessionType.elderlyPatient) {
        if (patientId is! String ||
            !RegExp(
              r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$',
            ).hasMatch(patientId)) {
          throw const FormatException();
        }
      }

      return StoredSession(
        token,
        type,
        verifiedCaregiver: type == SessionType.caregiver,
        householdCode: householdCode is String && householdCode.isNotEmpty
            ? householdCode
            : null,
        patientId: type == SessionType.elderlyPatient
            ? (patientId as String).toLowerCase()
            : null,
      );
    } on FormatException {
      await clearSession();
      return null;
    }
  }

  @override
  Future<void> writeSession(StoredSession session) async {
    if (session.type == SessionType.caregiver &&
        (!session.verifiedCaregiver || isCaregiverBootstrapToken(session.token))) {
      throw const FormatException('Caregiver role has not been verified.');
    }
    //validation
    if (session.type == SessionType.elderlyPatient) {
      final id = session.patientId;

      if (id == null ||
          !RegExp(
            r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$',
          ).hasMatch(id)) {
        throw const FormatException(
          'An elderly patient session requires a valid patient ID.',
        );
      }
    }
    await _storage.write(
      key: _sessionKey,
      value: jsonEncode({
        'token': session.token,
        'type': session.type == SessionType.caregiver
            ? 'caregiver'
            : 'elderly_patient',
        if (session.type == SessionType.caregiver) 'role': 'CAREGIVER',
        if (session.householdCode != null)
          'household_code': session.householdCode,
        if (session.patientId != null) 'patient_id': session.patientId,
      }),
    );
    await _storage.delete(key: _legacyTokenKey);
  }

  @override
  Future<void> clearSession() async {
    try {
      await _storage.delete(key: _sessionKey);
    } finally {
      await _storage.delete(key: _legacyTokenKey);
    }
  }
}
