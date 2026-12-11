import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../../config/app_config.dart';

enum CaregiverVerification { authorized, denied, unavailable }

sealed class CaregiverLoginResult {
  const CaregiverLoginResult();
}

final class CaregiverOperationalLogin extends CaregiverLoginResult {
  final String accessToken;
  const CaregiverOperationalLogin(this.accessToken);
}

/// The credential is private to this library; it never enters the normal
/// session/store. Only read-only profile fields reach the setup screen.
final class CaregiverSetupRequired extends CaregiverLoginResult {
  final String _bootstrapToken;
  final DateTime expiresAt;
  final String fullName;
  final String email;
  final String? phoneNumber;
  final String householdName;
  final String householdCode;

  const CaregiverSetupRequired._(
    this._bootstrapToken, {
    required this.expiresAt,
    required this.fullName,
    required this.email,
    required this.phoneNumber,
    required this.householdName,
    required this.householdCode,
  });

  bool get expired => !DateTime.now().isBefore(expiresAt);
}

enum CaregiverSetupFailureKind { denied, invalidPassword, unavailable }

class CaregiverSetupFailure implements Exception {
  final CaregiverSetupFailureKind kind;
  const CaregiverSetupFailure(this.kind);

  String get message => switch (kind) {
    CaregiverSetupFailureKind.denied =>
      'Your setup session has expired or changed. Sign in with your current password.',
    CaregiverSetupFailureKind.invalidPassword =>
      'Choose a different password of 12–1024 characters and confirm it.',
    CaregiverSetupFailureKind.unavailable =>
      'Unable to confirm setup. Check your connection and retry, or sign in with your new password if setup already completed.',
  };
}

bool validCaregiverSetupPassword(String password, String confirmation) =>
    password.runes.length >= 12 &&
    password.runes.length <= 1024 &&
    password.trim().isNotEmpty &&
    password == confirmation;

final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$',
);

bool _nonempty(Object? value) => value is String && value.trim().isNotEmpty;

bool _actorProfile(Map actor) =>
    actor['role'] == 'CAREGIVER' &&
    actor.containsKey('patient_id') &&
    actor['patient_id'] == null &&
    actor['user_id'] is String &&
    _uuid.hasMatch(actor['user_id'] as String) &&
    actor['household_id'] is String &&
    _uuid.hasMatch(actor['household_id'] as String) &&
    _nonempty(actor['full_name']) &&
    _nonempty(actor['household_name']) &&
    _nonempty(actor['household_code']);

bool _sameHouseholdCode(Object? actual, String? expected) =>
    expected == null ||
    (actual is String &&
        actual.trim().toUpperCase() == expected.trim().toUpperCase());

/// Four segments are reserved for M2A bootstrap credentials, not bearers.
bool isCaregiverBootstrapToken(String token) => token.split('.').length == 4;


class CaregiverAuthApi {
  final http.Client _client;
  final Duration timeout;

