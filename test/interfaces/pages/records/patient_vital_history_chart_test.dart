import 'package:alera/features/caregiver/presentation/vitals/widgets/trend_date_format.dart';
import 'package:alera/features/elderly/data/api/health_event_api_service.dart';
import 'package:alera/interfaces/pages/records/patient_vital_history_chart.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('plots heart-rate points in time order with exact tap details', (
    tester,
  ) async {
    final older = DateTime.utc(2026, 12, 1, 5, 59, 13);
    final newer = DateTime.utc(2026, 12, 1, 6, 0, 47);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PatientVitalHistoryChart(
            patientId: 'patient',
            metricType: 'HEART_RATE',
            readings: [
              PatientVitalReading(
                eventId: 'newer',
                recordedAt: newer,
                value: 79,
              ),
              PatientVitalReading(
                eventId: 'older',
                recordedAt: older,
                value: 77,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Heart Rate History'), findsOneWidget);
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    final bar = chart.data.lineBarsData.single;
    expect(bar.spots.map((spot) => spot.y), [77, 79]);
    expect(bar.spots.first.x, lessThan(bar.spots.last.x));
    expect(bar.dotData.checkToShowDot(bar.spots.first, bar), isTrue);
    expect(bar.dotData.checkToShowDot(bar.spots.last, bar), isTrue);

    final tooltip = chart.data.lineTouchData.touchTooltipData.getTooltipItems([
      LineBarSpot(bar, 0, bar.spots.last),
    ]).single!;
    expect(tooltip.text, startsWith('79 bpm\n'));
    final local = newer.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final period = local.hour >= 12 ? 'PM' : 'AM';
    expect(
      tooltip.text,
      contains(
        '${formatTrendLongDate(local)} · $hour:'
        '${local.minute.toString().padLeft(2, '0')}:'
        '${local.second.toString().padLeft(2, '0')} $period',
      ),
    );
    expect(chart.data.lineTouchData.handleBuiltInTouches, isTrue);
  });

  testWidgets('renders a single SpO₂ reading as a visible point with percent', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PatientVitalHistoryChart(
            patientId: 'patient',
            metricType: 'SPO2',
            readings: [
              PatientVitalReading(
                eventId: 'only',
                recordedAt: DateTime.utc(2026, 12, 1, 6),
                value: 96,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SpO₂ History'), findsOneWidget);
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    final bar = chart.data.lineBarsData.single;
    expect(bar.spots, hasLength(1));
    expect(bar.dotData.checkToShowDot(bar.spots.single, bar), isTrue);
    final tooltip = chart.data.lineTouchData.touchTooltipData.getTooltipItems([
      LineBarSpot(bar, 0, bar.spots.single),
    ]).single!;
    expect(tooltip.text, startsWith('96 %\n'));
  });
}
