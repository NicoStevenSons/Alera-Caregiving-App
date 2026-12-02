import 'package:flutter/material.dart';

import '../../../design_system/alera_typography.dart';
import '../../../design_system/widgets/alera_card.dart';
import '../../../features/caregiver/data/api/dto/vital_trend_dto.dart';
import '../../../features/caregiver/presentation/vitals/widgets/trend_date_format.dart';
import '../../../features/caregiver/presentation/vitals/widgets/vital_trend_chart.dart';
import '../../../features/elderly/data/api/health_event_api_service.dart';

/// Patient-facing individual vital events rendered with the shared trend chart.
class PatientVitalHistoryChart extends StatelessWidget {
  const PatientVitalHistoryChart({
    super.key,
    required this.readings,
    required this.metricType,
    required this.patientId,
  });

  final List<PatientVitalReading> readings;
  final String metricType;
  final String patientId;

  bool get _isSpo2 => metricType == 'SPO2';

  @override
  Widget build(BuildContext context) {
    final sorted = [...readings]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    final trend = _trendFor(sorted);
    final unit = _isSpo2 ? '%' : 'bpm';
    final title = _isSpo2 ? 'SpO₂ History' : 'Heart Rate History';

    return AleraCard(
      key: const Key('patient-vital-history-chart-card'),
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AleraTypography.cardTitle),
          const SizedBox(height: 2),
          Text(
            '${formatTrendLongDate(sorted.first.recordedAt)} – '
            '${formatTrendLongDate(sorted.last.recordedAt)}',
            style: AleraTypography.micro,
          ),
          const SizedBox(height: 10),
          VitalTrendChart(
            trend: trend,
            metric: _isSpo2
                ? VitalTrendMetric.spo2
                : VitalTrendMetric.heartRate,
            showAllDots: true,
            showLegend: false,
            tooltipBuilder: (point) =>
                '${_formatValue(point.value)} $unit\n'
                '${_exactDateTime(point.recordedAt)}',
          ),
        ],
      ),
    );
  }

  VitalTrendDto _trendFor(List<PatientVitalReading> sorted) {
    final points = [
      for (final reading in sorted)
        VitalTrendPointDto(
          recordedAt: reading.recordedAt,
          value: reading.value.toDouble(),
          minimum: reading.value.toDouble(),
          maximum: reading.value.toDouble(),
          readingCount: 1,
          severity: VitalTrendSeverity.info,
        ),
    ];
    final values = points.map((point) => point.value).toList();
    final firstAt = sorted.first.recordedAt;
    final lastAt = sorted.last.recordedAt;
    final span = lastAt.difference(firstAt);
    final padding = span <= Duration.zero
        ? const Duration(hours: 1)
        : Duration(
            milliseconds: (span.inMilliseconds ~/ 40).clamp(
              const Duration(minutes: 1).inMilliseconds,
              const Duration(days: 1).inMilliseconds,
            ),
          );
    final range = span <= const Duration(days: 1)
        ? '24h'
        : span <= const Duration(days: 7)
        ? '7d'
        : '30d';
    final unit = _isSpo2 ? '%' : 'bpm';
    final average = values.reduce((a, b) => a + b) / values.length;

    return VitalTrendDto(
      patientId: patientId,
      metricType: metricType,
      unit: unit,
      range: range,
      resolution: range == '24h' ? '1h' : '1d',
      fromAt: firstAt.subtract(padding),
      toAt: lastAt.add(padding),
      summary: VitalTrendSummaryDto(
        latest: values.last,
        average: average,
        minimum: values.reduce((a, b) => a < b ? a : b),
        maximum: values.reduce((a, b) => a > b ? a : b),
        readingCount: values.length,
      ),
      thresholds: const VitalTrendThresholdsDto(
        normalMin: null,
        normalMax: null,
      ),
      points: points,
    );
  }

  String _formatValue(double value) =>
      value % 1 == 0 ? value.toStringAsFixed(0) : value.toString();

  String _exactDateTime(DateTime value) {
    final local = value.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${formatTrendLongDate(local)} · $hour:'
        '${local.minute.toString().padLeft(2, '0')}:'
        '${local.second.toString().padLeft(2, '0')} $period';
  }
}
