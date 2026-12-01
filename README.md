# RigiFlow

A personal finance app for Kenya, built with Flutter. RigiFlow reads M-PESA and bank SMS on your phone, turns them into a clean ledger, and gives you one place to see, pay and plan your money.

## What it does

- **Home:** what you've spent this month, the forecast for month end with a likely range, and your spending month by month.
- **Activity:** every M-PESA and bank transaction, read automatically from SMS. Supports M-PESA plus Equity, KCB, Co-op, NCBA, Stanbic, Absa, I&M, DTB, Family and Standard Chartered. Search, filter, and re-categorise; RigiFlow learns from your corrections.
- **Insights:** forecast chart, where the money went by category, unusual spending, transaction fees, a 6-month trend and every month on record.
- **Budgets** per category with a pace marker and suggested limits.
- **Fuliza** tracked from SMS and flagged on Home while you owe.
- **Ask RigiFlow** and an AI-written monthly summary, using Groq (free), ChatGPT or Gemini with your own API key.
- **Household:** a second device or family member can view your data read-only.
- App lock, hide amounts, CSV export, delete local or cloud data.

### The forecast
`ForecastingEngine` predicts this month's total from your daily spending so far. It tries several methods (straight-line pace, recency-weighted pace, and your usual within-month spending curve), back-tests each on your previous months, and uses whichever was most accurate for you. The range comes from how much your daily spending varies.

## Architecture

```
lib/
  core/
    database/       AppDatabase: one SQLite file, versioned migrations (schema v3)
    design/         tokens, theme, and shared components (cards, charts, money text)
    settings/       per-device preferences (Riverpod StateNotifier)
    providers.dart  read models for every screen, refreshed by bumpData()
  features/
    ingestion/      SMS parsers, IngestionPipeline (shared by live SMS, background
                    isolate and inbox import)
    ai_agent/       AiClient (Groq, OpenAI or Gemini by API key, with fallback), FinanceAgent tools
    forecasting/    month-end forecast and anomaly detection
    accounts/ loans/ budgets/
    sync/           Firestore writer, viewer mirror and household grants
    home/ activity/ insights/ settings/ shell/
```

State is managed with Riverpod. Every write goes through a repository, and then `ref.bumpData()` refreshes the providers that read it. Viewer devices mirror Firestore into the same local database, so every screen works the same on both.

## Setup

1. Install Flutter 3.27 (Dart 3.6) and run `flutter pub get`.
2. Configure Firebase for Android (`flutterfire configure`). `lib/firebase_options.dart` is generated.
3. Deploy the security rules and indexes:
   ```bash
   firebase deploy --only firestore:rules,firestore:indexes
   ```
4. For AI features, copy `.env.example` to `.env` and set `GROQ_API_KEY` (free and fast, from console.groq.com). `OPENAI_API_KEY` and `GEMINI_API_KEY` also work and are used as fallbacks if the first provider is slow. Everything else works without a key. The key is bundled into the APK, which is fine for a personal build but not for a public release; a public release should call the AI from a server instead.
5. `flutter run` on an Android phone. SMS reading is Android only.

To share a build without the Play Store: `flutter build apk --release` and install the APK directly.

## Development

```bash
flutter analyze
flutter test
```

Tests cover the SMS parsers, the ingestion pipeline, database migrations, forecasting, category rules, the AI client (with a mocked server), and a render of every main screen in light and dark. CI runs both on every push.

## Privacy

Financial data stays in a local SQLite database. A copy syncs to your own Firestore space for your other devices and anyone you add to your household. AI features send totals only (per category or month), never raw messages or account numbers, to the AI provider whose key you set (Groq, OpenAI or Google).