  CaregiverAuthApi({
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  Future<HouseholdValidationResult> validateHousehold({
    required String householdCode,
  }) async {
    final uri = Uri.parse(
      '${AppConfig.backendBaseUrl}/api/v1/auth/household/validate',
    );
    try {
      final response = await _client
          .post(
            uri,
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({'household_code': householdCode}),
          )
          .timeout(timeout);
      if (response.statusCode == 404) {
        throw const HouseholdNotFoundFailure();
      }
      if (response.statusCode != 200) {
        throw const HouseholdValidationFailure();
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic> || decoded['valid'] != true) {
        throw const HouseholdNotFoundFailure();
      }
      final householdName = decoded['household_name'];
      if (householdName is! String || householdName.trim().isEmpty) {
        throw const HouseholdValidationFailure();
      }
      return HouseholdValidationResult(householdName.trim());
    } on TimeoutException {
      throw const HouseholdValidationFailure();
    } on HouseholdValidationException {
      rethrow;
    } on http.ClientException {
      throw const HouseholdValidationFailure();
    } on FormatException {
      throw const HouseholdValidationFailure();
    }
  }

  /// M2A verifies membership independently of resident assignments.
  /// An older backend without this route is unavailable, never authorized.
  Future<CaregiverVerification> verifyCaregiverSession(
    String accessToken, {
    String? householdCode,
  }) async {
    if (isCaregiverBootstrapToken(accessToken)) {
      return CaregiverVerification.denied;
    }
    try {
      final response = await _client.get(
        Uri.parse('${AppConfig.backendBaseUrl}/api/v1/auth/caregiver/session'),
        headers: {'authorization': 'Bearer $accessToken'},
      ).timeout(timeout);
      if (response.statusCode != 200) {
        return _verificationFailure(response.statusCode);
      }
      final actor = jsonDecode(response.body);
      if (actor is! Map || !actor.containsKey('role')) {
        return CaregiverVerification.unavailable;
      }
      if (actor['role'] != 'CAREGIVER' || actor['patient_id'] != null) {
        return CaregiverVerification.denied;
      }
      if (!_actorProfile(actor)) return CaregiverVerification.unavailable;
      return _sameHouseholdCode(actor['household_code'], householdCode)
          ? CaregiverVerification.authorized
          : CaregiverVerification.denied;
    } catch (_) {
      return CaregiverVerification.unavailable;
    }
  }

  /// A session proof is not authorization for an individual resident.
  /// This existing read requires both CAREGIVER and an active assignment.
  Future<CaregiverVerification> verifyPatientAssignment(
    String accessToken, {
    required String patientId,
  }) async {
    if (isCaregiverBootstrapToken(accessToken) || !_uuid.hasMatch(patientId)) {
      return CaregiverVerification.denied;
    }
    try {
      final uri = Uri.parse(
        '${AppConfig.backendBaseUrl}/api/v1/reminder-templates',
      ).replace(queryParameters: {'patient_id': patientId, 'limit': '1'});
      final response = await _client.get(
        uri, headers: {'authorization': 'Bearer $accessToken'},
      ).timeout(timeout);
      if (response.statusCode != 200) {
        return _verificationFailure(response.statusCode, assignmentProbe: true);
      }
      final decoded = jsonDecode(response.body);
      return decoded is Map && decoded['items'] is List
          ? CaregiverVerification.authorized
          : CaregiverVerification.unavailable;
    } catch (_) {
      return CaregiverVerification.unavailable;
    }
  }

  CaregiverVerification _verificationFailure(
    int status, {bool assignmentProbe = false}
  ) {
    if (status == 401 || status == 403 || (assignmentProbe && status == 404)) {
      return CaregiverVerification.denied;
    }
    return CaregiverVerification.unavailable;
  }

  Future<CaregiverLoginResult> login({
    required String householdCode,
    required String email,
    required String password,
  }) async {
    final Uri uri = Uri.parse(
      '${AppConfig.backendBaseUrl}/api/v1/auth/caregiver/login',
    );
    try {
      final http.Response response = await _client
          .post(
            uri,
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({
              'household_code': householdCode,
              'email': email,
              'password': password,
            }),
          )
          .timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (kDebugMode) {
          debugPrint('Caregiver login: HTTP ${response.statusCode} from $uri.');
        }
        throw CaregiverLoginFailure('Unable to sign in. Check your details.');
      }
      try {
        final Object? decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Response must be a JSON object.');
        }
        final Object? tokenType = decoded['token_type'];
        // The deployed response model defaults token_type to "bearer", so
        // FastAPI may omit it while still returning a valid login response.
        if (tokenType != null &&
            (tokenType is! String || tokenType.toLowerCase() != 'bearer')) {
          throw const FormatException('Unsupported token type.');
        }
        final actor = decoded['actor'];
        final role = actor is Map<String, dynamic> ? actor['role'] : null;
        if (role == 'CARE_ADMIN') {
          throw const CaregiverLoginFailure(
            'This account is for web administration only. Sign in with a caregiver account.',
          );
        }
        if (role != 'CAREGIVER') {
          throw const CaregiverLoginFailure(
            'Unable to verify caregiver access. Please sign in again.',
          );
        }
        if (actor is! Map<String, dynamic> || actor['patient_id'] != null ||
            (actor.containsKey('household_code') &&
                !_sameHouseholdCode(actor['household_code'], householdCode))) {
          throw const FormatException('Invalid caregiver identity.');
        }
        if (decoded['setup_required'] == true) {
          final bootstrap = decoded['bootstrap_token'];
          final expiresAt = decoded['expires_at'];
          final parsedExpiry = expiresAt is String
              ? DateTime.tryParse(expiresAt)
              : null;
          final phone = decoded['phone_number'];
          final registeredEmail = decoded['email'];
          if (decoded.containsKey('access_token') ||
              bootstrap is! String ||
              !isCaregiverBootstrapToken(bootstrap) ||
              bootstrap.length > 4096 ||
              !_uuid.hasMatch(bootstrap.split('.').first) ||
              !bootstrap.split('.').skip(1).every(
                (part) => RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(part),
              ) ||
              tokenType != 'bearer' ||
              parsedExpiry == null ||
              !parsedExpiry.isUtc ||
              !DateTime.now().isBefore(parsedExpiry) ||
              !_actorProfile(actor) ||
              !_sameHouseholdCode(actor['household_code'], householdCode) ||
              registeredEmail is! String ||
              registeredEmail.trim().toLowerCase() != email.trim().toLowerCase() ||
              !decoded.containsKey('phone_number') ||
              (phone != null && phone is! String)) {
            throw const FormatException('Invalid setup response.');
          }
          return CaregiverSetupRequired._(
            bootstrap,
            expiresAt: parsedExpiry,
            fullName: actor['full_name'] as String,
            email: registeredEmail,
            phoneNumber: phone as String?,
            householdName: actor['household_name'] as String,
            householdCode: actor['household_code'] as String,
          );
        }
        final accessToken = decoded['access_token'];
        if ((decoded.containsKey('setup_required') &&
                decoded['setup_required'] != false) ||
            decoded.containsKey('bootstrap_token') ||
            accessToken is! String ||
            accessToken.trim().isEmpty ||
            isCaregiverBootstrapToken(accessToken)) {
          throw const FormatException('Invalid operational login response.');
        }
        return CaregiverOperationalLogin(accessToken);
      } on FormatException catch (_, stackTrace) {
        _debugLoginFailure('Invalid login response.', stackTrace);
        throw CaregiverLoginFailure('Unable to sign in. Please try again.');
      }
    } on TimeoutException catch (_, stackTrace) {
      _debugLoginFailure('Login request timed out.', stackTrace);
      throw CaregiverLoginFailure('Unable to connect. Please try again.');
    } on CaregiverLoginFailure {
      rethrow;
    } on http.ClientException catch (_, stackTrace) {
      _debugLoginFailure('Login network request failed.', stackTrace);
      throw CaregiverLoginFailure('Unable to connect. Please try again.');
    }
  }

