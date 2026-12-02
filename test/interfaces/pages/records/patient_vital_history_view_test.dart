import 'package:alera/Services/upload_queue_service.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_auth_api.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_session_controller.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_token_store.dart';
import 'package:alera/features/elderly/data/api/health_event_api_service.dart';
import 'package:alera/interfaces/pages/records/patient_vital_history_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_chart/fl_chart.dart';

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
  Object? failure;
  @override
  Future<PatientVitalHistoryPage> fetchPatientHistory({
    required String metricType,
    String? cursor,
    CaregiverSessionController? session,
    dynamic client,
  }) async {
    calls.add(cursor);
    if (failure != null) throw failure!;
    return pages.removeAt(0);
  }
}

PatientVitalHistoryPage page(
  List<int> values, [
  String? cursor,
  int startMinuteOffset = 0,
]) => PatientVitalHistoryPage(
  items: values
      .asMap()
      .entries
      .map(
        (entry) => PatientVitalReading(
          value: entry.value,
          eventId: '${entry.value}',
          recordedAt: DateTime.utc(
            2026,
            12,
            1,
            6,
          ).add(Duration(minutes: startMinuteOffset + entry.key)),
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

  testWidgets('loads, refreshes after upload, pages, and reloads on reopen', (
    tester,
  ) async {
    final session = (await tester.runAsync(makeSession))!;
    final queue = _Queue();
    final api = _Api()
      ..pages.addAll([
        page([]),
        page([78], 'cursor'),
        page([77], null, -1),
        page([78, 77], null, -1),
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
    expect(_chartValues(tester), [78]);
    final onePointChart = tester.widget<LineChart>(find.byType(LineChart));
    final onePointBar = onePointChart.data.lineBarsData.single;
    expect(onePointBar.spots, hasLength(1));
    expect(
      onePointBar.dotData.checkToShowDot(onePointBar.spots.single, onePointBar),
      isTrue,
    );
    await tester.scrollUntilVisible(
      find.text('Load more readings'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Load more readings'));
    await tester.pumpAndSettle();
    expect(_chartValues(tester), [77, 78]);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(_chartValues(tester), [78, 77]);
    expect(api.calls, [null, null, 'cursor', null]);
  });

  testWidgets('shows a fetch error and retries successfully', (tester) async {
    final session = (await tester.runAsync(makeSession))!;
    final api = _Api()
      ..failure = Exception('temporary failure')
      ..pages.add(page([79]));
    await tester.pumpWidget(
      MaterialApp(
        home: PatientVitalHistoryView(
          uploadQueueService: _Queue(),
          metricType: 'HEART_RATE',
          session: session,
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Unable to load history. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);

    api.failure = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(_chartValues(tester), [79]);
  });

  testWidgets('clears history after session change', (tester) async {
    final session = (await tester.runAsync(makeSession))!;
    final api = _Api()..pages.add(page([97]));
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
    expect(find.byType(LineChart), findsOneWidget);
    await tester.runAsync(session.clearInvalidSession);
    await tester.pumpAndSettle();
    expect(find.byType(LineChart), findsNothing);
  });
}

List<double> _chartValues(WidgetTester tester) {
  final chart = tester.widget<LineChart>(find.byType(LineChart));
  return [
    for (final bar in chart.data.lineBarsData)
      for (final spot in bar.spots) spot.y,
  ];
}
