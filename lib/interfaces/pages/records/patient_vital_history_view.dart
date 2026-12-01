import 'dart:async';
import 'package:flutter/material.dart';
import '../../../Services/upload_queue_service.dart';
import '../../../config/app_config.dart';
import '../../../design_system/widgets/alera_back_button.dart';
import '../../../design_system/widgets/alera_card.dart';
import '../../../design_system/widgets/alera_loader.dart';
import '../../../features/caregiver/data/auth/caregiver_session_controller.dart';
import '../../../features/caregiver/data/auth/caregiver_token_store.dart';
import '../../../features/caregiver/data/api/dto/vital_trend_dto.dart';
import '../../../features/caregiver/presentation/vitals/widgets/vital_trend_chart.dart';
import '../../../features/elderly/data/api/health_event_api_service.dart';
import '../../../features/elderly/presentation/widgets/clear_pending_queue_button.dart';
import '../../../features/elderly/presentation/widgets/elderly_widgets.dart';

class PatientVitalHistoryView extends StatefulWidget {
  const PatientVitalHistoryView({
    super.key,
    required this.uploadQueueService,
    required this.metricType,
    this.session,
    this.api,
  });
  final UploadQueueService uploadQueueService;
  final String metricType;
  final CaregiverSessionController? session;
  final HealthEventApiService? api;
  @override
  State<PatientVitalHistoryView> createState() =>
      _PatientVitalHistoryViewState();
}

class _PatientVitalHistoryViewState extends State<PatientVitalHistoryView> {
  late final CaregiverSessionController _session;
  late final String? _patientId;
  late final HealthEventApiService? _api;
  String? _token, _cursor, _error;
  List<PatientVitalReading> _readings = [];
  bool _loading = true, _loadingMore = false, _moreFailed = false;
  int _generation = 0;
  bool get _heart => widget.metricType == 'HEART_RATE';
  bool get _valid =>
      _session.sessionType == SessionType.elderlyPatient &&
      _session.patientId == _patientId &&
      _session.accessToken == _token &&
      _token != null;

  @override
  void initState() {
    super.initState();
    _session = widget.session ?? CaregiverSessionController.instance;
    _patientId = _session.patientId;
    _token = _session.accessToken;
    _api =
        widget.api ??
        (_patientId == null
            ? null
            : HealthEventApiService(
                baseUrl: AppConfig.backendBaseUrl,
                patientId: _patientId,
              ));
    _session.addListener(_sessionChanged);
    widget.uploadQueueService.successfulUploads.addListener(_uploaded);
    unawaited(_reload());
  }

  @override
  void didUpdateWidget(covariant PatientVitalHistoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uploadQueueService != widget.uploadQueueService) {
      oldWidget.uploadQueueService.successfulUploads.removeListener(_uploaded);
      widget.uploadQueueService.successfulUploads.addListener(_uploaded);
    }
    if (oldWidget.metricType != widget.metricType) {
      unawaited(_reload());
    }
  }

  void _sessionChanged() {
    if (_session.accessToken == _token &&
        _session.patientId == _patientId &&
        _session.sessionType == SessionType.elderlyPatient) {
      return;
    }
    ++_generation;
    setState(() {
      _readings = [];
      _cursor = null;
      _error = null;
      _loading = false;
      _loadingMore = false;
    });
    _token = _session.accessToken;
    if (_valid) {
      unawaited(_reload());
    }
  }

  void _uploaded() {
    if (_valid) {
      unawaited(_reload());
    }
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    if (!_valid || _api == null) {
      if (mounted) {
        setState(() {
          _readings = [];
          _cursor = null;
          _loading = false;
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _loadingMore = false;
      _moreFailed = false;
    });
    try {
      final page = await _api.fetchPatientHistory(
        metricType: widget.metricType,
        session: _session,
      );
      if (!mounted || generation != _generation || !_valid) return;
      setState(() {
        _readings = page.items;
        _cursor = page.nextCursor;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation || !_valid) return;
      setState(() {
        _error = 'Unable to load history. Please try again.';
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (cursor == null || _loadingMore || !_valid || _api == null) return;
    final generation = _generation;
    setState(() {
      _loadingMore = true;
      _error = null;
      _moreFailed = false;
    });
    try {
      final page = await _api.fetchPatientHistory(
        metricType: widget.metricType,
        cursor: cursor,
        session: _session,
      );
      if (!mounted || generation != _generation || !_valid) return;
      setState(() {
        _readings = [..._readings, ...page.items];
        _cursor = page.nextCursor;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation || !_valid) return;
      setState(() {
        _error = 'Unable to load more readings. Please try again.';
        _moreFailed = true;
        _loadingMore = false;
      });
    }
  }

  @override
  void dispose() {
    ++_generation;
    _session.removeListener(_sessionChanged);
    widget.uploadQueueService.successfulUploads.removeListener(_uploaded);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final latest = _readings.isEmpty ? null : _readings.first;
    final title = _heart ? 'Heart Rate' : 'SpO₂';
    final color = _heart
        ? ElderlyVitalTile.heartColor
        : ElderlyVitalTile.spo2Color;
    final icon = _heart ? Icons.favorite_rounded : Icons.water_drop;
    return Scaffold(
      appBar: AppBar(
        leading: const AleraBackButton(size: 32),
        title: Text(title),
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            ElderlyVitalTile(
              height: 180,
              backgroundAsset: _heart
                  ? ElderlyVitalTile.heartBackground
                  : ElderlyVitalTile.spo2Background,
              iconAsset: _heart
                  ? ElderlyVitalTile.heartIcon
                  : ElderlyVitalTile.spo2Icon,
              title: title,
              value: latest == null ? '--' : '${latest.value.round()}',
              unit: _heart ? 'BPM' : '%',
              caption: latest == null
                  ? 'No readings yet'
                  : 'Latest · ${elderlyFriendlyDateTime(latest.recordedAt)}',
              textColor: color,
            ),
            const SizedBox(height: 24),
            const ElderlySectionTitle('Recent readings'),
            const SizedBox(height: 12),
            if (_loading && _readings.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: AleraLoader.large()),
              )
            else if (_error != null && _readings.isEmpty)
              _retry(_reload)
            else if (_readings.isEmpty)
              ElderlyStateMessage(
                icon: icon,
                title: 'No readings yet',
                message:
                    'New readings will appear here once your watch sends them.',
              )
            else
              AleraCard(
                child: VitalTrendChart.readings(
                  metric: _heart
                      ? VitalTrendMetric.heartRate
                      : VitalTrendMetric.spo2,
                  unit: _heart ? 'BPM' : '%',
                  readings: [
                    for (final reading in _readings.reversed)
                      (recordedAt: reading.recordedAt, value: reading.value),
                  ],
                ),
              ),
            if (_readings.isNotEmpty) ...[
              if (_error != null) _retry(_moreFailed ? _loadMore : _reload),
              if (_loadingMore)
                const Center(child: AleraLoader.large())
              else if (_cursor != null)
                Center(
                  child: TextButton(
                    onPressed: _loadMore,
                    child: const Text('Load more readings'),
                  ),
                ),
              const SizedBox(height: 16),
              Center(
                child: ClearPendingQueueButton(
                  uploadQueueService: widget.uploadQueueService,
                  metricType: widget.metricType,
                  onCleared: _reload,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _retry(Future<void> Function() action) => Column(
    children: [
      Text(_error!),
      TextButton(onPressed: action, child: const Text('Retry')),
    ],
  );
}
