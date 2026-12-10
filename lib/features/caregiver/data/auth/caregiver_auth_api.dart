import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../../config/app_config.dart';

enum CaregiverVerification { authorized, denied, unavailable }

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

  /// The patient list alone permits CARE_ADMIN on pre-M1A master.
  /// Both revisions require CAREGIVER and an active assignment for the
  /// read-only reminder-template list. Require positive proof, not a 404.
  Future<CaregiverVerification> verifyCaregiverSession(
    String accessToken, {
    String? patientId,
  }) async {
    final headers = {'authorization': 'Bearer $accessToken'};
    final uuid = RegExp(
      r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$',
    );
    try {
      if (patientId == null) {
        final response = await _client
            .get(
              Uri.parse('${AppConfig.backendBaseUrl}/api/v1/patients?limit=1'),
              headers: headers,
            )
            .timeout(timeout);
        if (response.statusCode != 200) {
          return _verificationFailure(response.statusCode);
        }
        final decoded = jsonDecode(response.body);
        final items = decoded is Map ? decoded['items'] : null;
        if (items is! List) return CaregiverVerification.unavailable;
        if (items.isEmpty) return CaregiverVerification.denied;
        if (items.first is! Map) return CaregiverVerification.unavailable;
        final id = (items.first as Map)['patient_id'];
        if (id is! String || !uuid.hasMatch(id)) {
          return CaregiverVerification.unavailable;
        }
        patientId = id;
      }
      if (!uuid.hasMatch(patientId)) return CaregiverVerification.denied;
      final uri = Uri.parse(
        '${AppConfig.backendBaseUrl}/api/v1/reminder-templates',
      ).replace(queryParameters: {'patient_id': patientId, 'limit': '1'});
      final response = await _client.get(uri, headers: headers).timeout(timeout);
      if (response.statusCode != 200) {
        return _verificationFailure(response.statusCode, assignmentProbe: true);
      }
      final decoded = jsonDecode(response.body);
      return decoded is Map && decoded['items'] is List
          ? CaregiverVerification.authorized
          : CaregiverVerification.unavailable;
    } catch (_) {
      // Timeouts, transport errors and malformed responses do not revoke a
      // credential. No patient content, bearer or upstream error is logged.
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

  Future<String> login({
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
        final Object? accessToken = decoded['access_token'];
        final Object? tokenType = decoded['token_type'];
        if (accessToken is! String || accessToken.trim().isEmpty) {
          throw const FormatException('Missing bearer access token.');
        }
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
        return accessToken;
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
