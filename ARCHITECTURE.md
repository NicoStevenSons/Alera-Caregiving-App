# Architecture

## Purpose and Scope

At main revision `3d7ba339`, this repository implements a Flutter client for a caregiving product. It provides authenticated caregiver and elderly/patient interfaces, patient and monitoring views, reminders, alerts, help requests, notifications, and local persistence for selected offline work. The watch application source was not part of this inspection; watch-side behavior remains unverified.

The repository is a client application, not the backend service. It contains HTTP client contracts for an external service and initializes Supabase, Firebase, and Android-oriented notification/work APIs. A local backend repository was inspected for endpoint shape, but deployed backend behavior, data retention, and product ownership remain unverified.

## Components

| Component | Responsibility | Interfaces / dependencies |
| --- | --- | --- |
| Application startup | Initializes Firebase, FCM notification handling, Workmanager, reminder notifications, and Supabase before showing the authenticated entry flow. | [lib/main.dart](lib/main.dart), [lib/config/app_config.dart](lib/config/app_config.dart) |
| Authentication and role routing | Restores a secure stored session; routes a caregiver to `CaregiverShell` or an elderly/patient user to `ElderlyInterface`. | [lib/features/caregiver/presentation/auth/caregiver_auth_gate.dart](lib/features/caregiver/presentation/auth/caregiver_auth_gate.dart), [lib/features/caregiver/data/auth/caregiver_session_controller.dart](lib/features/caregiver/data/auth/caregiver_session_controller.dart) |
| Caregiver feature | Provides the shell, dashboard, people/patient management, alerts, reminders, help requests, trends, and more screens. | [lib/features/caregiver/](lib/features/caregiver/), [lib/features/reminders/](lib/features/reminders/) |
| Elderly/patient feature | Provides simplified home, reminders, device status, help requests, watch-derived health-data display, and queue processing. | [lib/interfaces/elderly_interface.dart](lib/interfaces/elderly_interface.dart), [lib/features/elderly/](lib/features/elderly/) |
| Design system | Defines shared colors, typography, spacing, themes, status components, and reusable widgets. | [lib/design_system/](lib/design_system/), [docs/ui-guide.md](docs/ui-guide.md) |
| Local persistence | Maintains SQLite upload, reminder-cache, and reminder-action-queue tables; secure storage maintains session and selected settings. | [lib/database/alera_database.dart](lib/database/alera_database.dart), [lib/Services/upload_queue_service.dart](lib/Services/upload_queue_service.dart) |
| Integration and notification services | Sends HTTP requests, handles FCM/local notifications, receives watch payloads, and schedules background queue processing. | [lib/services/](lib/services/), [lib/Services/](lib/Services/) |

## Data Flows

