import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui';
import 'alert_notification.dart';
import 'help_request_notification.dart';
import 'patient_nudge_notification.dart';
import 'reminder_due_notification.dart';
import 'notification_sounds/notification_channels.dart';
import 'notification_sounds/notification_sound_catalog.dart';
import 'notification_sounds/reminder_sound_store.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:alera_toast/alera_toast.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import '../features/caregiver/data/auth/caregiver_session_controller.dart';
import '../features/caregiver/data/auth/caregiver_token_store.dart';
import '../features/caregiver/data/auth/caregiver_auth_api.dart';

const String _completeReminderAction = 'complete_reminder';
const String _snoozeReminderAction = 'snooze_reminder';
const String _smallNotificationIcon = 'ic_stat_alera';
const String _largeNotificationIcon = 'alera_notification_logo';

const List<AndroidNotificationAction> _reminderActions =
    <AndroidNotificationAction>[
      AndroidNotificationAction(
        _completeReminderAction,
        'Complete',
        showsUserInterface: false,
        cancelNotification: true,
      ),
      AndroidNotificationAction(
        _snoozeReminderAction,
        'Snooze',
        showsUserInterface: false,
        cancelNotification: true,
      ),
    ];

AndroidFlutterLocalNotificationsPlugin? _androidPlugin(
  FlutterLocalNotificationsPlugin local,
) => local
    .resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin
    >();

String _reminderTitle(Map<String, dynamic> data) =>
    data['title'] as String? ?? 'Alera reminder';

String _reminderBody(Map<String, dynamic> data) =>
    data['body'] as String? ??
    data['instructions'] as String? ??
    "It's time for this reminder.";

String _alertTitle(Map<String, dynamic> data) =>
    data['title'] as String? ?? 'Alera health alert';

String _alertBody(Map<String, dynamic> data) =>
    data['body'] as String? ?? 'A new alert needs your attention.';

Future<void> _showAlertNotification(
  FlutterLocalNotificationsPlugin local, {
  required int id,
  required Map<String, dynamic> data,
}) async {
  final String title = _alertTitle(data);
  final String body = _alertBody(data);
  final String? patientName = (data['patient_display_name'] as String?)?.trim();
  final String metricType = data['metric_type'] as String? ?? 'SYSTEM';
  final String? patientId = (data['patient_id'] as String?)?.trim();
  final String? patientPhotoUrl = (data['patient_photo_url'] as String?)
      ?.trim();

  Uint8List? patientPhotoBytes;

  if (patientPhotoUrl != null && patientPhotoUrl.isNotEmpty) {
    try {
      final response = await http
          .get(Uri.parse(patientPhotoUrl))
          .timeout(const Duration(seconds: 8));

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          response.bodyBytes.isNotEmpty) {
        patientPhotoBytes = response.bodyBytes;
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Notification patient photo download failed: $error');
      }
    }
  }
  MessagingStyleInformation? messagingStyle;

  if (patientName != null && patientName.isNotEmpty) {
    try {
      final bytes = await AleraNotificationAvatar.render(
        patientName: patientName,
        metricType: metricType,
        photoBytes: patientPhotoBytes,
      );

      final alertPerson = Person(
        name: title,
        key: patientId?.isNotEmpty == true ? patientId : patientName,
        important: true,
        icon: bytes != null && bytes.isNotEmpty
            ? ByteArrayAndroidIcon(bytes)
            : null,
      );

      messagingStyle = MessagingStyleInformation(
        const Person(name: 'Alera', key: 'alera'),
        conversationTitle: patientName,
        groupConversation: false,
        messages: <Message>[Message(body, DateTime.now(), alertPerson)],
      );
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Alert notification avatar rendering failed: $error');
      }
    }
  }

  await local.show(
    id: id,
    title: title,
    body: body,
    notificationDetails: NotificationDetails(
      android: alertAndroidDetails(
        AlertSoundCategory.fromPayload(data) ?? AlertSoundCategory.warningAlert,
        icon: _smallNotificationIcon,
        largeIcon: const DrawableResourceAndroidBitmap(_largeNotificationIcon),
        styleInformation: messagingStyle,
        visibility: NotificationVisibility.private,
        notificationCategory: AndroidNotificationCategory.message,
      ),
    ),
    payload: jsonEncode(data),
  );
}

