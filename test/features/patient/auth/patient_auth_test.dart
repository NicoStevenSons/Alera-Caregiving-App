import 'dart:async';
import 'dart:convert';

import 'package:alera/features/elderly/data/api/health_event_api_service.dart';

import 'package:alera/features/caregiver/caregiver_shell.dart';
import 'package:alera/features/caregiver/data/api/caregiver_alert_api_data_source.dart';
import 'package:alera/features/caregiver/data/api/caregiver_patient_api_data_source.dart';
import 'package:alera/features/caregiver/presentation/people/add_patient_page.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_auth_api.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_session_controller.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_token_store.dart';
import 'package:alera/features/caregiver/data/mock/mock_caregiver_repository.dart';
import 'package:alera/features/caregiver/presentation/auth/caregiver_auth_gate.dart';
import 'package:alera/features/patient/data/auth/patient_auth_api.dart';
import 'package:alera/interfaces/elderly_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite/sqflite.dart';

import '../../caregiver/auth/m2c_auth_fixtures.dart';

const testPatientId = 'a076ecdb-ae38-4f84-b490-e714977027ee';

const patientLoginResponse =
    '''
{
  "access_token": "patient-token",
  "token_type": "bearer",
  "actor": {
    "role": "ELDERLY_PATIENT",
    "patient_id": "$testPatientId"
  }
}
''';

