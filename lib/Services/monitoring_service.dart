import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../config/app_config.dart';

class MonitoringService {
  MonitoringService._();

  static const _channel = MethodChannel(
    'com.alera.payloadextraction/monitoring',
  );

  static bool get nativeVitals =>
      defaultTargetPlatform == TargetPlatform.android &&
      const bool.fromEnvironment('ALERA_NATIVE_VITALS');

  static int _revision = 0;

  static Future<void> start({
    required String accessToken,
    required String patientId,
  }) async {
    final revision = ++_revision;

    final args = {
      'accessToken': accessToken,
      'patientId': patientId,
      'baseUrl': AppConfig.backendBaseUrl,
    };

    await _channel.invokeMethod<void>('setVitalSession');

    if (revision != _revision) return;

    final started = await _channel.invokeMethod<bool>(
      'startMonitoring',
      args,
    );

    if (nativeVitals &&
        started == true &&
        revision == _revision) {
      await _channel.invokeMethod<void>(
        'setVitalSession',
        args,
      );
    }
  }

  static Future<void> stop() async {
    ++_revision;

    try {
      await _channel.invokeMethod<void>('setVitalSession');
    } finally {
      await _channel.invokeMethod<bool>('stopMonitoring');
    }
  }
}