Future<void> _showActionableReminder(
  FlutterLocalNotificationsPlugin local, {
  required int id,
  required Map<String, dynamic> data,
}) async {
  final ReminderSound sound = await reminderSoundStore.read();
  await ensureReminderChannel(_androidPlugin(local), sound);

  await local.show(
    id: id,
    title: _reminderTitle(data),
    body: _reminderBody(data),
    notificationDetails: NotificationDetails(
      android: reminderAndroidDetails(
        sound,
        icon: _smallNotificationIcon,
        largeIcon: const DrawableResourceAndroidBitmap(_largeNotificationIcon),
        actions: _reminderActions,
        notificationCategory: AndroidNotificationCategory.alarm,
      ),
    ),
    payload: jsonEncode(data),
  );
}

Future<void> _showReminderNotification(
  FlutterLocalNotificationsPlugin local,
  RemoteMessage message,
) async {
  final data = {...message.data, '_notification_event_id': message.messageId};
  await _showActionableReminder(
    local,
    id: message.data['occurrence_id']?.hashCode ?? message.hashCode,
    data: data,
  );
}

bool isCaregiverNotification(Map<String, dynamic> data) =>
    data['type'] == 'ALERT' ||
    (data['type'] == 'HELP_REQUEST' && data['event'] == 'CREATED') ||
    data['type'] == 'REMINDER';

/// Positive role-and-assignment proof, including in a background isolate.
/// No payload or token is logged. Patient notifications use their own flow.
Future<CaregiverVerification> verifyCaregiverNotification(
  StoredSession? session,
  Map<String, dynamic> data, {
  CaregiverAuthApi? authApi,
}) async {
  final patientId = data['patient_id'];
  if (session?.type != SessionType.caregiver ||
      session?.verifiedCaregiver != true ||
      patientId is! String) {
    return CaregiverVerification.denied;
  }
  if (authApi != null) {
    return authApi.verifyPatientAssignment(session!.token, patientId: patientId);
  }
  final client = http.Client();
  try {
    return await CaregiverAuthApi(
      client: client, timeout: const Duration(seconds: 4),
    ).verifyPatientAssignment(
      session!.token, patientId: patientId,
    );
  } finally {
    client.close();
  }
}

/// Temporarily unverifiable ALERT data messages may produce the generic
/// fallback even without severity. Definitive denial never produces a notice.
bool shouldShowUnavailableAlert(
  CaregiverVerification verification,
  Map<String, dynamic> data,
) =>
    verification == CaregiverVerification.unavailable &&
    data['type'] == 'ALERT';

AlertSoundCategory unavailableAlertSoundCategory(Map<String, dynamic> data) =>
    AlertSoundCategory.fromPayload(data) ?? AlertSoundCategory.warningAlert;

const unavailableAlertTitle = 'Alera update';
const unavailableAlertBody =
    'Open Alera to check for updates when your connection is available.';

