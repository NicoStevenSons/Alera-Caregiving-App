import 'dart:async';
import 'dart:convert';

import 'package:alera/features/caregiver/data/auth/caregiver_auth_api.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_session_controller.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_token_store.dart';
import 'package:alera/features/elderly/data/api/health_event_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const patientId = 'a076ecdb-ae38-4f84-b490-e714977027ee';

class _TokenStore implements CaregiverTokenStore {
  StoredSession? stored = const StoredSession(
    'patient-token',
    SessionType.elderlyPatient,
    patientId: patientId,
  );
  @override
  Future<StoredSession?> readSession() async => stored;
  @override
  Future<void> writeSession(StoredSession session) async => stored = session;
  @override
  Future<void> clearSession() async => stored = null;
}

Future<CaregiverSessionController> patientSession() async {
  final session = CaregiverSessionController(
    tokenStore: _TokenStore(),
    authApi: CaregiverAuthApi(),
  );
  await session.restoreSession();
  return session;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('fetches typed patient history with bearer token and cursor', () async {
    final session = await patientSession();
    late http.Request captured;
    final api = HealthEventApiService(
      baseUrl: 'https://example.test',
      patientId: patientId,
    );
    final page = await api.fetchPatientHistory(
      metricType: 'HEART_RATE',
      cursor: 'next',
      session: session,
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'metric_type': 'HEART_RATE',
            'unit': 'bpm',
            'items': [
              {
                'event_id': 'event-1',
                'recorded_at': '2026-12-01T06:00:00Z',
                'value': 78.25,
              },
            ],
            'next_cursor': null,
          }),
          200,
        );
      }),
    );
    expect(captured.url.path, '/api/v1/health-events/history');
    expect(captured.url.queryParameters, {
      'metric_type': 'HEART_RATE',
      'cursor': 'next',
    });
    expect(captured.headers['authorization'], 'Bearer patient-token');
    expect(page.items.single.value, 78.25);
    expect(page.items.single.recordedAt.isUtc, isTrue);
  });

  test('rejects a late response after session change', () async {
    final session = await patientSession();
    final response = Completer<http.Response>();
    final requested = Completer<void>();
    final api = HealthEventApiService(
      baseUrl: 'https://example.test',
      patientId: patientId,
    );
    final pending = api.fetchPatientHistory(
      metricType: 'SPO2',
      session: session,
      client: MockClient((_) {
        requested.complete();
        return response.future;
      }),
    );
    await requested.future;
    await session.clearInvalidSession();
    response.complete(
      http.Response(
        '{"metric_type":"SPO2","unit":"%","items":[],"next_cursor":null}',
        200,
      ),
    );
    await expectLater(pending, throwsA(isA<PatientVitalHistoryFailure>()));
  });
}
