import 'package:alera/Services/upload_queue_service.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_auth_api.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_session_controller.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_token_store.dart';
import 'package:alera/features/elderly/data/api/health_event_api_service.dart';
import 'package:alera/interfaces/pages/records/patient_vital_history_view.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const patientId = 'a076ecdb-ae38-4f84-b490-e714977027ee';

class _Store implements CaregiverTokenStore {
  StoredSession? value = const StoredSession(
    'token',
    SessionType.elderlyPatient,
    patientId: patientId,
  );
  @override
  Future<StoredSession?> readSession() async => value;
  @override
  Future<void> writeSession(StoredSession session) async => value = session;
  @override
  Future<void> clearSession() async => value = null;
}

class _Queue extends UploadQueueService {
  final signal = ValueNotifier<int>(0);
  @override
  ValueListenable<int> get successfulUploads => signal;
  @override
  Future<void> deleteById(int id) async => signal.value++;
}

class _Api extends HealthEventApiService {
  _Api() : super(baseUrl: 'https://example.test', patientId: patientId);
  final calls = <String?>[];
  final pages = <PatientVitalHistoryPage>[];
  @override
  Future<PatientVitalHistoryPage> fetchPatientHistory({
    required String metricType,
    String? cursor,
    CaregiverSessionController? session,
    dynamic client,
  }) async {
    calls.add(cursor);
    return pages.removeAt(0);
  }
}

PatientVitalHistoryPage page(List<num> values, [String? cursor]) =>
    PatientVitalHistoryPage(
      items: values
          .map(
            (value) => PatientVitalReading(
              eventId: '$value',
              recordedAt: DateTime.utc(2026, 12, 1, 6),
              value: value,
            ),
          )
          .toList(),
      nextCursor: cursor,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<CaregiverSessionController> makeSession() async {
    final result = CaregiverSessionController(
      tokenStore: _Store(),
      authApi: CaregiverAuthApi(),
    );
    await result.restoreSession();
    return result;
  }

  LineChartData chart(WidgetTester tester) =>
      tester.widget<LineChart>(find.byType(LineChart)).data;

  testWidgets('loads, refreshes after upload, pages, and reloads on reopen', (
    tester,
  ) async {
    final session = (await tester.runAsync(makeSession))!;
    final queue = _Queue();
    final api = _Api()
      ..pages.addAll([
        page([]),
        page([78], 'cursor'),
        page([77]),
        page([78, 77]),
      ]);
    Widget screen() => MaterialApp(
      home: PatientVitalHistoryView(
        uploadQueueService: queue,
        metricType: 'HEART_RATE',
        session: session,
        api: api,
      ),
    );
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.text('No readings yet'), findsWidgets);
    await queue.deleteById(1);
    await tester.pumpAndSettle();
    expect(chart(tester).lineBarsData.single.spots.last.y, 78);
    final singleReading = chart(tester).lineBarsData.single;
    expect(singleReading.spots, hasLength(1));
    expect(singleReading.dotData.show, isTrue);
    final loadMore = find.text('Load more readings');
    await tester.ensureVisible(loadMore);
    await tester.tap(loadMore);
    await tester.pumpAndSettle();
    expect(chart(tester).lineBarsData.single.spots.map((spot) => spot.y), [
      77,
      78,
    ]);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(chart(tester).lineBarsData.single.spots.last.y, 78);
    expect(api.calls, [null, null, 'cursor', null]);
  });

  testWidgets('clears history after session change', (tester) async {
    final session = (await tester.runAsync(makeSession))!;
    final api = _Api()..pages.add(page([97.25]));
    await tester.pumpWidget(
      MaterialApp(
        home: PatientVitalHistoryView(
          uploadQueueService: _Queue(),
          metricType: 'SPO2',
          session: session,
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(chart(tester).lineBarsData.single.spots.single.y, 97.25);
    await tester.runAsync(session.clearInvalidSession);
    await tester.pumpAndSettle();
    expect(find.byType(LineChart), findsNothing);
  });
}