Future<void> _showUnavailableAlert(
  FlutterLocalNotificationsPlugin local,
  AlertSoundCategory category,
) => local.show(
  // A single generic notice, not a patient/alert-derived ID.
  id: 193714,
  title: unavailableAlertTitle,
  body: unavailableAlertBody,
  notificationDetails: NotificationDetails(
    android: alertAndroidDetails(
      category,
      icon: _smallNotificationIcon,
      visibility: NotificationVisibility.private,
      notificationCategory: AndroidNotificationCategory.message,
    ),
  ),
  // No clinical content, identifiers, deep link or action payload.
);

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  final type = message.data['type'];
  if (type != 'REMINDER_DUE' && type != 'ALERT') return;
  var unavailableAlert = false;
  if (type == 'ALERT') {
    try {
      final store = SecureCaregiverTokenStore();
      final session = await store.readSession();
      final verification = await verifyCaregiverNotification(session, message.data);
      unavailableAlert = shouldShowUnavailableAlert(verification, message.data);
      if (verification != CaregiverVerification.authorized && !unavailableAlert) {
        return;
      }
      // A logout or account change may have occurred during the request.
      final current = await store.readSession();
      if (current?.token != session?.token ||
          current?.verifiedCaregiver != true) {
        return;
      }
    } catch (_) {
      return;
    }
  }

  final local = FlutterLocalNotificationsPlugin();
  await local.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings(_smallNotificationIcon),
    ),
  );
  // The app may be launching cold from this message, so make sure the
  // channels (and their sounds) exist before showing anything.
  await ensureAlertChannels(_androidPlugin(local));

  if (type == 'REMINDER_DUE') {
    await _showReminderNotification(local, message);
    return;
  }

  if (unavailableAlert) {
    await _showUnavailableAlert(
      local, unavailableAlertSoundCategory(message.data),
    );
    return;
  }
  final data = {...message.data, '_notification_event_id': message.messageId};
  await _showAlertNotification(
    local,
    id: message.data['alert_id']?.hashCode ?? message.hashCode,
    data: data,
  );
}

