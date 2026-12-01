# Development Handoff

## Current Objective

Persistent project documentation has been brought into the main working tree and reconciled with phone-side source. Resume device verification of watch vital persistence when the Galaxy Watch4 is available. Frontend priorities below are recommendations, not an approved roadmap.

## Repository State

- Main worktree: `main` at `3d7ba33967e4d681ced1575d6a28fd79302e3568`. The six designated documentation files are untracked and uncommitted; no application code was changed. Locally known `origin/main` matched HEAD at preflight; remote freshness was not checked.
- Documentation-only commit `90e223a` on `feature/caregiver-dashboard-layout` supplied the five other root documents. The existing QA handoff was preserved and updated rather than replaced. No branch merge or cherry-pick was performed.
- `feature/reminder-timeline-ui` is an ancestor of main, but its separate worktree has 47 uncommitted modifications. Those modifications were not changed or copied.

## Completed Work

- Inspected the mobile watch receiver, one-payload native event bridge, Flutter listener, local upload queue, FIFO uploader, background sync task, and native phone heartbeat service.
- Reconciled `AGENTS.md`, `ARCHITECTURE.md`, `DECISIONS.md`, `ROADMAP.md`, and `KNOWN_ISSUES.md` with current main. Source-level phone behavior, device-level unknowns, and unapproved priorities are labeled separately.
- Prepared the focused device procedure below. It has **not** been executed: the Watch4 is unavailable.
- Read-only ADB inspection previously found an Android 14 `CPH2359` phone with debuggable `com.alera.payloadextraction` installed. At that snapshot, the app process was in the background, the monitoring service was absent, and `BLUETOOTH_CONNECT` was reported ungranted. Recheck all three before device testing; no permission was changed.
- Confirmed the tips of `feature/notification-sounds`, `feature/patient-editing-ui`, and `feature/reminder-timeline-ui` are ancestors of main. See the current branch list before considering any branch cleanup.
- Inspected the 47 reminder-worktree edits. They span watch/Health Connect services, caregiver and elderly UI, reminder and notification presentation, design-system widgets, and tests. Sampled diffs show formatting and trailing-comma changes rather than an isolated feature; a full semantic validation was not run.

## Working Constraints

- Keep documentation integration separate from application code. No architecture decision or delivery milestone was approved by this documentation work.
- Treat phone heartbeat continuity and vital continuity as separate results. The native heartbeat runs independently of the Flutter vital listener.
- HR/SpO₂ history pages display only pending local queue rows. Steps and sleep post activity data separately and do not use the HR/SpO₂ queue.
- Use a designated test-patient session and test-patient-scoped backend evidence only. Do not collect raw receiver or Flutter payload logs because they can contain health data.

## Verification Results

- **Executed:** `aera preflight --json`, Git ancestry/worktree inspection, read-only ADB device/package/process/service checks, and source/document review. No code tests, watch measurements, or test-patient backend queries were run. The local backend router was inspected for endpoint shape; deployed behavior was not verified.
- **Established from phone source:** `PayloadEventBridge` holds only the latest payload in process memory when no Flutter event sink is attached. Valid heart-rate and SpO₂ readings enter SQLite only after the Flutter listener handles them. Successful FIFO uploads delete pending rows, which means the HR/SpO₂ history pages are not a complete measurement archive. Steps and sleep use `/api/v1/activity-data` without that queue. The native phone service schedules heartbeat posts every 60 seconds; periodic health-event queue upload is registered with a 15-minute interval and network constraint, subject to OS scheduling.
- **Watch-side status:** Watch application implementation, resend behavior, and actual measurement cadence have not been verified from watch source or device tests.
- **Unverified on device:** foreground, screen-off, background, listener-gap, multiple-reading, process-restart, and offline-recovery behavior.

## Device QA Procedure

Before each scenario, record test-patient ID in a private test record, phone/watch build and connection state, app process ID, listener state, watch measurement type and `measured_at`, queue ID if logged, upload result, and matching backend `external_event_id` or `recorded_at`. Filter logs to event/service tags and queue-status messages; exclude raw `Payload:` and `Flutter received payload:` lines. A backend event matched to the designated test patient is the final persistence evidence.

