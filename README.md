# RigiFlow

A personal finance app for Kenya, built with Flutter. RigiFlow reads M-PESA and bank SMS on your phone, turns them into a clean ledger, and gives you one place to see, pay and plan your money.

## What it does

**Track**
- Reads M-PESA (send, paybill, till, Pochi, withdrawals, airtime, reversals, Fuliza) and SMS from Equity, KCB, Co-op, NCBA, Stanbic, Absa, I&M, DTB, Family and Standard Chartered.
- Keeps account balances current from the "New balance" line in each message.
- Spots transfers between your own accounts (for example M-PESA to Equity) so they don't count as spending.
- Imports history: M-PESA statement PDFs (password supported), bank CSV exports, or a rescan of the SMS inbox. Everything is de-duplicated.
- Learns your categories: re-categorise one transaction and future ones from that payee follow.
- Logs CDSC share movement SMS so you can apply them to your NSE holdings.

**Pay**
- Saved payees (Paybill, Till, Pochi, phone) and monthly bills with due dates.
- "Pay" copies the details and opens the M-PESA app (or dials `*334#`). You confirm with your PIN in M-PESA; RigiFlow never moves money itself.
- The confirmation SMS is matched back to the payment, so bills mark themselves paid.
- Suggests payees from people and businesses you pay often, and flags monthly patterns as bills.

**Plan**
- Net worth across M-PESA, banks, cash, SACCOs, NSE shares and debts.
- Month forecast with a confidence band, back-tested on your own history.
- Budgets with a pace marker, suggested limits from your 3-month average, and a daily allowance.
- Savings goals, Fuliza and loan tracking (including how much Fuliza fees have cost you).
- Ask RigiFlow: a chat assistant that answers from your own data through tool calls, and an AI summary of your week or month. Only totals are sent to Gemini.

**Share and protect**
- Household view: your main phone syncs to your private Firestore space; a second device or a family member you add can view it read-only.
- App lock with fingerprint, face or PIN, hide-amounts mode, CSV export, and delete local or cloud data at any time.
- Dark-first design system with a full light theme.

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
                    isolate, inbox import, statements and manual entry)
    pay/            payees, bills, payment intents and the matcher
    accounts/ loans/ budgets/ goals/ portfolio/
    statements/     M-PESA PDF and bank CSV import
    sync/           Firestore writer, viewer mirror and household grants
    home/ activity/ wealth/ insights/ settings/ shell/
```

State is managed with Riverpod. Every write goes through a repository, and then `ref.bumpData()` refreshes the providers that read it. Viewer devices mirror Firestore into the same local database, so every screen works the same on both.

## Setup

1. Install Flutter 3.27 (Dart 3.6) and run `flutter pub get`.
2. Configure Firebase for Android (`flutterfire configure`). `lib/firebase_options.dart` is generated.
3. Deploy the security rules and indexes:
   ```bash
   firebase deploy --only firestore:rules,firestore:indexes
   ```
4. Turn on AI: Firebase console → AI Logic → Get started → Gemini Developer API.
5. App Check is enforced for AI Logic. Play Integrity only trusts apps installed from Google Play, so sideloaded builds use the debug provider:
   - run `adb logcat | grep -i "debug secret"` while opening the app, copy the code,
   - Firebase console → App Check → Apps → `com.rurigi.rigiflow` → Manage debug tokens → Add.
   In the app, Settings → Check AI connection shows which step fails. Once on Play, build with `--dart-define=PLAY_INTEGRITY=true` and add the release SHA-256 in Firebase.
6. Optional: copy `.env.example` to `.env` and add `RAPIDAPI_KEY` for live NSE prices. The app runs without it.
7. `flutter run` on an Android phone. SMS reading is Android only.

To share a build without the Play Store: `flutter build apk --release` and install the APK directly.

## Development

```bash
flutter analyze
flutter test
```

Tests cover the SMS parsers, the ingestion pipeline, database migrations, payment matching, statement import, forecasting, category rules, and a smoke render of every main screen in light and dark. CI runs both on every push.

## Privacy

Financial data stays in a local SQLite database. A copy syncs to your own Firestore space for your other devices and anyone you add to your household. AI features receive category totals only, never raw messages or account numbers.
