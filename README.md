<div align="center">
  <img src="assets/icons/alera-logo-no-padding.png" alt="Alera logo" width="100" />
  <h1>Alera — Caregiving App</h1>
  <p><strong>Smartwatch-first health monitoring for older adults and their caregivers.</strong></p>
  <p>
    <img src="https://img.shields.io/badge/Flutter-3.44.8-02569B?logo=flutter&logoColor=white" alt="Flutter 3.44.8" />
    <img src="https://img.shields.io/badge/Dart-3.12.2-0175C2?logo=dart&logoColor=white" alt="Dart 3.12.2" />
    <img src="https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white" alt="Android" />
    <a href="https://github.com/NicoStevenSons/Alera-Caregiving-App/actions/workflows/ci.yml"><img src="https://github.com/NicoStevenSons/Alera-Caregiving-App/actions/workflows/ci.yml/badge.svg?branch=main" alt="Flutter CI" /></a>
    <img src="https://img.shields.io/badge/Status-In%20Development-8B5CF6" alt="In development" />
  </p>
  <p>
    <a href="#features">Features</a> ·
    <a href="#architecture">Architecture</a> ·
    <a href="#getting-started">Getting Started</a> ·
    <a href="#documentation">Documentation</a>
  </p>
</div>

## Overview

**Alera** is a BS Information Technology capstone project developed at Holy Name University. It is designed to help caregivers stay informed about the health and daily well-being of older adults through smartwatch-based monitoring, accessible patient interfaces, and timely health alerts.

This repository contains the Flutter mobile application, including the caregiver experience and the elderly/patient experience. The backend and smartwatch application are maintained in separate repositories.

Alera is a monitoring and caregiving support tool, not a medical diagnostic device or a replacement for emergency services or professional medical care.

## Features

| Caregiver experience | Elderly/patient experience |
| --- | --- |
| Health monitoring dashboard | Simplified home interface |
| Patient registration and management | Patient access and authentication |
| Vital readings and trend views | Watch-derived health data display |
| Health alerts and alert management | Device status and monitoring |
| Reminder management | Reminders and reminder actions |
| Help request management | Help requests |

Additional client capabilities include secure session storage, push and local notifications, SQLite-backed queues and caches for selected operations, and Android background synchronization.

These are implemented client capabilities, not guarantees of end-to-end delivery or clinical accuracy. See [Known Issues](KNOWN_ISSUES.md) for current limitations.

## Technology Stack

| Technology | Purpose |
| --- | --- |
| Flutter / Dart | Mobile application and user interfaces |
| Kotlin / Android | Wearable message reception and native monitoring services |
| FastAPI | External Alera REST API |
| PostgreSQL / Supabase | Backend data persistence and selected client integrations |
| Firebase Cloud Messaging | Push notification integration |
| SQLite | Local upload queues and reminder cache |
| Flutter Secure Storage | Authentication session storage |
| Workmanager | Periodic background tasks |
| Health Connect | Supported activity and sleep data integration |
| FL Chart | Health data visualization |
| GitHub Actions | Automated analysis, testing, and Android builds |

## Architecture

```mermaid
flowchart TD
    W[Smartwatch] -->|Wearable messages| N[Android native receiver]
    N --> P[Flutter patient interface]
    P -->|Valid HR and SpO2 events| Q[(SQLite upload queue)]
    Q -->|FIFO upload and retry| B[FastAPI backend]
    H[Health Connect] -->|Activity and sleep| P
    P -->|Activity data and patient actions| B
    M[Native phone monitoring service] -->|Phone device status| B
    C[Flutter caregiver interface] <-->|Authenticated REST API| B
    B <--> D[(PostgreSQL / Supabase)]
    B -.->|Push notification integration| F[Firebase Cloud Messaging]
    F -.-> C
    F -.-> P
```

The diagram describes the intended integration and implemented phone-side paths at a high level. Phone heartbeats, queued vital readings, and activity uploads are separate data flows. Full device-to-backend reliability requires physical-device verification.

For detailed component responsibilities, integration boundaries, and data flows, see [ARCHITECTURE.md](ARCHITECTURE.md).

### Related repositories

