import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../caregiver/data/auth/caregiver_session_controller.dart';
import '../../../caregiver/data/auth/caregiver_token_store.dart';

class PatientVitalReading {
  const PatientVitalReading({
    required this.eventId,
    required this.recordedAt,
    required this.value,
  });
  final String eventId;
  final DateTime recordedAt;
  final num value;
}

class PatientVitalHistoryPage {
  const PatientVitalHistoryPage({
    required this.items,
    required this.nextCursor,
  });
  final List<PatientVitalReading> items;
  final String? nextCursor;
}

class PatientVitalHistoryFailure implements Exception {
  const PatientVitalHistoryFailure(this.message);
  final String message;
}

class HealthEventApiService {
  final String baseUrl;
  final String patientId;

  const HealthEventApiService({required this.baseUrl, required this.patientId});

  Future<PatientVitalHistoryPage> fetchPatientHistory({
    required String metricType,
    String? cursor,
    CaregiverSessionController? session,
    http.Client? client,
  }) async {
    final active = session ?? CaregiverSessionController.instance;
    final token = active.accessToken;
    if (active.sessionType != SessionType.elderlyPatient ||
        active.patientId?.toLowerCase() != patientId.toLowerCase() ||
        token == null ||
        token.isEmpty) {
      throw const PatientVitalHistoryFailure('Please sign in again.');
    }
    final uri = Uri.parse(
      '$baseUrl/api/v1/health-events/history',
    ).replace(queryParameters: {'metric_type': metricType, 'cursor': ?cursor});
    final response =
        await (client == null
                ? http.get(uri, headers: {'authorization': 'Bearer $token'})
                : client.get(uri, headers: {'authorization': 'Bearer $token'}))
            .timeout(const Duration(seconds: 15));
    if (active.accessToken != token ||
        active.patientId?.toLowerCase() != patientId.toLowerCase()) {
      throw const PatientVitalHistoryFailure('Please sign in again.');
    }
    if (response.statusCode == 401) {
      await active.clearInvalidSession();
      throw const PatientVitalHistoryFailure('Please sign in again.');
    }
    if (response.statusCode != 200) {
      throw const PatientVitalHistoryFailure(
        'Unable to load history. Please try again.',
      );
    }
    try {
      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (data['metric_type'] != metricType || data['items'] is! List) {
        throw const FormatException();
      }
      final items = (data['items'] as List).map((raw) {
        final item = raw as Map<String, dynamic>;
        return PatientVitalReading(
          eventId: item['event_id'] as String,
          recordedAt: DateTime.parse(item['recorded_at'] as String),
          value: item['value'] as num,
        );
      }).toList();
      return PatientVitalHistoryPage(
        items: items,
        nextCursor: data['next_cursor'] as String?,
      );
    } on Object {
      throw const PatientVitalHistoryFailure(
        'The history response was invalid.',
      );
    }
  }

  Future<http.Response> sendHealthEvent(
    Map<String, dynamic> payload, {
    required String accessToken,
  }) async {
    final Uri endpoint = Uri.parse('$baseUrl/api/v1/health-events');

    debugPrint(
      'Sending backend payload: '
      '${jsonEncode(payload)}',
    );

    final http.Response response = await http
        .post(
          endpoint,
          headers: {
            'authorization': 'Bearer $accessToken',
            'content-type': 'application/json',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 15));

    debugPrint(
      'Backend response: '
      '${response.statusCode} ${response.body}',
    );

    return response;
  }
}
