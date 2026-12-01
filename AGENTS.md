# Alera Caregiving App

## Purpose

A Flutter application with caregiver and elderly/patient experiences for authentication, patient management, health monitoring, reminders, alerts, and help requests. This summary describes the phone-side implementation at the main revision recorded in [HANDOFF.md](HANDOFF.md). Watch-side behavior and deployed backend behavior require separate verification.

## Context Index

| Need | Source of truth |
| --- | --- |
| System structure, integrations, and boundaries | [ARCHITECTURE.md](ARCHITECTURE.md) |
| Implemented capability snapshot and unverified planning | [ROADMAP.md](ROADMAP.md) |
| Significant choices with recorded rationale | [DECISIONS.md](DECISIONS.md) |
| Current repository state and verification | [HANDOFF.md](HANDOFF.md) |
| Evidenced constraints and debt | [KNOWN_ISSUES.md](KNOWN_ISSUES.md) |
| UI rules and reusable UI components | [docs/ui-guide.md](docs/ui-guide.md) |
| Feature-specific client contracts | [docs/](docs/) |

## Project Instructions

- Keep Flutter UI work aligned with [docs/ui-guide.md](docs/ui-guide.md).
- Preserve the caregiver and elderly/patient interface split; shared behavior belongs in the established feature, service, or design-system layers.
- Treat the HTTP backend and notification payloads as external contracts; do not infer backend changes from this client alone.
- Distinguish phone heartbeat, queued HR/SpO₂ events, and direct steps/sleep uploads when discussing monitoring behavior. Consult [ARCHITECTURE.md](ARCHITECTURE.md) and the device procedure in [HANDOFF.md](HANDOFF.md).
- Run `flutter analyze` and focused `flutter test` checks appropriate to the change. See [HANDOFF.md](HANDOFF.md) for the last recorded result.

## Quick Facts

- **Repository root:** `Alera-Caregiving-App`
- **Primary technology:** Flutter / Dart
- **Primary verification command:** `flutter analyze`
- **Owner or team:** Unknown
