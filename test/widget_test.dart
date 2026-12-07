import 'package:alera/interfaces/interface_selection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('app starts at Welcome without a saved session', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    const monitoringChannel = MethodChannel(
      'com.alera.payloadextraction/monitoring',
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    final monitoringCalls = <String>[];
    // Session restoration awaits native monitoring shutdown before showing Welcome.
    messenger.setMockMethodCallHandler(monitoringChannel, (call) async {
      monitoringCalls.add(call.method);
      if (call.method == 'stopMonitoring') return true;
      throw MissingPluginException(
        'Unexpected monitoring method: ${call.method}',
      );
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(monitoringChannel, null);
    });

    await tester.pumpWidget(const MaterialApp(home: InterfaceSelection()));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Alera'), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
    expect(find.text('Choose Interface'), findsNothing);
    expect(monitoringCalls, ['stopMonitoring']);
  });
}
