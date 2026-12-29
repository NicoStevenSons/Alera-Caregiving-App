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

    // Persist the native session before monitoring can emit watch events.
    // This closes the gap where the receiver could run before credentials
    // were available to the persistence layer.
    if (nativeVitals) {
      await _channel.invokeMethod<void>('setVitalSession', args);
    } else {
      await _channel.invokeMethod<void>('setVitalSession');
    }

    if (revision != _revision) return;

    final started = await _channel.invokeMethod<bool>(
      'startMonitoring',
      args,
    );

    // Do not leave a native session active when monitoring failed to start.
    // A newer start/stop operation owns session state if the revision changed.
    if (nativeVitals && started != true && revision == _revision) {
      await _channel.invokeMethod<void>('setVitalSession');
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