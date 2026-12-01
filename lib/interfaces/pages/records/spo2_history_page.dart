import 'package:flutter/material.dart';
import '../../../Services/upload_queue_service.dart';
import 'patient_vital_history_view.dart';

class SpO2HistoryPage extends StatelessWidget {
  const SpO2HistoryPage({super.key, required this.uploadQueueService});
  final UploadQueueService uploadQueueService;
  @override
  Widget build(BuildContext context) => PatientVitalHistoryView(
    uploadQueueService: uploadQueueService,
    metricType: 'SPO2',
  );
}
