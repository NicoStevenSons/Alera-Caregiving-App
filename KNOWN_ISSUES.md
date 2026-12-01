# Known Issues

Use this log for evidenced problems and engineering constraints. Keep feature plans in [ROADMAP.md](ROADMAP.md) and decision rationale in [DECISIONS.md](DECISIONS.md).

## Confirmed Issues

| Issue | Impact | Evidence / reproduction | Workaround | Status |
| --- | --- | --- | --- | --- |
| Some relationship icons are intentional placeholder copies of the error icon. | The relationship picker lacks final icon artwork. | [alera-figma-assets/PLACEHOLDER_ICONS.md](alera-figma-assets/PLACEHOLDER_ICONS.md) identifies each copied file and its use. | Replace artwork in place when supplied. | Open |
| The native payload bridge retains only one latest message while Flutter has no event sink. | Earlier watch messages at that boundary have no native durable queue. Device-level loss has not yet been measured. | [PayloadEventBridge.kt](android/app/src/main/kotlin/com/alera/payloadextraction/PayloadEventBridge.kt) stores one `latestPayload`; the receiver forwards messages through it. | No verified workaround; test the listener gap when the Watch4 is available. | Source-confirmed limitation; device impact unverified |

## Suspected Issues

It remains unverified whether the phone keeps the Flutter listener attached with the screen off or app backgrounded, whether the watch resends missed messages, and how quickly queued readings upload after reconnection. The [device QA procedure](HANDOFF.md) is blocked by Watch4 unavailability.

## Limitations

| Limitation | Scope | Reason | Accepted until |
| --- | --- | --- | --- |
| Local backend source was inspected, but deployed behavior was not. | Authentication, authorization, API semantics, and persistence guarantees. | Endpoint source does not establish the deployed service's state or device-to-backend delivery. | Unknown |
| Background work and notifications are platform-dependent. | Workmanager, FCM, local notification channels, watch input. | Static analysis does not execute OS scheduling, messaging, or device integrations. | Unknown |
| Phone heartbeat and vital persistence are independent paths. | Monitoring continuity claims. | Native service posts phone status; valid HR/SpO₂ require the Flutter listener and local queue. | Compare heartbeat and vital timelines separately during device QA. | Until device QA |
| HR and SpO₂ history pages show only pending local uploads. | Patient-facing reading history. | Both pages call `getAllPending`; successful FIFO uploads delete those rows. | Use test-patient backend evidence for delivered events; do not treat these pages as complete history. | Until history behavior is addressed |
| Steps and sleep do not use the HR/SpO₂ upload queue. | Offline activity-data persistence. | Flutter posts mapped activity data directly to `/api/v1/activity-data`; failures are not inserted into that queue. | Recheck source-specific refresh and upload behavior separately. | Until verified or changed |
| Exact-case service directory names coexist. | Builds and imports on case-sensitive filesystems. | Both `lib/Services/` and `lib/services/` are present and imported. | Until normalized under an approved refactor |

## Technical Debt

| Debt item | Cost / risk | Suggested remediation | Priority |
| --- | --- | --- | --- |
| Placeholder relationship icons | Incomplete visual asset set in a user-facing picker. | Replace the listed SVGs with final assets without changing paths. | Unknown |
| Mixed casing in service directory names | Easy-to-miss import/path errors and reduced portability for tooling. | Assess and normalize only with an import migration plan and platform verification. | Unknown |