| Scenario | Expected and observable evidence | Pass/fail rule | Manual step |
| --- | --- | --- | --- |
| Foreground | One valid watch reading traverses receiver, Flutter listener, local queue, uploader, and backend. | Pass when the same reading reaches the backend; locate the first missing link otherwise. | Open patient view; take a watch reading. |
| Phone screen off | Watch reading arrives while the screen is off, or is recovered after wake. | Pass only when the recorded reading reaches queue and backend. | Turn screen off/on; take a watch reading. |
| App background | Receiver, listener state, queue, and backend timeline are recorded after Home. | Pass only when the reading reaches backend. Home alone does not prove listener absence. | Background app; take a watch reading. |
| Flutter listener unavailable | `AleraFlutterBridge: Flutter stopped listening` precedes watch receipt; reattachment is logged. | Pass only if the reading is recovered and persisted. Without the detach log, mark untested. | Reach a safe in-app listener-detached state without ending the test session. |
| Multiple readings without listener | Two distinct watch receipts occur during one confirmed listener gap. | Require both backend events for complete persistence. Source predicts only the latest bridge payload is replayed; record any alternate resend path. | Take two separated readings; restore patient view. |
| Process restart | Compare readings queued before restart with one held only in native memory. | Queued reading survives and uploads; a bridge-only reading is expected to be lost unless the watch resends. Record each separately. | Controlled restart on the designated test device; never force-stop, clear data, or reboot for this test. |
| Internet loss/reconnection | A reading is queued during phone internet loss; network failure and later upload are visible. | Pass when the same reading reaches backend after reconnection, allowing for Workmanager delay. | Interrupt only phone internet while preserving watch link; restore it. |
| Backend delivery | Match each test reading by event ID/time in test-patient backend records. | A UI update or HTTP log alone is insufficient; require a matching persisted event. | Authorized test-patient backend access. |
| Heartbeat versus vitals | Compare `AleraHeartbeat` response or test-patient phone `last_seen_at` with vital event times. | Report continuity separately; heartbeat success never counts as vital success. | Ensure monitoring service is running through normal app flow. |

ADB/scripts can collect package, PID, activity, service, screen, and filtered log timelines, send Home/wake actions, and compare supplied timestamps. Wearing/operating the Watch4, producing valid measurements, and preserving its link during network loss require physical interaction. Do not use raw payload logs, private SQLite reads, real patient records, permission changes, or destructive device commands.

## Incomplete Work and Blockers

- **Primary blocker:** Galaxy Watch4 unavailable, so no physical vital-persistence scenario can run.
- The prior phone snapshot lacked the native monitoring service and reported `BLUETOOTH_CONNECT` ungranted. Recheck under a designated test-patient session through the normal app flow; do not change permissions through ADB.
- Backend test-patient observation path and watch build/version have not been confirmed.
- Documentation is reconciled in the main working tree but remains untracked and uncommitted. Review the six-file diff and commit it separately when authorized.
- The reminder worktree's broad formatting edits should not be applied wholesale to main. They have not been proven semantically identical and may collide with newer main changes.

## Next Steps

1. Verify the six documentation files and commit them as a separate docs-only change when authorized.
2. Triage the 47 reminder-worktree edits by comparing each intended behavior with current main; retain only individually justified changes after focused tests.
3. Work on independent frontend polish and widget tests for existing caregiver/elderly screens, empty/loading/error states, accessibility, and design-system consistency. Avoid depending on unverified watch delivery or pending API responses.
4. When the Watch4 returns, confirm a designated test patient, watch/phone connectivity, and normal monitoring setup. Run the foreground single-valid-HR baseline first, matching receiver, Flutter, queue, upload, and backend timestamps; then continue through the device QA table.

## Relevant Files

- `android/app/src/main/kotlin/com/alera/payloadextraction/PayloadEventBridge.kt`
- `android/app/src/main/kotlin/com/alera/payloadextraction/AleraMonitoringService.kt`
- `lib/Services/watch_listener_controller.dart`
- `lib/Services/fifo_upload_service.dart`
- `lib/Services/background_sync_service.dart`
- `docs/ui-guide.md`