@pragma('vm:entry-point')
Future<void> notificationActionBackgroundHandler(
  NotificationResponse response,
) async {
  DartPluginRegistrant.ensureInitialized();
  if (response.actionId != _completeReminderAction &&
      response.actionId != _snoozeReminderAction) {
    return;
  }
  final reminder = ReminderDueNotification.fromLocalPayload(response.payload);
  if (reminder == null) return;
  final isSnooze = response.actionId == _snoozeReminderAction;

  try {
    final session = await SecureCaregiverTokenStore().readSession();
    if (session == null || session.type != SessionType.elderlyPatient) return;
    final result = await http
        .post(
          Uri.parse(
            '${AppConfig.backendBaseUrl}/api/v1/reminders/'
            '${Uri.encodeComponent(reminder.occurrenceId)}/'
            '${isSnooze ? 'snooze' : 'complete'}',
          ),
          headers: {
            'authorization': 'Bearer ${session.token}',
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'client_action_id': _uuidV4(),
            if (isSnooze) 'snooze_minutes': 10,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if ((result.statusCode >= 200 && result.statusCode < 300) ||
        result.statusCode == 409) {
      await AleraToast.show(
        isSnooze
            ? 'Reminder has been snoozed for 10 minutes'
            : 'Reminder completed',
      );
    }
  } catch (error) {
    if (kDebugMode) debugPrint('Reminder notification action failed: $error');
  }
}

String _uuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((value) => value.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}

class FcmNotificationService {
  FcmNotificationService._();
  static final instance = FcmNotificationService._();
  final _local = FlutterLocalNotificationsPlugin();
  // Resolve Firebase only inside the operation using it. In particular,
  // register's best-effort guard must also cover an unavailable Firebase app.
  FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  String? _token;
  int _registrationRevision = 0;
  String? _startupToken;
  final _startupCaregiverTaps = <void Function()>[];

  void clearPendingCaregiverNotifications() {
    _startupToken = null;
    _startupCaregiverTaps.clear();
    NotificationTapBus.instance.clearPending();
    HelpRequestNotificationBus.instance.clearPendingCaregiver();
  }

  bool _sameSession(CaregiverSessionController session, String? bearer,
      SessionType? type, int revision) =>
      revision == _registrationRevision &&
      session.canRegisterNotifications &&
      session.accessToken == bearer &&
      session.sessionType == type;

  Future<void> _caregiverTap(
    Map<String, dynamic> data,
    void Function() deliver, {
    bool startup = false,
    void Function()? onUnavailable,
  }) async {
    final controller = CaregiverSessionController.instance;
    if (startup && controller.status == CaregiverSessionStatus.restoring) {
      try {
        final stored = await SecureCaregiverTokenStore().readSession();
        if (stored?.verifiedCaregiver != true ||
            stored?.type != SessionType.caregiver) {
          return;
        }
        if (_startupToken != null && _startupToken != stored!.token) {
          clearPendingCaregiverNotifications();
        }
        _startupToken = stored!.token;
        if (_startupCaregiverTaps.length < 2) {
          _startupCaregiverTaps.add(() {
            unawaited(_caregiverTap(data, deliver));
          });
        }
      } catch (_) {}
      return;
    }
    if (!controller.hasVerifiedCaregiver ||
        !controller.canRegisterNotifications) {
      // An ALERT data message can arrive while restoration is blocked.
      // Never expose its details. A typed saved caregiver may receive only
      // the same generic notice, subject to the current storage snapshot.
      if (onUnavailable != null &&
          controller.status == CaregiverSessionStatus.verificationUnavailable &&
          shouldShowUnavailableAlert(CaregiverVerification.unavailable, data)) {
        try {
          final store = SecureCaregiverTokenStore();
          final saved = await store.readSession();
          final result = await verifyCaregiverNotification(saved, data);
          final current = await store.readSession();
          if (controller.status == CaregiverSessionStatus.verificationUnavailable &&
              saved?.verifiedCaregiver == true &&
              current?.type == SessionType.caregiver &&
              current?.token == saved?.token &&
              result != CaregiverVerification.denied) {
            onUnavailable();
          }
        } catch (_) {}
      }
      return;
    }
    final bearer = controller.accessToken;
    if (bearer == null) return;
    final revision = _registrationRevision;
    final stored = StoredSession(
      bearer, SessionType.caregiver, verifiedCaregiver: true,
    );
    final verification = await verifyCaregiverNotification(stored, data);
    if (!_sameSession(controller, bearer, SessionType.caregiver, revision)) {
      return;
    }
    if (verification == CaregiverVerification.authorized) {
      deliver();
    } else if (shouldShowUnavailableAlert(verification, data)) {
      onUnavailable?.call();
    }
  }

  bool _debugTokenPrinted = false;
  StreamSubscription<String>? _tokenRefreshSubscription;
  String? get debugToken => kDebugMode ? _token : null;

  Future<void> initialize() async {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(_smallNotificationIcon),
      ),
      onDidReceiveNotificationResponse: (response) { unawaited(_handleLocalResponse(response)); },
      onDidReceiveBackgroundNotificationResponse:
          notificationActionBackgroundHandler,
    );

    final android = _androidPlugin(_local);
    await ensureAlertChannels(android);
    await ensureReminderChannel(android, await reminderSoundStore.read());
    // Legacy reminder channel, kept for payloads from older backends.
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        legacyPatientRemindersChannelId,
        'Patient reminders',
        description: 'Time-sensitive reminders for patients',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    );
    FirebaseMessaging.onMessage.listen(_foreground);
    FirebaseMessaging.onMessageOpenedApp.listen((message) { unawaited(_handle(message)); });
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) await _handle(initialMessage, startup: true);
    final localLaunch = await _local.getNotificationAppLaunchDetails();
    if (localLaunch?.didNotificationLaunchApp ?? false) {
      final response = localLaunch?.notificationResponse;
      if (response != null) await _handleLocalResponse(response, startup: true);
    }
  }

  Future<void> register(CaregiverSessionController session) async {
    if (!session.canRegisterNotifications) return;
    final revision = ++_registrationRevision;
    final bearer = session.accessToken;
    final type = session.sessionType;
    if (_startupToken == bearer && session.hasVerifiedCaregiver) {
      final taps = List<void Function()>.of(_startupCaregiverTaps);
      _startupCaregiverTaps.clear();
      _startupToken = null;
      for (final tap in taps) {
        tap();
      }
    } else {
      clearPendingCaregiverNotifications();
    }
    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = null;
    try {
      if (!_sameSession(session, bearer, type, revision)) return;
      await _messaging.requestPermission();
      if (!_sameSession(session, bearer, type, revision)) return;
      final token = await _messaging.getToken();
      if (token == null || token.isEmpty ||
          !_sameSession(session, bearer, type, revision)) {
        return;
      }
      _token = token;
      await _send(token, bearer, type);
      if (!_sameSession(session, bearer, type, revision)) return;
      _tokenRefreshSubscription = _messaging.onTokenRefresh.listen((t) async {
        if (!_sameSession(session, bearer, type, revision)) return;
        if (type == SessionType.caregiver) {
          final client = http.Client();
          try {
            if (await CaregiverAuthApi(client: client)
                .verifyCaregiverSession(bearer!) !=
                CaregiverVerification.authorized) {
              return;
            }
          } finally {
            client.close();
          }
        }
        if (!_sameSession(session, bearer, type, revision)) return;
        _token = t;
        await _send(t, bearer, type);
      });
    } catch (error) {
      if (kDebugMode) debugPrint('FCM registration failed: $error');
    }
  }

  Future<void> unregister(CaregiverSessionController session) async {
    ++_registrationRevision;
    final token = _token;
    final bearer = session.accessToken;
    final sessionType = session.sessionType;

    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = null;
    _token = null;
    _debugTokenPrinted = false;

    if (token == null || bearer == null) return;
    try {
      await http.delete(
        Uri.parse('${AppConfig.backendBaseUrl}${_tokenPath(sessionType)}'),
        headers: {
          'authorization': 'Bearer $bearer',
          'content-type': 'application/json',
        },
        body: jsonEncode({'token': token}),
      );
    } catch (error) {
      if (kDebugMode) debugPrint('FCM unregister failed: $error');
    }
  }

  Future<void> _send(
    String token,
    String? bearer,
    SessionType? sessionType,
  ) async {
    if (bearer == null) return;
    try {
      final response = await http.post(
        Uri.parse(
          '${AppConfig.backendBaseUrl}'
          '${_tokenPath(sessionType)}',
        ),
        headers: {
          'authorization': 'Bearer $bearer',
          'content-type': 'application/json',
        },
        body: jsonEncode({'token': token, 'platform': 'ANDROID'}),
      );
      assert(() {
        if (!_debugTokenPrinted &&
            response.statusCode >= 200 &&
            response.statusCode < 300) {
          debugPrint(
            'FCM token: ${FcmNotificationService.instance.debugToken}',
          );
          _debugTokenPrinted = true;
        }
        return true;
      }());
    } catch (error) {
      if (kDebugMode) debugPrint('FCM token upload failed: $error');
    }
  }

  Future<void> _foreground(RemoteMessage m) async {
    if (isCaregiverNotification(m.data)) {
      await _caregiverTap(
        m.data,
        () => unawaited(_showForeground(m)),
        onUnavailable: () => unawaited(
          _showUnavailableAlert(_local, unavailableAlertSoundCategory(m.data)),
        ),
      );
      return;
    }
    await _showForeground(m);
  }

  Future<void> _showForeground(RemoteMessage m) async {
    if (m.data['type'] == 'HELP_REQUEST') {
      HelpRequestNotificationBus.instance.handle(
        HelpRequestNotification.parse(m.data, messageId: m.messageId),
      );

      final data = {
        ...m.data,
        if (!m.data.containsKey('title') && m.notification?.title != null)
          'title': m.notification!.title!,
        if (!m.data.containsKey('body') && m.notification?.body != null)
          'body': m.notification!.body!,
        '_notification_event_id': m.messageId,
      };

      await _local.show(
        id: m.data['help_request_id']?.hashCode ?? m.hashCode,
        title: data['title'] as String? ?? 'Alera help request',
        body: data['body'] as String? ?? 'A help-request status has changed.',
        notificationDetails: NotificationDetails(
          android: alertAndroidDetails(
            AlertSoundCategory.helpRequest,
            icon: _smallNotificationIcon,
            largeIcon: const DrawableResourceAndroidBitmap(
              _largeNotificationIcon,
            ),
            visibility: NotificationVisibility.private,
            notificationCategory: AndroidNotificationCategory.message,
          ),
        ),
        payload: jsonEncode(data),
      );
      return;
    }

    if (m.data['type'] == 'REMINDER_DUE') {
      await _showReminderNotification(_local, m);
      return;
    }

    if (m.data['type'] == 'ALERT') {
      AlertNotificationArrivalBus.instance.handle(
        AlertNotification.parse(m.data, messageId: m.messageId),
      );
      final d = {
        ...m.data,
        if (!m.data.containsKey('title') && m.notification?.title != null)
          'title': m.notification!.title!,
        if (!m.data.containsKey('body') && m.notification?.body != null)
          'body': m.notification!.body!,
        '_notification_event_id': m.messageId,
      };
      await _showAlertNotification(_local, id: m.hashCode, data: d);
      return;
    }

    final d = {...m.data, '_notification_event_id': m.messageId};
    await _local.show(
      id: m.hashCode,
      title: m.notification?.title ?? 'Alera reminder',
      body: m.notification?.body ?? 'You have a reminder due.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'alera_nudges',
          'Alera reminders',
          importance: Importance.high,
          priority: Priority.high,
          icon: _smallNotificationIcon,
          largeIcon: DrawableResourceAndroidBitmap(_largeNotificationIcon),
        ),
      ),
      payload: jsonEncode(d),
    );
  }

  Future<void> _handle(RemoteMessage message, {bool startup = false}) async {
    if (isCaregiverNotification(message.data)) {
      await _caregiverTap(
        message.data, () => _dispatchTap(message), startup: startup,
      );
      return;
    }
    _dispatchTap(message);
  }

  void _dispatchTap(RemoteMessage message) {
    HelpRequestNotificationBus.instance.handle(
      HelpRequestNotification.parse(message.data, messageId: message.messageId),
    );
    NotificationTapBus.instance.handle(
      AlertNotification.parse(message.data, messageId: message.messageId),
    );
    PatientNudgeTapBus.instance.handle(
      PatientNudgeNotification.parse(
        message.data,
        messageId: message.messageId,
      ),
    );
    ReminderDueTapBus.instance.handle(
      ReminderDueNotification.parse(message.data, messageId: message.messageId),
    );
  }

  Future<void> _handleLocalResponse(
    NotificationResponse response, {bool startup = false}
  ) async {
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(response.payload ?? '');
      if (decoded is Map<String, dynamic>) data = decoded;
    } on FormatException {
      return;
    }
    if (data != null && isCaregiverNotification(data)) {
      await _caregiverTap(
        data, () => _dispatchLocalResponse(response), startup: startup,
      );
      return;
    }
    _dispatchLocalResponse(response);
  }

  void _dispatchLocalResponse(NotificationResponse response) {
    final parsed = ReminderDueNotification.fromLocalPayload(response.payload);
    final action = switch (response.actionId) {
      _completeReminderAction => ReminderNotificationAction.complete,
      _snoozeReminderAction => ReminderNotificationAction.snooze,
      _ => ReminderNotificationAction.open,
    };
    ReminderDueTapBus.instance.handle(parsed?.withAction(action));
    if (action == ReminderNotificationAction.open) {
      HelpRequestNotificationBus.instance.handle(
        HelpRequestNotification.fromLocalPayload(response.payload),
      );
      NotificationTapBus.instance.handle(
        AlertNotification.fromLocalPayload(response.payload),
      );
      PatientNudgeTapBus.instance.handle(
        PatientNudgeNotification.fromLocalPayload(response.payload),
      );
    }
  }

  String _tokenPath(SessionType? sessionType) =>
      sessionType == SessionType.elderlyPatient
      ? '/api/v1/devices/fcm-token'
      : '/api/v1/devices/fcm-token';
}
