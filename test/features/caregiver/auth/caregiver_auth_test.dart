import 'dart:convert';
import 'dart:async';

import 'package:alera/features/caregiver/data/auth/caregiver_auth_api.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_session_controller.dart';
import 'package:alera/features/caregiver/data/auth/caregiver_token_store.dart';
import 'package:alera/features/caregiver/presentation/auth/caregiver_auth_gate.dart';
import 'package:alera/services/fcm_notification_service.dart';
import 'package:alera/services/notification_sounds/notification_sound_catalog.dart';
import 'package:alera/services/alert_notification.dart';
import 'package:alera/services/help_request_notification.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'm2c_auth_fixtures.dart';

void main() {
  test('M2A setup is discriminated from operational login and sends only setup bearer', () async {
    var requests = 0;
    final api = CaregiverAuthApi(client: MockClient((request) async {
      requests++;
      if (request.url.path == '/api/v1/auth/caregiver/login') {
        expect(request.headers['authorization'], isNull);
        expect(jsonDecode(request.body), {
          'household_code': 'AAAA-BBBB',
          'email': 'care@example.test',
          'password': 'temporary-fictional',
        });
        return http.Response(jsonEncode(pendingLogin()), 200);
      }
      expect(request.url.path, '/api/v1/auth/caregiver/setup');
      expect(request.method, 'POST');
      expect(request.headers['authorization'], 'Bearer $bootstrapToken');
      expect(jsonDecode(request.body), {
        'new_password': permanentPassword,
        'confirm_password': permanentPassword,
      });
      return http.Response('{"status":"SETUP_COMPLETE","login_required":true}', 200);
    }));
    final result = await api.login(householdCode: 'AAAA-BBBB',
      email: 'care@example.test', password: 'temporary-fictional');
    expect(result, isA<CaregiverSetupRequired>());
    final setup = result as CaregiverSetupRequired;
    expect(setup.fullName, 'Synthetic Caregiver');
    expect(setup.email, 'care@example.test');
    expect(setup.phoneNumber, '09123456789');
    expect(setup.householdCode, 'AAAA-BBBB');
    await api.completeSetup(setup, newPassword: permanentPassword,
      confirmPassword: permanentPassword);
    expect(requests, 2);
  });

  test('rejects malformed, expired, mixed and wrong-scope setup responses', () async {
    for (final response in [
      {...pendingLogin(), 'access_token': 'unexpected-operational'},
      {...pendingLogin(), 'setup_required': 'true'},
      {...pendingLogin(), 'setup_required': false},
      {...pendingLogin(), 'bootstrap_token': 'normal.jwt.token'},
      {...pendingLogin(), 'bootstrap_token': 'bad.header.claims.signature'},
      pendingLogin(expiresAt: DateTime.utc(2000)),
      {...pendingLogin(), 'expires_at': 'not-a-date'},
      {...pendingLogin(), 'actor': {...caregiverActor(), 'role': 'CARE_ADMIN'}},
      {...pendingLogin(), 'actor': {...caregiverActor(), 'patient_id': 'foreign'}},
      {...pendingLogin(), 'actor': caregiverActor(householdCode: 'CCCC-DDDD')},
      {...pendingLogin(), 'email': 'different@example.test'},
      {...pendingLogin(), 'phone_number': 123},
      {'actor': caregiverActor(), 'access_token': bootstrapToken},
    ]) {
      final store = _MemoryTokenStore();
      final session = CaregiverSessionController(tokenStore: store,
        authApi: CaregiverAuthApi(client: MockClient((_) async =>
          http.Response(jsonEncode(response), 200))));
      await expectLater(session.login(householdCode: 'AAAA-BBBB',
        email: 'care@example.test', password: 'temporary-fictional'),
        throwsA(isA<CaregiverLoginFailure>()));
      expect(store.session, isNull);
      expect(session.setup, isNull);
      expect(session.accessToken, isNull);
      expect(session.canRegisterNotifications, isFalse);
      session.dispose();
    }
  });

  test('new session proof accepts a valid actor without requesting residents', () async {
    var requests = 0;
    var response = caregiverActor();
    final api = CaregiverAuthApi(client: MockClient((request) async {
      requests++;
      expect(request.url.path, '/api/v1/auth/caregiver/session');
      expect(request.headers['authorization'], 'Bearer saved-token');
      return http.Response(jsonEncode(response), 200);
    }));
    expect(await api.verifyCaregiverSession('saved-token', householdCode: 'AAAA-BBBB'),
      CaregiverVerification.authorized);
    response = caregiverActor(householdCode: 'CCCC-DDDD');
    expect(await api.verifyCaregiverSession('saved-token', householdCode: 'AAAA-BBBB'),
      CaregiverVerification.denied);
    response = {...caregiverActor(), 'role': 'CARE_ADMIN'};
    expect(await api.verifyCaregiverSession('saved-token'), CaregiverVerification.denied);
    response = {...caregiverActor(), 'user_id': 'malformed'};
    expect(await api.verifyCaregiverSession('saved-token'), CaregiverVerification.unavailable);
    expect(await api.verifyCaregiverSession(bootstrapToken), CaregiverVerification.denied);
    expect(requests, 4);
  });

  test('membership proof alone never authorizes target-patient notifications', () async {
    final paths = <String>[];
    final api = CaregiverAuthApi(client: MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/api/v1/auth/caregiver/session') {
        return http.Response(jsonEncode(caregiverActor()), 200);
      }
      expect(request.url.queryParameters['patient_id'],
        '44444444-4444-4444-4444-444444444444');
      return http.Response('{}', 404);
    }));
    expect(await api.verifyCaregiverSession('saved-token'), CaregiverVerification.authorized);
    const stored = StoredSession('saved-token', SessionType.caregiver, verifiedCaregiver: true);
    const data = {'type': 'ALERT', 'patient_id': '44444444-4444-4444-4444-444444444444'};
    final proof = await verifyCaregiverNotification(stored, data, authApi: api);
    expect(proof, CaregiverVerification.denied);
    expect(shouldShowUnavailableAlert(proof, data), isFalse);
    expect(await verifyCaregiverNotification(const StoredSession(
      bootstrapToken, SessionType.caregiver, verifiedCaregiver: true,
    ), data, authApi: api), CaregiverVerification.denied);
    expect(paths, ['/api/v1/auth/caregiver/session', '/api/v1/reminder-templates']);
  });

  for (final role in ['CARE_ADMIN', 'ELDERLY_PATIENT', 'unknown', null]) {
    test('login rejects non-caregiver role $role without saving', () async {
      final store = _MemoryTokenStore();
      final session = CaregiverSessionController(
        tokenStore: store,
        authApi: CaregiverAuthApi(client: MockClient((_) async =>
          http.Response(jsonEncode({
            'access_token': 'synthetic-bearer',
            'actor': {'role': role},
          }), 200))),
      );
      await expectLater(
        session.login(householdCode: 'AAAA-BBBB',
          email: 'care@example.test', password: 'synthetic-password'),
        throwsA(isA<CaregiverLoginFailure>()),
      );
      expect(store.session, isNull);
      expect(session.hasVerifiedCaregiver, isFalse);
      expect(session.canRegisterNotifications, isFalse);
    });
  }

  for (final status in [401, 403]) {
    test('restore rejects definitive session proof HTTP $status', () async {
      final store = _MemoryTokenStore();
      await store.writeSession(const StoredSession(
        'saved-token', SessionType.caregiver, verifiedCaregiver: true,
      ));
      final session = CaregiverSessionController(
        tokenStore: store,
        authApi: CaregiverAuthApi(client: MockClient((request) async {
          expect(request.url.path, '/api/v1/auth/caregiver/session');
          return http.Response('{}', status);
        })),
      );
      await session.restoreSession();
      expect(session.status, CaregiverSessionStatus.unauthenticated);
      expect(session.accessToken, isNull);
      expect(store.session, isNull);
      expect(session.canRegisterNotifications, isFalse);
    });
  }

  test('restore rejects legacy marker and retains typed session offline', () async {
    for (final verified in [false, true]) {
      final store = _MemoryTokenStore();
      await store.writeSession(StoredSession(
        'saved-token', SessionType.caregiver, verifiedCaregiver: verified,
      ));
      var requests = 0;
      final session = CaregiverSessionController(
        tokenStore: store,
        authApi: CaregiverAuthApi(client: MockClient((_) async {
          requests++;
          throw http.ClientException('offline');
        })),
      );
      await session.restoreSession();
      expect(session.accessToken, isNull);
      expect(store.session?.token, verified ? 'saved-token' : null);
      expect(session.status, verified
          ? CaregiverSessionStatus.verificationUnavailable
          : CaregiverSessionStatus.unauthenticated);
      expect(session.canRegisterNotifications, isFalse);
      expect(requests, verified ? 1 : 0);
    }
  });

  for (final status in [404, 429, 500, 503]) {
    test('temporary HTTP $status keeps saved credentials and permits retry', () async {
      final store = _MemoryTokenStore();
      const saved = StoredSession(
        'saved-token', SessionType.caregiver, verifiedCaregiver: true,
      );
      await store.writeSession(saved);
      var available = false;
      final session = CaregiverSessionController(
        tokenStore: store,
        authApi: CaregiverAuthApi(client: MockClient((request) async {
          expect(request.url.path, '/api/v1/auth/caregiver/session');
          return http.Response(jsonEncode(caregiverActor()), available ? 200 : status);
        })),
      );
      await session.restoreSession();
      expect(session.status, CaregiverSessionStatus.verificationUnavailable);
      expect(session.accessToken, isNull);
      expect(session.canRegisterNotifications, isFalse);
      expect(store.session, same(saved));
      available = true;
      await session.restoreSession();
      expect(session.hasVerifiedCaregiver, isTrue);
      expect(session.accessToken, saved.token);
    });
  }

  test('timeout and malformed response are temporarily unverifiable', () async {
    final timeout = CaregiverAuthApi(
      timeout: const Duration(milliseconds: 1),
      client: MockClient((_) => Completer<http.Response>().future),
    );
    expect(await timeout.verifyCaregiverSession('saved-token'),
        CaregiverVerification.unavailable);
    final malformed = CaregiverAuthApi(
      client: MockClient((_) async => http.Response('invalid', 200)),
    );
    expect(await malformed.verifyCaregiverSession('saved-token'),
        CaregiverVerification.unavailable);
  });

  test('real missed-reminder payload uses caregiver guard without audience', () async {
    const data = {
      'type': 'REMINDER',
      'occurrence_id': '11111111-1111-1111-1111-111111111111',
      'template_id': '22222222-2222-2222-2222-222222222222',
      'patient_id': '33333333-3333-3333-3333-333333333333',
    };
    expect(isCaregiverNotification(data), isTrue);
    expect(isCaregiverNotification({...data, 'type': 'REMINDER_DUE'}), isFalse);
    expect(await verifyCaregiverNotification(null, data),
        CaregiverVerification.denied);
    final api = CaregiverAuthApi(client: MockClient((request) async {
      expect(request.url.queryParameters['patient_id'], data['patient_id']);
      return http.Response('{}', 403);
    }));
    expect(await verifyCaregiverNotification(const StoredSession(
      'saved-token', SessionType.caregiver, verifiedCaregiver: true,
    ), data, authApi: api), CaregiverVerification.denied);
  });

  test('actual backend ALERT without severity gets generic notice on transient failure', () async {
    // fcm.py send() on backend master and PR #5: exact keys, synthetic values.
    const data = {
      'type': 'ALERT',
      'alert_id': '22222222-2222-2222-2222-222222222222',
      'patient_id': '11111111-1111-1111-1111-111111111111',
      'patient_display_name': 'Synthetic Patient',
      'patient_photo_url': '',
      'metric_type': 'HR',
      'title': 'Private title',
      'body': 'Private vital measurement',
    };
    const saved = StoredSession(
      'saved-token', SessionType.caregiver, verifiedCaregiver: true,
    );
    var status = 503;
    final api = CaregiverAuthApi(client: MockClient((request) async {
      expect(request.url.queryParameters['patient_id'], data['patient_id']);
      return http.Response('{"items":[]}', status);
    }));
    final unavailable = await verifyCaregiverNotification(saved, data, authApi: api);
    expect(unavailable, CaregiverVerification.unavailable);
    expect(shouldShowUnavailableAlert(unavailable, data), isTrue);
    expect(unavailableAlertSoundCategory(data), AlertSoundCategory.warningAlert);

    for (final code in [401, 403, 404]) {
      status = code;
      final denied = await verifyCaregiverNotification(saved, data, authApi: api);
      expect(denied, CaregiverVerification.denied);
      expect(shouldShowUnavailableAlert(denied, data), isFalse);
    }
    status = 200;
    final authorized = await verifyCaregiverNotification(saved, data, authApi: api);
    expect(authorized, CaregiverVerification.authorized);
    expect(shouldShowUnavailableAlert(authorized, data), isFalse);
    expect(unavailableAlertTitle, 'Alera update');
    expect(unavailableAlertBody,
        'Open Alera to check for updates when your connection is available.');
  });

  test('generic ALERT fallback keeps existing sound classification', () {
    const payloads = [
      ({'type': 'ALERT', 'sound_category': 'CRITICAL_ALERT'},
          AlertSoundCategory.criticalAlert),
      ({'type': 'ALERT', 'severity': 'CRITICAL'},
          AlertSoundCategory.criticalAlert),
      ({'type': 'ALERT', 'sound_category': 'WARNING_ALERT'},
          AlertSoundCategory.warningAlert),
      ({'type': 'ALERT', 'metric_type': 'SYSTEM'},
          AlertSoundCategory.deviceStatus),
    ];
    for (final (data, category) in payloads) {
      expect(shouldShowUnavailableAlert(
          CaregiverVerification.unavailable, data), isTrue);
      expect(unavailableAlertSoundCategory(data), category);
      expect(shouldShowUnavailableAlert(
          CaregiverVerification.denied, data), isFalse);
    }
    for (final type in ['REMINDER', 'REMINDER_DUE', 'HELP_REQUEST', 'NUDGE']) {
      expect(shouldShowUnavailableAlert(
          CaregiverVerification.unavailable, {'type': type}), isFalse);
    }
  });

  test('notification role proof rejects legacy, patient and forbidden sessions', () async {
    const patientId = '11111111-1111-1111-1111-111111111111';
    final data = {'type': 'ALERT', 'patient_id': patientId};
    var requests = 0;
    var status = 403;
    final api = CaregiverAuthApi(client: MockClient((request) async {
      requests++;
      expect(request.url.path, '/api/v1/reminder-templates');
      expect(request.url.queryParameters['patient_id'], patientId);
      expect(request.headers['authorization'], 'Bearer saved-token');
      return http.Response('{"items":[]}', status);
    }));
    expect(isCaregiverNotification(data), isTrue);
    expect(isCaregiverNotification({'type': 'REMINDER_DUE'}), isFalse);
    for (final stored in [
      null,
      const StoredSession('saved-token', SessionType.caregiver),
      const StoredSession('saved-token', SessionType.elderlyPatient),
    ]) {
      expect(await verifyCaregiverNotification(stored, data, authApi: api),
          CaregiverVerification.denied);
    }
    expect(requests, 0);
    const verified = StoredSession(
      'saved-token', SessionType.caregiver, verifiedCaregiver: true,
    );
    expect(await verifyCaregiverNotification(verified, data, authApi: api),
        CaregiverVerification.denied);
    status = 503;
    expect(await verifyCaregiverNotification(verified, data, authApi: api),
        CaregiverVerification.unavailable);
    status = 200;
    expect(await verifyCaregiverNotification(verified, data, authApi: api),
        CaregiverVerification.authorized);
    expect(requests, 3);
  });

  test('invalidated pending alert cannot navigate after another sign-in', () {
    final bus = NotificationTapBus();
    bus.handle(AlertNotification.parse({
      'type': 'ALERT',
      'alert_id': '11111111-1111-1111-1111-111111111111',
    }));
    bus.clearPending();
    final delivered = <AlertNotification>[];
    final unsubscribe = bus.subscribe(delivered.add);
    expect(delivered, isEmpty);
    unsubscribe();
  });

  test('clearing caregiver help taps preserves patient status updates', () {
    final bus = HelpRequestNotificationBus();
    const id = '11111111-1111-1111-1111-111111111111';
    const patient = '22222222-2222-2222-2222-222222222222';
    bus.handle(HelpRequestNotification.parse({
      'type': 'HELP_REQUEST', 'event': 'CREATED', 'status': 'PENDING',
      'help_request_id': id, 'patient_id': patient,
    }));
    bus.handle(HelpRequestNotification.parse({
      'type': 'HELP_REQUEST', 'event': 'ACKNOWLEDGED', 'status': 'ACKNOWLEDGED',
      'help_request_id': id, 'patient_id': patient,
    }));
    bus.clearPendingCaregiver();
    final events = <HelpRequestNotificationEvent>[];
    final unsubscribe = bus.subscribe((event) => events.add(event.event));
    expect(events, [HelpRequestNotificationEvent.acknowledged]);
    unsubscribe();
  });

  test('household validation is public and returns its name', () async {
    final api = CaregiverAuthApi(
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/auth/household/validate');
        expect(request.headers['authorization'], isNull);
        expect(jsonDecode(request.body), {'household_code': '4V8F-29HC'});
        return http.Response(
          '{"valid":true,"household_name":"Alera Test Household"}',
          200,
        );
      }),
    );
    final result = await api.validateHousehold(householdCode: '4V8F-29HC');
    expect(result.householdName, 'Alera Test Household');
  });

  test(
    'household validation distinguishes not found and network failures',
    () async {
      final missing = CaregiverAuthApi(
        client: MockClient((_) async => http.Response('{}', 404)),
      );
      await expectLater(
        missing.validateHousehold(householdCode: 'AAAA-BBBB'),
        throwsA(isA<HouseholdNotFoundFailure>()),
      );
      final offline = CaregiverAuthApi(
        client: MockClient((_) async => throw http.ClientException('offline')),
      );
      await expectLater(
        offline.validateHousehold(householdCode: 'AAAA-BBBB'),
        throwsA(isA<HouseholdValidationFailure>()),
      );
    },
  );

  test('successful demo login persists and restores the session', () async {
    final _MemoryTokenStore store = _MemoryTokenStore();
    final CaregiverAuthApi authApi = CaregiverAuthApi(
      client: MockClient((http.Request request) async {
        if (request.method == 'GET') {
          expect(request.headers['authorization'], 'Bearer test-access-token');
          expect(request.url.path, '/api/v1/auth/caregiver/session');
          return http.Response(jsonEncode(caregiverActor(householdCode: 'TEST-HOUSEHOLD')), 200);
        }
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/auth/caregiver/login');
        expect(request.headers['content-type'], 'application/json');
        expect(jsonDecode(request.body), {
          'household_code': 'TEST-HOUSEHOLD',
          'email': 'caregiver@example.test',
          'password': 'test-password',
        });
        return http.Response(
          jsonEncode({
            'access_token': 'test-access-token',
            'token_type': 'bearer',
            'expires_at': '2026-09-05T12:00:00Z',
            'actor': {
              'user_id': '11111111-1111-1111-1111-111111111111',
              'full_name': 'Test Caregiver',
              'role': 'CAREGIVER',
              'household_id': '22222222-2222-2222-2222-222222222222',
              'household_name': 'Test Household',
              'household_code': 'TEST-HOUSEHOLD',
            },
          }),
          200,
        );
      }),
    );
    final CaregiverSessionController session = CaregiverSessionController(
      tokenStore: store,
      authApi: authApi,
    );

    await session.login(
      householdCode: 'TEST-HOUSEHOLD',
      email: 'caregiver@example.test',
      password: 'test-password',
    );

    expect(store.token, 'test-access-token');
    expect(session.status, CaregiverSessionStatus.authenticated);

    final CaregiverSessionController restored = CaregiverSessionController(
      tokenStore: store,
      authApi: authApi,
    );
    await restored.restoreSession();
    expect(restored.status, CaregiverSessionStatus.authenticated);
    expect(restored.accessToken, 'test-access-token');
  });

  test(
    'accepts deployed response when default token_type is omitted',
    () async {
      final CaregiverAuthApi authApi = CaregiverAuthApi(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'access_token': 'default-bearer-token',
              'expires_at': '2026-09-05T12:00:00Z',
              'actor': {
                'user_id': '11111111-1111-1111-1111-111111111111',
                'full_name': 'Test Caregiver',
                'role': 'CAREGIVER',
                'household_id': '22222222-2222-2222-2222-222222222222',
                'household_name': 'Test Household',
                'household_code': 'TEST-HOUSEHOLD',
              },
            }),
            200,
          ),
        ),
      );

      final result = await authApi.login(
        householdCode: 'TEST-HOUSEHOLD',
        email: 'caregiver@example.test',
        password: 'test-password',
      );

      expect(result, isA<CaregiverOperationalLogin>());
      expect((result as CaregiverOperationalLogin).accessToken, 'default-bearer-token');
    },
  );

  testWidgets('failed login shows a useful generic error', (
    WidgetTester tester,
  ) async {
    final CaregiverSessionController session = CaregiverSessionController(
      tokenStore: _MemoryTokenStore(),
      authApi: CaregiverAuthApi(
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/household/validate') {
            return http.Response(
              '{"valid":true,"household_name":"Alera Test Household"}',
              200,
            );
          }
          return http.Response('invalid', 401);
        }),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: HouseholdAuthFlow(sessionController: session)),
    );

    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’m a Caregiver'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'I’m a Caregiver' &&
            widget.properties.selected == true,
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('household-code-field')),
      'AAAA-BBBB',
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(
      find.text('Sign in to Alera Test Household household'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const Key('caregiver-email-field')),
      'caregiver@example.test',
    );
    await tester.enterText(
      find.byKey(const Key('caregiver-password-field')),
      'wrong-password',
    );
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('auth-error')), findsOneWidget);
    expect(find.text('Unable to sign in. Check your details.'), findsOneWidget);
    expect(session.status, CaregiverSessionStatus.restoring);
  });

  testWidgets('validation prevents duplicates, supports retry, Edit and Back', (
    tester,
  ) async {
    final first = Completer<http.Response>();
    var validationCalls = 0;
    final session = CaregiverSessionController(
      tokenStore: _MemoryTokenStore(),
      authApi: CaregiverAuthApi(
        client: MockClient((request) {
          validationCalls++;
          if (validationCalls == 1) return first.future;
          return Future.value(
            http.Response(
              '{"valid":true,"household_name":"Retry Household"}',
              200,
            ),
          );
        }),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: HouseholdAuthFlow(sessionController: session)),
    );
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’m a Caregiver'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'I’m a Caregiver' &&
            widget.properties.selected == true,
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('household-code-field')),
      '4v8f-29hc',
    );
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Validating…'), findsOneWidget);
    await tester.tap(find.text('Validating…'));
    expect(validationCalls, 1);
    first.complete(http.Response('', 500));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'We couldn’t verify the household right now. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to Retry Household household'), findsOneWidget);
    expect(find.byKey(const Key('selected-household')), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('household-code-field')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('household-code-field')))
          .controller
          ?.text,
      '4V8F29HC',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('How will you use Alera?'), findsOneWidget);
  });

  testWidgets('unknown household remains on household entry', (tester) async {
    final session = CaregiverSessionController(
      tokenStore: _MemoryTokenStore(),
      authApi: CaregiverAuthApi(
        client: MockClient((_) async => http.Response('{}', 404)),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: HouseholdAuthFlow(sessionController: session)),
    );
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’m a Caregiver'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'I’m a Caregiver' &&
            widget.properties.selected == true,
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('household-code-field')),
      '4V8F-29HC',
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('household-code-field')), findsOneWidget);
    expect(
      find.text(
        'We couldn’t find that household code. Check the code and try again.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('caregiver-email-field')), findsNothing);
  });
}

class _MemoryTokenStore implements CaregiverTokenStore {
  StoredSession? session;
  String? get token => session?.token;

  @override
  Future<void> clearSession() async => session = null;

  @override
  Future<StoredSession?> readSession() async => session;

  @override
  Future<void> writeSession(StoredSession session) async =>
      this.session = session;
}