  Future<void> completeSetup(
    CaregiverSetupRequired setup, {
    required String newPassword,
    required String confirmPassword,
  }) async {
    if (setup.expired) {
      throw const CaregiverSetupFailure(CaregiverSetupFailureKind.denied);
    }
    if (!validCaregiverSetupPassword(newPassword, confirmPassword)) {
      throw const CaregiverSetupFailure(CaregiverSetupFailureKind.invalidPassword);
    }
    try {
      final response = await _client.post(
        Uri.parse('${AppConfig.backendBaseUrl}/api/v1/auth/caregiver/setup'),
        headers: {
          'authorization': 'Bearer ${setup._bootstrapToken}',
          'content-type': 'application/json',
        },
        body: jsonEncode({
          'new_password': newPassword,
          'confirm_password': confirmPassword,
        }),
      ).timeout(timeout);
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const CaregiverSetupFailure(CaregiverSetupFailureKind.denied);
      }
      if (response.statusCode == 422) {
        throw const CaregiverSetupFailure(CaregiverSetupFailureKind.invalidPassword);
      }
      if (response.statusCode != 200) {
        throw const CaregiverSetupFailure(CaregiverSetupFailureKind.unavailable);
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map ||
          decoded['status'] != 'SETUP_COMPLETE' ||
          decoded['login_required'] != true ||
          decoded.containsKey('access_token') ||
          decoded.containsKey('bootstrap_token')) {
        throw const CaregiverSetupFailure(CaregiverSetupFailureKind.unavailable);
      }
    } on CaregiverSetupFailure {
      rethrow;
    } catch (_) {
      // Upstream response, password and credential never reach diagnostics.
      throw const CaregiverSetupFailure(CaregiverSetupFailureKind.unavailable);
    }
  }
}

void _debugLoginFailure(String context, StackTrace stackTrace) {
  if (!kDebugMode) return;
  debugPrint('Caregiver login: $context');
  debugPrintStack(stackTrace: stackTrace);
}

class CaregiverLoginFailure implements Exception {
  final String message;

  const CaregiverLoginFailure(this.message);
}

class HouseholdValidationResult {
  final String householdName;
  const HouseholdValidationResult(this.householdName);
}

sealed class HouseholdValidationException implements Exception {
  final String message;
  const HouseholdValidationException(this.message);
}

class HouseholdNotFoundFailure extends HouseholdValidationException {
  const HouseholdNotFoundFailure()
    : super(
        'We couldn’t find that household code. Check the code and try again.',
      );
}

class HouseholdValidationFailure extends HouseholdValidationException {
  const HouseholdValidationFailure()
    : super(
        'We couldn’t verify the household right now. Check your connection and try again.',
      );
}