| Repository | Responsibility |
| --- | --- |
| [Alera Caregiving App](https://github.com/NicoStevenSons/Alera-Caregiving-App) | Flutter caregiver and patient application (this repository) |
| [Alera Backend](https://github.com/exzestentialcrisis/alera-backend) | REST API, health-event processing, and backend services |
| [Smartwatch Payload Extraction](https://github.com/NicoStevenSons/SmartwatchPayloadExtraction) | Smartwatch-side sensor data extraction |

## Project Structure

```text
Alera-Caregiving-App/
├── android/                # Native Android code and wearable integration
├── assets/                 # Application assets
├── alera-figma-assets/     # Design assets and icons
├── docs/                   # Feature and UI documentation
├── lib/
│   ├── config/             # Application configuration
│   ├── database/           # Local database and persistence
│   ├── design_system/      # Shared theme, tokens, and components
│   ├── features/           # Feature-specific data and presentation
│   ├── interfaces/         # Role-specific interfaces and entry flow
│   ├── models/             # Shared data models
│   ├── services/           # Integration and notification services
│   ├── Services/           # Existing monitoring and upload services
│   └── main.dart           # Application entry point
├── packages/               # Local reusable packages
├── test/                   # Automated tests
├── .github/workflows/      # Continuous integration
└── pubspec.yaml            # Dependencies and asset declarations
```

**Note:** `lib/Services/` and `lib/services/` are distinct existing directories. Preserve their exact casing, especially on Linux.

## Getting Started

### Prerequisites

- Git
- Flutter SDK **3.44.8** (pinned by CI), including Dart 3.12.2
- Android SDK and Android Studio or equivalent Android development tools
- JDK 17 (used by CI)
- An Android device or emulator for app development
- A compatible physical Android phone and smartwatch for wearable integration testing
- Access to an authorized Alera backend and development Firebase/Supabase configuration for connected testing

### 1. Clone the repository

```bash
git clone https://github.com/NicoStevenSons/Alera-Caregiving-App.git
cd Alera-Caregiving-App
```

### 2. Verify the development environment

```bash
flutter --version
flutter doctor
```

### 3. Install dependencies

```bash
flutter pub get
```

### 4. Configure integrations

Application configuration is defined in [`lib/config/app_config.dart`](lib/config/app_config.dart). Android Firebase configuration is located in `android/app/google-services.json`.

The backend base URL supports a Dart compile-time override. To target an authorized development backend, use:

```bash
flutter run --dart-define=ALERA_BACKEND_BASE_URL=https://your-dev-api.example.com
```

Replace the example URL with the appropriate backend base URL. Coordinate Firebase and Supabase settings with the team before testing against a different environment. The URL override alone does not switch every integration to a separate environment.

Never commit private API keys, service-role keys, OAuth credentials, access tokens, or real patient data. Use designated test accounts and synthetic data.

### 5. Run the application

```bash
flutter devices
flutter run
```

Use the authorized development configuration when running connected tests. The default app configuration may point at shared services.

### Build an Android debug APK

```bash
flutter build apk --debug
```

Default output: `build/app/outputs/flutter-apk/app-debug.apk`.

Android is the primary integration target. Other platform scaffolds exist, but equivalent wearable, notification, and background behavior is not established across platforms.

## Testing and Continuous Integration

Run the same core checks locally before opening a pull request:

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
```

Run a focused test by specifying its path:

```bash
flutter test test/path_to_test.dart
```

The [Flutter CI workflow](.github/workflows/ci.yml) runs on pushes and pull requests targeting `main` and supports manual execution. It verifies the pinned SDK and lockfile, performs static analysis, runs automated tests, and compiles an Android debug APK. It does not deploy the application.

Physical-device QA is separate from CI. Use the procedure in [HANDOFF.md](HANDOFF.md) to validate wearable connectivity, screen-off/background operation, offline recovery, and matching backend persistence using test-patient records.

## Development Workflow

1. Update your local `main` branch.
2. Create a dedicated feature, fix, or documentation branch.
3. Follow the existing feature structure and shared design system.
4. Add or update relevant tests and documentation.
5. Run analysis and tests; build the APK when relevant.
6. Push the branch and open a pull request for review.

```bash
git switch main
git pull --ff-only origin main
git switch -c feature/your-feature-name
```

Keep changes focused, avoid committing unrelated files, and preserve API compatibility with the backend. Refer to [AGENTS.md](AGENTS.md) and the [UI guide](docs/ui-guide.md) for repository-specific development guidance.

## Documentation

| Document | Description |
| --- | --- |
| [ARCHITECTURE.md](ARCHITECTURE.md) | System structure, integrations, and data flows |
| [ROADMAP.md](ROADMAP.md) | Implementation snapshot and future planning |
| [DECISIONS.md](DECISIONS.md) | Recorded architectural and engineering decisions |
| [KNOWN_ISSUES.md](KNOWN_ISSUES.md) | Confirmed issues, limitations, and technical debt |
| [HANDOFF.md](HANDOFF.md) | Engineering handoff and device QA procedure |
| [AGENTS.md](AGENTS.md) | Repository-specific development instructions |
| [UI Guide](docs/ui-guide.md) | Design system and UI conventions |
| [Feature Documentation](docs/) | Feature-specific contracts and implementation notes |

## Project Status

Alera is under active development as an academic capstone project. While the client includes health monitoring, notifications, patient workflows, and local persistence, end-to-end background monitoring and wearable reliability remain subject to device testing. Consult the roadmap and known issues before relying on any feature in a real-world caregiving setting.

## Privacy and Data Protection

Alera handles potentially sensitive health information. Use only authorized accounts and environments, restrict access to patient data, and avoid including identifiable patient information in logs, screenshots, issue reports, test fixtures, or repository files.

Report security or privacy concerns privately to the project maintainers rather than publishing sensitive details in a public issue.

---

<div align="center">
  <strong>Alera</strong><br />
  BS Information Technology · Holy Name University<br />
  Tagbilaran City, Bohol, Philippines<br /><br />
  Built to support better-connected caregiving.
</div>