CaregiverSessionController controller(
  CaregiverTokenStore store, {
  http.Client? client,
}) => CaregiverSessionController(
  tokenStore: store,
  authApi: CaregiverAuthApi(
    client:
        client ??
        MockClient(
          (request) async {
            if (request.url.path == '/api/v1/auth/caregiver/session') {
              return http.Response(jsonEncode(caregiverActor()), 200);
            }
            return http.Response('{"access_token":"caregiver-token","actor":{"role":"CAREGIVER"}}', 200);
          },
        ),
  ),
  patientAuthApi: PatientAuthApi(
    client:
        client ??
        MockClient((_) async => http.Response(patientLoginResponse, 200)),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SqflitePlugin.registerWith();
  late List<String> monitoringCalls;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.alera.payloadextraction/payloads'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tekartik.sqflite'),
      (call) async => switch (call.method) {
        'getDatabasesPath' => '/test',
        'openDatabase' => {'id': 1},
        'query' => <Object>[],
        _ => null,
      },
    );

    monitoringCalls = [];

    messenger.setMockMethodCallHandler(
      const MethodChannel('com.alera.payloadextraction/monitoring'),
      (call) async {
        monitoringCalls.add(call.method);
        return true;
      },
    );
  });
  testWidgets('pending caregiver must complete setup, then sign in again',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = SecureCaregiverTokenStore();
    var setupCalls = 0;
    var completed = false;
    final session = controller(store, client: MockClient((request) async {
      if (request.url.path == '/api/v1/auth/caregiver/setup') {
        setupCalls++;
        expect(request.headers['authorization'], 'Bearer $bootstrapToken');
        expect(jsonDecode(request.body), {
          'new_password': permanentPassword,
          'confirm_password': permanentPassword,
        });
        completed = true;
        return http.Response('{"status":"SETUP_COMPLETE","login_required":true}', 200);
      }
      expect(request.url.path, '/api/v1/auth/caregiver/login');
      final body = jsonDecode(request.body) as Map;
      if (completed) {
        expect(body['password'], permanentPassword);
        return http.Response(jsonEncode({
          'access_token': 'normal-caregiver-token',
          'token_type': 'bearer',
          'actor': caregiverActor(),
        }), 200);
      }
      return http.Response(jsonEncode(pendingLogin()), 200);
    }));
    await tester.pumpWidget(MaterialApp(home: CaregiverAuthGate(
      repository: const MockCaregiverRepository(), sessionController: session,
    )));
    await tester.pumpAndSettle();
    await session.login(householdCode: 'AAAA-BBBB', email: 'care@example.test',
      password: 'temporary-fictional');
    await tester.pumpAndSettle();
    expect(find.text('Account Information Setup'), findsOneWidget);
    expect(find.text('Synthetic Caregiver'), findsOneWidget);
    expect(find.text('care@example.test'), findsOneWidget);
    expect(find.text('09123456789'), findsOneWidget);
    expect(find.byType(CaregiverShell), findsNothing);
    expect(session.accessToken, isNull);
    expect(session.canRegisterNotifications, isFalse);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
    expect(monitoringCalls, isNot(contains('startMonitoring')));
    final password = find.byKey(const Key('setup-new-password'));
    final confirm = find.byKey(const Key('setup-confirm-password'));
    final submit = find.text('Complete setup');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(setupCalls, 0);
    await tester.enterText(password, permanentPassword);
    await tester.enterText(confirm, 'different-fictional-password');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(setupCalls, 0);
    await tester.enterText(confirm, permanentPassword);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(setupCalls, 1);
    expect(find.text('Account setup complete. Sign in with your new password.'), findsOneWidget);
    expect(find.byType(CaregiverShell), findsNothing);
    expect(session.accessToken, isNull);
    expect(session.setup, isNull);
    expect(await store.readSession(), isNull);
    await tester.enterText(find.byKey(const Key('caregiver-password-field')), permanentPassword);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.byType(CaregiverShell), findsOneWidget);
    expect(session.accessToken, 'normal-caregiver-token');
    expect((await store.readSession())?.token, 'normal-caregiver-token');
    expect(monitoringCalls, isNot(contains('startMonitoring')));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('pending setup unavailable, validation and denial keep operational access blocked', () async {
    final store = SecureCaregiverTokenStore();
    var code = 503;
    var posts = 0;
    final session = controller(store, client: MockClient((request) async {
      if (request.url.path == '/api/v1/auth/caregiver/login') {
        return http.Response(jsonEncode(pendingLogin()), 200);
      }
      expect(request.url.path, '/api/v1/auth/caregiver/setup');
      posts++;
      return http.Response('private backend content', code);
    }));
    await session.login(householdCode: 'AAAA-BBBB', email: 'care@example.test',
      password: 'temporary-fictional');
    expect(session.status, CaregiverSessionStatus.setupRequired);
    for (final password in ['short', '            ', List.filled(1025, 'x').join()]) {
      await expectLater(session.completeSetup(newPassword: password, confirmPassword: password),
        throwsA(isA<CaregiverSetupFailure>().having((e) => e.kind, 'kind', CaregiverSetupFailureKind.invalidPassword)));
    }
    expect(posts, 0);
    await expectLater(session.completeSetup(newPassword: permanentPassword, confirmPassword: permanentPassword),
      throwsA(isA<CaregiverSetupFailure>().having((e) => e.kind, 'kind', CaregiverSetupFailureKind.unavailable)));
    expect(session.setup, isNotNull);
    expect(session.accessToken, isNull);
    code = 422;
    await expectLater(session.completeSetup(newPassword: permanentPassword, confirmPassword: permanentPassword),
      throwsA(isA<CaregiverSetupFailure>().having((e) => e.kind, 'kind', CaregiverSetupFailureKind.invalidPassword)));
    expect(session.setup, isNotNull);
    code = 401;
    await session.completeSetup(newPassword: permanentPassword, confirmPassword: permanentPassword);
    expect(session.status, CaregiverSessionStatus.unauthenticated);
    expect(session.setup, isNull);
    expect(session.signInHint?.message, contains('expired or changed'));
    expect(session.canRegisterNotifications, isFalse);
    expect(await store.readSession(), isNull);
    expect(posts, 3);
  });

  test('setup restart never restores bootstrap, and late setup cannot replace patient login', () async {
    final store = SecureCaregiverTokenStore();
    final setupReply = Completer<http.Response>();
    final setupStarted = Completer<void>();
    final session = controller(store, client: MockClient((request) async {
      if (request.url.path == '/api/v1/auth/caregiver/login') {
        return http.Response(jsonEncode(pendingLogin()), 200);
      }
      if (request.url.path == '/api/v1/auth/caregiver/setup') {
        setupStarted.complete();
        return setupReply.future;
      }
      expect(request.url.path, '/api/v1/auth/patient/access');
      return http.Response(patientLoginResponse, 200);
    }));
    await session.login(householdCode: 'AAAA-BBBB', email: 'care@example.test',
      password: 'temporary-fictional');
    final restored = controller(store);
    await restored.restoreSession();
    expect(restored.status, CaregiverSessionStatus.unauthenticated);
    expect(restored.setup, isNull);
    final first = session.completeSetup(newPassword: permanentPassword, confirmPassword: permanentPassword);
    await setupStarted.future;
    await session.completeSetup(newPassword: permanentPassword, confirmPassword: permanentPassword);
    session.cancelSetup();
    expect(session.setup, isNull);
    await session.accessPatient(accessCode: 'code');
    setupReply.complete(http.Response('{"status":"SETUP_COMPLETE","login_required":true}', 200));
    await first;
    expect(session.sessionType, SessionType.elderlyPatient);
    expect(session.accessToken, 'patient-token');
    expect((await store.readSession())?.token, 'patient-token');
    expect(monitoringCalls, contains('startMonitoring'));
  });

  test('late bootstrap login is discarded after cancellation', () async {
    final store = SecureCaregiverTokenStore();
    final reply = Completer<http.Response>();
    final session = controller(store, client: MockClient((_) => reply.future));
    final login = session.login(householdCode: 'AAAA-BBBB', email: 'care@example.test',
      password: 'temporary-fictional');
    await session.clearInvalidSession();
    reply.complete(http.Response(jsonEncode(pendingLogin()), 200));
    await login;
    expect(session.status, CaregiverSessionStatus.unauthenticated);
    expect(session.setup, isNull);
    expect(session.canRegisterNotifications, isFalse);
    expect(await store.readSession(), isNull);
  });

  test('secure store rejects bootstrap even with caregiver role marker', () async {
    final store = SecureCaregiverTokenStore();
    await expectLater(store.writeSession(const StoredSession(
      bootstrapToken, SessionType.caregiver, verifiedCaregiver: true,
    )), throwsFormatException);
    FlutterSecureStorage.setMockInitialValues({'alera_session': jsonEncode({
      'token': bootstrapToken, 'type': 'caregiver', 'role': 'CAREGIVER',
    })});
    expect(await store.readSession(), isNull);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
  });

  testWidgets('temporary caregiver restore failure keeps shell closed until retry',
      (tester) async {
    final store = SecureCaregiverTokenStore();
    await store.writeSession(const StoredSession(
      'saved-caregiver', SessionType.caregiver, verifiedCaregiver: true,
    ));
    var available = false;
    final session = controller(
      store,
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/caregiver/session') {
          return http.Response(jsonEncode(caregiverActor()), available ? 200 : 503);
        }
        fail('Unexpected auth request: ${request.url.path}');
      }),
    );
    await tester.pumpWidget(MaterialApp(home: CaregiverAuthGate(
      repository: const MockCaregiverRepository(),
      sessionController: session,
    )));
    await tester.pumpAndSettle();
    expect(find.byType(CaregiverShell), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(session.accessToken, isNull);
    expect(session.canRegisterNotifications, isFalse);
    expect((await store.readSession())?.token, 'saved-caregiver');
    available = true;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(CaregiverShell), findsOneWidget);
    expect(session.accessToken, 'saved-caregiver');
    expect(monitoringCalls, isNot(contains('startMonitoring')));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('late caregiver restore cannot replace a new patient session', () async {
    final store = SecureCaregiverTokenStore();
    await store.writeSession(const StoredSession(
      'saved-caregiver', SessionType.caregiver, verifiedCaregiver: true,
    ));
    final started = Completer<void>();
    final proof = Completer<http.Response>();
    final session = controller(
      store,
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/caregiver/session') {
          started.complete();
          return proof.future;
        }
        expect(request.url.path, '/api/v1/auth/patient/access');
        return http.Response(patientLoginResponse, 200);
      }),
    );
    final restore = session.restoreSession();
    await started.future;
    expect(session.canRegisterNotifications, isFalse);
    final patientLogin = session.accessPatient(accessCode: 'code');
    proof.complete(http.Response(jsonEncode(caregiverActor()), 200));
    await Future.wait([restore, patientLogin]);
    expect(session.sessionType, SessionType.elderlyPatient);
    expect(session.accessToken, 'patient-token');
    expect((await store.readSession())?.type, SessionType.elderlyPatient);
    expect(monitoringCalls, contains('startMonitoring'));
  });

  testWidgets('restored zero-assignment caregiver sees empty roster and can open Add Patient',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = SecureCaregiverTokenStore();
    await store.writeSession(const StoredSession(
      'zero-resident-bearer', SessionType.caregiver, verifiedCaregiver: true,
      householdCode: 'AAAA-BBBB',
    ));
    final session = controller(store, client: MockClient((request) async {
      expect(request.url.path, '/api/v1/auth/caregiver/session');
      expect(request.headers['authorization'], 'Bearer zero-resident-bearer');
      return http.Response(jsonEncode(caregiverActor()), 200);
    }));
    await session.restoreSession();
    expect(session.hasVerifiedCaregiver, isTrue);
    var rosterReads = 0;
    var creations = 0;
    final patientApi = CaregiverPatientApiDataSource(
      session: session,
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer zero-resident-bearer');
        expect(request.url.path, '/api/v1/patients');
        if (request.method == 'POST') {
          creations++;
          final body = jsonDecode(request.body) as Map;
          expect(body['full_name'], 'Fictional Resident');
          expect(body.containsKey('household_id'), isFalse);
          expect(body.containsKey('household_code'), isFalse);
          return http.Response(jsonEncode({
            'patient_id': testPatientId,
            'user_id': '55555555-5555-5555-5555-555555555555',
            'household_id': caregiverActor()['household_id'],
            'account_status': 'ACTIVE',
            'assignment': {'caregiver_user_id': caregiverActor()['user_id']},
            'full_name': 'Fictional Resident',
            'created_at': '2026-12-11T00:00:00Z',
          }), 201);
        }
        expect(request.method, 'GET');
        rosterReads++;
        return http.Response('{"items":[],"total":0,"limit":100,"offset":0}', 200);
      }),
    );
    await tester.pumpWidget(MaterialApp(home: CaregiverShell(
      repository: const MockCaregiverRepository(),
      patientDataSource: patientApi,
      householdCode: session.householdCode,
      patientPollingInterval: Duration.zero,
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-patient-empty')), findsOneWidget);
    expect(rosterReads, greaterThan(0));
    expect(creations, 0);
    await tester.tap(find.text('People').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Patient'));
    await tester.pumpAndSettle();
    expect(find.byType(AddPatientPage), findsOneWidget);
    expect(tester.widget<AddPatientPage>(find.byType(AddPatientPage)).householdCode,
      'AAAA-BBBB');
    expect(creations, 0);
    await tester.tap(find.text('Start setup'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('patient-name-field')), 'Fictional Resident');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Skip for now'), 400,
      scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create patient').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create patient').last);
    await tester.pumpAndSettle();
    expect(creations, 1);
    expect(monitoringCalls, isNot(contains('startMonitoring')));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('restored patient session starts native monitoring', () async {
    final store = SecureCaregiverTokenStore();

    await store.writeSession(
      const StoredSession(
        'stored-token',
        SessionType.elderlyPatient,
        patientId: testPatientId,
      ),
    );

    final session = controller(store);

    await session.restoreSession();

    expect(monitoringCalls, contains('startMonitoring'));
  });

  test('caregiver session never starts native monitoring', () async {
    final session = controller(SecureCaregiverTokenStore());

    await session.login(
      householdCode: 'AAAA-BBBB',
      email: 'care@example.test',
      password: 'password',
    );

    expect(monitoringCalls, isNot(contains('startMonitoring')));
  });

  test('patient login starts native monitoring', () async {
  final session = controller(SecureCaregiverTokenStore());

  await session.accessPatient(accessCode: 'code');

  expect(
    monitoringCalls,
    contains('startMonitoring'),
  );
});

  test('patient logout stops native monitoring', () async {
    final session = controller(SecureCaregiverTokenStore());

    await session.accessPatient(accessCode: 'code');

    monitoringCalls.clear();

    await session.logout();

    expect(monitoringCalls, contains('stopMonitoring'));
  });

  test('invalid patient session stops native monitoring', () async {
    final session = controller(SecureCaregiverTokenStore());

    await session.accessPatient(accessCode: 'code');

    monitoringCalls.clear();

    await session.clearInvalidSession();

    expect(monitoringCalls, contains('stopMonitoring'));
  });

  test(
    'patient API sends only access code and accepts bearer response',
    () async {
      final api = PatientAuthApi(
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/auth/patient/access');
          expect(request.headers['authorization'], isNull);
          expect(jsonDecode(request.body), {'access_code': 'access-code'});
          return http.Response(patientLoginResponse, 200);
        }),
      );
      final result = await api.access(accessCode: 'access-code');
      expect(result.accessToken, 'patient-token');
      expect(result.patientId, testPatientId);
    },
  );

  for (final response in [
    http.Response('secret response', 401),
    http.Response('{}', 200),
    http.Response('[]', 200),
    http.Response('{"access_token":""}', 200),
    http.Response('{"access_token":"x","token_type":"basic"}', 200),
  ]) {
    test(
      'patient API safely rejects ${response.statusCode} ${response.body}',
      () async {
        final api = PatientAuthApi(client: MockClient((_) async => response));
        await expectLater(
          api.access(accessCode: 'code'),
          throwsA(isA<PatientAccessFailure>()),
        );
      },
    );
  }

  test('patient JWT is attached to health-event uploads', () async {
    final session = controller(SecureCaregiverTokenStore());
    await session.accessPatient(accessCode: 'code');
    expect(session.accessToken, 'patient-token');

    const uploads = HealthEventApiService(
      baseUrl: 'https://example.test',
      patientId: 'existing-test-patient',
    );

    await http.runWithClient(
      () => uploads.sendHealthEvent({
        'patient_id': uploads.patientId,
      }, accessToken: session.accessToken!),
      () => MockClient((request) async {
        expect(request.url.path, '/api/v1/health-events');
        expect(request.headers['authorization'], 'Bearer patient-token');
        expect(request.body, isNot(contains('patient-token')));
        return http.Response('{}', 201);
      }),
    );
  });

  test('patient logout API sends bearer token and no body', () async {
    final api = PatientAuthApi(
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/device-status/logout');
        expect(request.headers['authorization'], 'Bearer patient-token');
        expect(request.body, isEmpty);
        return http.Response('{}', 200);
      }),
    );

    await api.logout(accessToken: 'patient-token');
  });

  test(
    'failed backend logout still clears the local patient session',
    () async {
      final store = SecureCaregiverTokenStore();
      final session = controller(
        store,
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/patient/access') {
            return http.Response(patientLoginResponse, 200);
          }

          if (request.url.path == '/api/v1/device-status/logout') {
            return http.Response('{}', 503);
          }

          return http.Response('{}', 404);
        }),
      );

      await session.accessPatient(accessCode: 'code');

      await expectLater(session.logout(), throwsA(isA<PatientLogoutFailure>()));

      expect(session.status, CaregiverSessionStatus.unauthenticated);
      expect(session.sessionType, isNull);
      expect(session.accessToken, isNull);
      expect(await store.readSession(), isNull);
    },
  );

  for (final type in SessionType.values) {
    test('secure storage restores and clears $type', () async {
      final store = SecureCaregiverTokenStore();
      final session = controller(store);
      if (type == SessionType.elderlyPatient) {
        await session.accessPatient(accessCode: 'code');
      } else {
        await session.login(
          householdCode: 'AAAA-BBBB',
          email: 'care@example.test',
          password: 'password',
        );
      }
      final saved = await const FlutterSecureStorage().readAll();
      expect(saved.keys, ['alera_session']);
      final restored = controller(SecureCaregiverTokenStore());
      await restored.restoreSession();
      expect(restored.sessionType, type);
      expect(restored.accessToken, session.accessToken);
      await restored.clearInvalidSession();
      expect(restored.accessToken, isNull);
      expect(restored.sessionType, isNull);
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
    });
  }

  test(
    'legacy caregiver token and malformed session fail closed',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        'caregiver_access_token': 'old-token',
      });
      final store = SecureCaregiverTokenStore();
      expect(await store.readSession(), isNull);
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
      for (final raw in [
        'not-json',
        '{"token":"x"}',
        '{"token":"x","type":"admin"}',
        '{"token":"","type":"caregiver"}',
        '{"token":"x","type":"caregiver"}',
        '{"token":"x","type":"caregiver","role":"CARE_ADMIN"}',
      ]) {
        FlutterSecureStorage.setMockInitialValues({'alera_session': raw});
        expect(await store.readSession(), isNull);
        expect(await const FlutterSecureStorage().readAll(), isEmpty);
      }
    },
  );

  test(
    'logout prevents an in-flight patient login restoring the session',
    () async {
      final reply = Completer<http.Response>();
      final store = SecureCaregiverTokenStore();
      final session = controller(
        store,
        client: MockClient((_) => reply.future),
      );
      final login = session.accessPatient(accessCode: 'code');
      await session.logout();
      reply.complete(http.Response(patientLoginResponse, 200));
      await login;
      expect(session.status, CaregiverSessionStatus.unauthenticated);
      expect(await store.readSession(), isNull);
    },
  );

  test('late caregiver 401 does not clear a newly signed-in patient', () async {
    final session = controller(SecureCaregiverTokenStore());
    await session.login(
      householdCode: 'AAAA-BBBB',
      email: 'care@example.test',
      password: 'password',
    );
    final reply = Completer<http.Response>();
    final api = CaregiverAlertApiDataSource(
      session: session,
      client: MockClient((_) => reply.future),
    );
    final request = api.fetchAlerts();
    final assertion = expectLater(
      request,
      throwsA(isA<CaregiverAlertsAuthFailure>()),
    );
    await session.logout();
    await session.accessPatient(accessCode: 'code');
    reply.complete(http.Response('', 401));
    await assertion;
    expect(session.sessionType, SessionType.elderlyPatient);
    expect(session.accessToken, 'patient-token');
  });

  testWidgets('role-first patient entry persists and routes on first success', (
    tester,
  ) async {
    final store = SecureCaregiverTokenStore();
    final session = controller(
      store,
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/device-status/logout') {
          expect(request.method, 'POST');
          expect(request.headers['authorization'], 'Bearer patient-token');
          expect(request.body, isEmpty);
          return http.Response('{}', 200);
        }

        expect(request.url.path, '/api/v1/auth/patient/access');
        expect(jsonDecode(request.body), {'access_code': '7K3M-9Q2D-R8TX'});
        return http.Response(patientLoginResponse, 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CaregiverAuthGate(
          repository: const MockCaregiverRepository(),
          sessionController: session,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.text('How will you use Alera?'), findsOneWidget);
    expect(find.byKey(const Key('household-code-field')), findsNothing);
    await tester.tap(find.text('I’m a Patient'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter code manually'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('patient-access-code-field')),
      '7k3m 9q2d r8tx',
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.byType(ElderlyInterface), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.byKey(const Key('elderly-monitoring-status')), findsOneWidget);
    expect(session.sessionType, SessionType.elderlyPatient);
    expect((await store.readSession())?.token, 'patient-token');

    await tester.tap(find.text('More'));
    // More may show an indeterminate battery indicator before watch data arrives.
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('elderly-sign-out')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('elderly-sign-out')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('elderly-sign-out')));
    await tester.pumpAndSettle();
    expect(find.text('Sign out?'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('Sign out')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Alera'), findsOneWidget);
    expect(await store.readSession(), isNull);
  });

  testWidgets('caregiver flow opens shell and More signs out', (tester) async {
    final store = SecureCaregiverTokenStore();
    final session = controller(
      store,
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/household/validate') {
          expect(jsonDecode(request.body), {'household_code': 'AAAA-BBBB'});
          return http.Response(
            '{"valid":true,"household_name":"Alera Test Household"}',
            200,
          );
        }
        expect(request.url.path, '/api/v1/auth/caregiver/login');
        expect(jsonDecode(request.body), {
          'household_code': 'AAAA-BBBB',
          'email': 'care@example.test',
          'password': 'password',
        });
        return http.Response('{"access_token":"caregiver-token","actor":{"role":"CAREGIVER"}}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CaregiverAuthGate(
          repository: const MockCaregiverRepository(),
          sessionController: session,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’m a Caregiver'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('household-code-field')),
      'AAAA-BBBB',
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('caregiver-email-field')),
      'care@example.test',
    );
    await tester.enterText(
      find.byKey(const Key('caregiver-password-field')),
      'password',
    );
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.byType(CaregiverShell), findsOneWidget);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('caregiver-sign-out')),
      200,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey<String>('caregiver-more')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.byKey(const Key('caregiver-sign-out')));
    await tester.pumpAndSettle();
    expect(find.text('Sign out?'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('Sign out')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Alera'), findsOneWidget);
    expect(await store.readSession(), isNull);
  });

  testWidgets(
    'used patient code stays on form with safe error; system Back works',
    (tester) async {
      final session = controller(
        SecureCaregiverTokenStore(),
        client: MockClient(
          (_) async => http.Response('private backend error', 401),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: CaregiverAuthGate(
            repository: const MockCaregiverRepository(),
            sessionController: session,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I’m a Patient'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter code manually'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('patient-access-code-field')),
        '7K3M-9Q2D-R8TX',
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'This patient code is invalid, expired, or has already been used. Ask your caregiver for a new one.',
        ),
        findsOneWidget,
      );
      expect(find.text('private backend error'), findsNothing);
      expect(session.accessToken, isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Connect to your care household'), findsOneWidget);
    },
  );

  for (final type in SessionType.values) {
    testWidgets(
      'restart routes $type to its real interface; 401 removes open routes',
      (tester) async {
        final store = SecureCaregiverTokenStore();
        await store.writeSession(
          StoredSession(
            'stored-token',
            type,
            verifiedCaregiver: type == SessionType.caregiver,
            patientId: type == SessionType.elderlyPatient
                ? testPatientId
                : null,
          ),
        );
        final session = controller(store);
        await tester.pumpWidget(
          MaterialApp(
            home: CaregiverAuthGate(
              repository: const MockCaregiverRepository(),
              sessionController: session,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final interface = find.byType(
          type == SessionType.elderlyPatient
              ? ElderlyInterface
              : CaregiverShell,
        );
        expect(interface, findsOneWidget);
        final navigator = Navigator.of(tester.element(interface));
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Open private detail')),
          ),
        );
        await tester.pumpAndSettle();
        final api = CaregiverAlertApiDataSource(
          session: session,
          client: MockClient((_) async => http.Response('', 401)),
        );
        await expectLater(
          api.fetchAlerts(),
          throwsA(isA<CaregiverAlertsAuthFailure>()),
        );
        await tester.pumpAndSettle();
        expect(find.text('Welcome to Alera'), findsOneWidget);
        expect(find.text('Open private detail'), findsNothing);
        expect(session.sessionType, isNull);
        expect(await store.readSession(), isNull);
      },
    );
  }
}
