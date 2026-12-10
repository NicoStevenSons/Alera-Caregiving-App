import 'package:flutter/foundation.dart';

import '../../../patient/data/auth/patient_auth_api.dart';
import 'caregiver_auth_api.dart';
import 'caregiver_token_store.dart';
import '../patients/caregiver_patient_selection_store.dart';
import '../../../../services/fcm_notification_service.dart';
import '../../../../Services/monitoring_service.dart';

enum CaregiverSessionStatus {
  restoring,
  verificationUnavailable,
  unauthenticated,
  authenticated,
}

abstract interface class CaregiverSession {
  String? get accessToken;
  String? get householdCode;
  Future<void> clearInvalidSession();
}

// Shared by both roles; retains the existing caregiver API/session integration.
class CaregiverSessionController extends ChangeNotifier
    implements CaregiverSession {
  static final CaregiverSessionController instance = CaregiverSessionController(
    tokenStore: SecureCaregiverTokenStore(),
    authApi: CaregiverAuthApi(),
  );

  final CaregiverTokenStore _tokenStore;
  final CaregiverAuthApi _authApi;
  final PatientAuthApi _patientAuthApi;
  CaregiverSessionStatus _status = CaregiverSessionStatus.restoring;
  StoredSession? _session;
  int _revision = 0;
  bool _signingOut = false;
  Future<void> _storageWork = Future.value();

  factory CaregiverSessionController({
    required CaregiverTokenStore tokenStore,
    required CaregiverAuthApi authApi,
    PatientAuthApi? patientAuthApi,
  }) => CaregiverSessionController._(
    tokenStore,
    authApi,
    patientAuthApi ?? PatientAuthApi(),
  );

  CaregiverSessionController._(
    this._tokenStore,
    this._authApi,
    this._patientAuthApi,
  );

  CaregiverSessionStatus get status => _status;
  SessionType? get sessionType => _session?.type;
  bool get hasVerifiedCaregiver =>
      _status == CaregiverSessionStatus.authenticated &&
      _session?.type == SessionType.caregiver &&
      _session?.verifiedCaregiver == true;
  bool get canRegisterNotifications =>
      !_signingOut &&
      _status == CaregiverSessionStatus.authenticated &&
      (hasVerifiedCaregiver || sessionType == SessionType.elderlyPatient);
  @override
  String? get accessToken => _session?.token;
  @override
  String? get householdCode => _session?.householdCode;

  String? get patientId =>
      _session?.type == SessionType.elderlyPatient ? _session?.patientId : null;

  Future<HouseholdValidationResult> validateHousehold(String householdCode) =>
      _authApi.validateHousehold(householdCode: householdCode);

  Future<void> _serialize(Future<void> Function() operation) {
    final result = _storageWork.then((_) => operation());
    _storageWork = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> restoreSession() async {
    final revision = ++_revision;
    if (_status == CaregiverSessionStatus.verificationUnavailable) {
      _status = CaregiverSessionStatus.restoring;
      notifyListeners();
    }
    await _serialize(() async {
      StoredSession? stored;
      try {
        stored = await _tokenStore.readSession();
      } catch (_) {
        try {
          await _tokenStore.clearSession();
        } catch (_) {
          /* Fail closed. */
        }
      }
      if (revision != _revision) return;
      if (stored?.type == SessionType.caregiver) {
        final verification = stored!.verifiedCaregiver
            ? await _authApi.verifyCaregiverSession(stored.token)
            : CaregiverVerification.denied;
        if (revision != _revision) return;
        if (verification == CaregiverVerification.unavailable) {
          // Keep the saved token, but expose neither bearer nor protected UI.
          _session = null;
          _status = CaregiverSessionStatus.verificationUnavailable;
          await _syncMonitoringForSession(null);
          if (revision != _revision) return;
          notifyListeners();
          return;
        }
        if (verification == CaregiverVerification.denied) {
          await _discardStoredCaregiver(stored);
          stored = null;
        }
      }
      if (revision != _revision) return;
      if (stored == null) FcmNotificationService.instance.clearPendingCaregiverNotifications();
      _session = stored;
      _signingOut = false;
      _status = stored == null
          ? CaregiverSessionStatus.unauthenticated
          : CaregiverSessionStatus.authenticated;
      await _syncMonitoringForSession(stored);
      if (revision != _revision) return;
      notifyListeners();
      if (stored != null) {
        FcmNotificationService.instance.register(this);
      }
    });
  }

  Future<void> _discardStoredCaregiver(StoredSession stored) async {
    final scope = caregiverSelectionScope(stored.token);
    try {
      if (scope != null) {
        await SecureCaregiverPatientSelectionStore().clear(scope);
      }
    } catch (_) {
      // The session still fails closed if preference cleanup fails.
    }
    try {
      await _tokenStore.clearSession();
    } catch (_) {
      // Do not authenticate on storage failure.
    }
  }

  Future<void> login({
    required String householdCode,
    required String email,
    required String password,
  }) async {
    final revision = ++_revision;
    final token = await _authApi.login(
      householdCode: householdCode,
      email: email,
      password: password,
    );
    await _accept(
      StoredSession(
        token,
        SessionType.caregiver,
        verifiedCaregiver: true,
        householdCode: householdCode.trim(),
      ),
      revision,
    );
  }

  Future<void> accessPatient({required String accessCode}) async {
    final revision = ++_revision;
    final result = await _patientAuthApi.access(accessCode: accessCode);

    await _accept(
      StoredSession(
        result.accessToken,
        SessionType.elderlyPatient,
        patientId: result.patientId,
      ),
      revision,
    );
  }

  Future<void> _accept(StoredSession session, int revision) =>
      _serialize(() async {
        if (revision != _revision) return;
        try {
          await _tokenStore.writeSession(session);
        } catch (_) {
          try {
            await _tokenStore.clearSession();
          } catch (_) {
            /* Fail closed. */
          }
          rethrow;
        }
        if (revision != _revision) return;
        await _syncMonitoringForSession(session);
        if (revision != _revision) return;
        _session = session;
        _signingOut = false;
        _status = CaregiverSessionStatus.authenticated;
        notifyListeners();
        FcmNotificationService.instance.register(this);
      });

  Future<void> _clearLocalSession() async {
    ++_revision;
    final stored = _session;
    _signingOut = true;
    final unregister = FcmNotificationService.instance.unregister(this);
    FcmNotificationService.instance.clearPendingCaregiverNotifications();

    //removes the authenticated routes immediately including while secure I/O runs.
    _session = null;
    _status = CaregiverSessionStatus.unauthenticated;
    final cleanup = _serialize(() async {
      if (stored?.type == SessionType.caregiver) {
        await _discardStoredCaregiver(stored!);
      } else {
        await _tokenStore.clearSession();
      }
    });
    await _syncMonitoringForSession(null);
    notifyListeners();
    try {
      await unregister.timeout(const Duration(seconds: 4));
    } catch (_) {}
    await cleanup;
  }

  ///signs out while the current session stays visible so a blocking
  ///"signing out" dialog can sit over the users own page The app only
  ///switches to the login screen once everything below has finished
  ///cleanup that can be slow (push unregister server logout) runs in
  ///parallel with a short cap local credentials are always cleared and a
  ///server-side logout failure is reported afterwards
  Future<void> logout() async {
    final session = _session;
    ++_revision;
    _signingOut = true;
    FcmNotificationService.instance.clearPendingCaregiverNotifications();

    await _syncMonitoringForSession(null);

    Object? serverFailure;

    Future<void> unregisterPush() async {
      try {
        await FcmNotificationService.instance
            .unregister(this)
            .timeout(const Duration(seconds: 4), onTimeout: () {});
      } catch (_) {}
    }

    Future<void> serverLogout() async {
      if (session?.type != SessionType.elderlyPatient) return;
      try {
        await _patientAuthApi.logout(accessToken: session!.token);
      } catch (error) {
        serverFailure = error;
      }
    }

    await Future.wait([unregisterPush(), serverLogout()]);
    await _serialize(_tokenStore.clearSession);

    _session = null;
    _status = CaregiverSessionStatus.unauthenticated;
    notifyListeners();

    if (serverFailure != null) throw serverFailure!;
  }

  @override
  Future<void> clearInvalidSession() => _clearLocalSession();

  Future<void> _syncMonitoringForSession(StoredSession? session) async {
  try {
    if (session?.type == SessionType.elderlyPatient &&
        session?.patientId != null) {
      await MonitoringService.start(
        accessToken: session!.token,
        patientId: session.patientId!,
      );
    } else {
      await MonitoringService.stop();
    }
  } catch (error, stackTrace) {
    debugPrint('Monitoring service sync failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
}


}
