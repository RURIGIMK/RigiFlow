# RigiFlow

A Flutter mobile application exploring secure authentication, cloud backed workflows, local persistence, notifications, and AI enabled features.

## Overview

RigiFlow is a mobile focused project built with Flutter and Dart. The application combines Firebase services with local device storage to explore how a modern mobile application can support authenticated users, cloud data, offline friendly persistence, and intelligent features.

## Engineering Highlights

- Firebase Authentication with Google and Apple sign in support
- Cloud Firestore for application data
- Firebase App Check integration
- Firebase AI integration for AI enabled workflows
- SQLite for local persistence
- Shared preferences for lightweight local state
- Permission handling and device capabilities
- Telephony related functionality
- Localisation support
- Reusable application theming and feature based organisation

## Technology

| Area | Technologies |
| --- | --- |
| Mobile | Flutter, Dart |
| Authentication | Firebase Auth, Google Sign In, Sign in with Apple |
| Cloud data | Cloud Firestore |
| AI | Firebase AI |
| Local data | SQLite, Shared Preferences |
| Device services | Permission Handler, Telephony |
| Networking | HTTP |
| UI | Material Design, Google Fonts, Flutter Animate |

## Architecture

The project is organised around application core services and feature areas. The entry point initialises Firebase, environment configuration, App Check, localisation, theming, and the authentication gate before presenting the application.

This structure keeps authentication and application startup concerns separate from individual feature implementations and provides a foundation for extending the mobile application without putting all logic into a single entry point.

## Configuration

Environment specific values should be kept outside source control. The application expects a local `.env` file during development. Do not commit credentials, API keys, or other secrets.

## Getting Started

1. Install Flutter and the Dart SDK.
2. Clone the repository.
3. Configure the Firebase project for the platforms you intend to run.
4. Create the required local environment configuration.
5. Run `flutter pub get`.
6. Start the application with `flutter run`.

## Development

Run static analysis with:

```bash
flutter analyze
```

Run the test suite with:

```bash
flutter test
```

## Status

RigiFlow is an active development project and is presented as a mobile engineering project rather than a finished production product.
