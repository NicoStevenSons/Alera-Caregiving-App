# Roadmap

This is a source-level implementation snapshot at main revision `3d7ba339`, not a delivery commitment or device-verification result. The repository does not provide approved roadmap priorities, owners, targets, or completion dates; those fields remain unknown rather than inferred from source code or branch names.

## Implemented at the Recorded Revision

| Capability observed in source | Evidence | Completion date |
| --- | --- | --- |
| Role-aware caregiver and elderly/patient authentication routing | [lib/features/caregiver/presentation/auth/caregiver_auth_gate.dart](lib/features/caregiver/presentation/auth/caregiver_auth_gate.dart) | Unknown |
| Caregiver patient, alert, reminder, help-request, and trend features | [lib/features/caregiver/](lib/features/caregiver/), [lib/features/reminders/](lib/features/reminders/) | Unknown |
| Elderly/patient reminder, help-request, device-status, and phone-side watch-payload handling | [lib/features/elderly/](lib/features/elderly/), [lib/interfaces/elderly_interface.dart](lib/interfaces/elderly_interface.dart), [PhonePayLoadReceiverService.kt](android/app/src/main/kotlin/com/alera/payloadextraction/PhonePayLoadReceiverService.kt) | Unknown |
| Native phone heartbeat service and Flutter-to-SQLite HR/SpO₂ upload path | [AleraMonitoringService.kt](android/app/src/main/kotlin/com/alera/payloadextraction/AleraMonitoringService.kt), [watch_listener_controller.dart](lib/Services/watch_listener_controller.dart), [lib/database/alera_database.dart](lib/database/alera_database.dart) | Unknown |
| Separate steps/sleep activity-data upload path and reminder cache/action queue | [activity_data_api_service.dart](lib/features/elderly/data/api/activity_data_api_service.dart), [lib/database/alera_database.dart](lib/database/alera_database.dart) | Unknown |
| Firebase/local-notification integration and Android reminder sound selection | [lib/services/fcm_notification_service.dart](lib/services/fcm_notification_service.dart), [docs/notification-sounds.md](docs/notification-sounds.md) | Unknown |

## In Progress

Documentation reconciliation is prepared in the main working tree and awaits separate review/commit. Watch4 device QA is paused because the watch is unavailable; see [HANDOFF.md](HANDOFF.md). Neither establishes an approved delivery milestone.

## Planned

No approved future work was identified.

## Proposed

The current handoff recommends completing and verifying existing frontend screens and resuming device QA when the Watch4 is available. These are working priorities for this cleanup, not approved roadmap commitments; no owner or date is assigned.

## Notes

- The UI guide lists icon replacement and consistency follow-ups, but does not establish ownership, priority, or commitment. See [docs/ui-guide.md](docs/ui-guide.md) and [alera-figma-assets/PLACEHOLDER_ICONS.md](alera-figma-assets/PLACEHOLDER_ICONS.md).
- Record material scope changes and their rationale in [DECISIONS.md](DECISIONS.md).