1. App launch -> startup initialization -> secure-session restoration -> role-specific interface. The app currently enters through [lib/main.dart](lib/main.dart) and [lib/interfaces/interface_selection.dart](lib/interfaces/interface_selection.dart).
2. Caregiver or patient credentials/access code -> authentication API -> secure session storage -> bearer-authenticated feature data sources. The session controller wires both role types; see [lib/features/caregiver/data/auth/caregiver_session_controller.dart](lib/features/caregiver/data/auth/caregiver_session_controller.dart).
3. Caregiver UI -> feature controller/data source -> external `/api/v1/...` HTTP endpoints -> DTO/domain model -> rendered view. Examples include patients in [lib/features/caregiver/data/api/caregiver_patient_api_data_source.dart](lib/features/caregiver/data/api/caregiver_patient_api_data_source.dart) and reminders in [lib/features/reminders/data/reminder_api_data_source.dart](lib/features/reminders/data/reminder_api_data_source.dart).
4. Android's `PhonePayloadReceiverService` accepts wearable messages and passes them to `PayloadEventBridge`. The bridge sends to an attached Flutter event sink; without one, it retains only the latest payload in process memory, with no durable queue at that boundary. See [PhonePayLoadReceiverService.kt](android/app/src/main/kotlin/com/alera/payloadextraction/PhonePayLoadReceiverService.kt), [PayloadEventBridge.kt](android/app/src/main/kotlin/com/alera/payloadextraction/PayloadEventBridge.kt), and [MainActivity.kt](android/app/src/main/kotlin/com/alera/payloadextraction/MainActivity.kt).
5. The Flutter patient view's watch listener validates HR and SpO₂ readings, maps valid readings to health events, inserts them into SQLite `upload_queue`, then runs the FIFO uploader when backend upload is enabled. SQLite is intended to retain queued rows across app process lifetimes; this has not been verified on a device. HTTP 422 moves a row to `DEAD_LETTER` after three rejected attempts. Queue processing also runs on patient-view resume and via a network-constrained periodic Workmanager task. Device delivery and scheduling remain unverified. See [watch_listener_controller.dart](lib/Services/watch_listener_controller.dart), [fifo_upload_service.dart](lib/Services/fifo_upload_service.dart), [background_sync_service.dart](lib/Services/background_sync_service.dart), and [lib/main.dart](lib/main.dart).
6. Steps and sleep use separate Health Connect refresh and activity-data paths. `MainActivity` sends refresh results to Flutter; the listener posts activity data to `/api/v1/activity-data` without inserting these records into `upload_queue`. Failed steps uploads rely on a later refresh of the daily snapshot; sleep upload failures are logged but not queued by this path. See [health_connect_refresh_service.dart](lib/Services/health_connect_refresh_service.dart), [activity_data_mapper.dart](lib/Services/activity_data_mapper.dart), and [activity_data_api_service.dart](lib/features/elderly/data/api/activity_data_api_service.dart).
7. An authenticated patient session starts the native `AleraMonitoringService`, which posts `PHONE` device status to `/api/v1/device-status` on a 60-second schedule while its foreground service is running. This is independent of the Flutter vital listener and SQLite queue. A phone heartbeat is therefore not evidence of vital persistence. See [caregiver_session_controller.dart](lib/features/caregiver/data/auth/caregiver_session_controller.dart), [MonitoringServiceBridge.kt](android/app/src/main/kotlin/com/alera/payloadextraction/MonitoringServiceBridge.kt), and [AleraMonitoringService.kt](android/app/src/main/kotlin/com/alera/payloadextraction/AleraMonitoringService.kt).
8. The patient HR and SpO₂ history pages query only `PENDING` upload-queue rows. Successful FIFO uploads delete those rows, so these pages are views of unsent readings rather than complete measurement history or proof of backend delivery. See [heart_rate_history_page.dart](lib/interfaces/pages/records/heart_rate_history_page.dart), [spo2_history_page.dart](lib/interfaces/pages/records/spo2_history_page.dart), and [upload_queue_service.dart](lib/Services/upload_queue_service.dart).
9. Firebase message -> FCM/local-notification service -> in-process notification bus -> caregiver or elderly/patient navigation/action handling. See [lib/services/fcm_notification_service.dart](lib/services/fcm_notification_service.dart), [lib/services/alert_notification.dart](lib/services/alert_notification.dart), and [lib/services/reminder_due_notification.dart](lib/services/reminder_due_notification.dart).

## External Dependencies

| Dependency | Purpose | Ownership / failure boundary |
| --- | --- | --- |
| Alera HTTP backend | Authentication and `/api/v1` domain operations for patients, alerts, reminders, health events, activity data, device status, and help requests. | External to this repository. Local endpoint source was inspected, but deployed behavior was not. Base URL is configured in [lib/config/app_config.dart](lib/config/app_config.dart). |
| Firebase Core and Messaging | App initialization and FCM message/token handling. | Firebase service and platform configuration; runtime availability is unverified. |
| Supabase | Initialized at launch and used by elderly reminder sync/service code. | Hosted service configuration; schema and deployed behavior are unknown. |
| Android notification APIs | Local notification channels and user-selectable reminder sound behavior. | Android OS/user settings determine final channel behavior. See [docs/notification-sounds.md](docs/notification-sounds.md). |
| SQLite / secure storage | On-device queues, cache, sessions, and selected settings. | Device-local data; migration/recovery behavior is defined only where implemented in the client. |
| Workmanager | Periodic background health-upload invocation. | OS scheduling constraints may delay or prevent execution; device behavior was not tested in this documentation pass. |

## Technical Boundaries

- The client packages bearer tokens in data sources, but authorization is an external backend responsibility. Do not treat client-side route selection as an authorization boundary.
- The code uses both `lib/Services/` and `lib/services/`. Imports must preserve their exact casing on case-sensitive filesystems.
- The local health-event queue improves retry behavior only after Flutter handles a reading. It is not evidence of end-to-end or exactly-once delivery; the one-payload native bridge can lose earlier messages while the Flutter sink is absent.
- Source inspection establishes phone-side code paths, not actual screen-off, background, process-restart, or offline behavior. See [HANDOFF.md](HANDOFF.md) for the blocked device procedure.
- Existing detailed contracts are feature documentation, not new architectural records: [docs/patient-editing.md](docs/patient-editing.md), [docs/reminder-timeline.md](docs/reminder-timeline.md), and [docs/notification-sounds.md](docs/notification-sounds.md).

## Related Records

- Current implementation snapshot and unverified planning: [ROADMAP.md](ROADMAP.md)
- Evidenced constraints: [KNOWN_ISSUES.md](KNOWN_ISSUES.md)
- Repository revision and verification: [HANDOFF.md](HANDOFF.md)
