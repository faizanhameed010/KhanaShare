# KhanaShare

Smart Surplus Food Marketplace & Welfare Distribution Platform for Pakistan (MVP / university showcase with production-style security).

> **Demo disclaimer:** Local demo mode (`APP_ENV=demo`) uses fictional organizations, test phone numbers, and local Firebase Emulators. It is not connected to real food businesses, charities, payment rails, or government/regulatory bodies.

## Repository Structure

```text
khana_share/
  apps/mobile/             # Flutter Android + iOS app (Riverpod, GoRouter, ARB l10n en/ur)
  functions/               # TypeScript Cloud Functions (2nd gen, Node 24, Zod, Vitest)
  firestore.rules          # Deny-by-default Firestore security rules
  firestore.indexes.json   # Composite indexes
  storage.rules            # Bounded upload & private evidence rules
  scripts/                 # env.sh, setup.sh, seed-demo.mjs, bootstrap-admin.mjs
  docs/                    # decisions.md, threat-model.md, deployment.md, demo-guide.md, known-issues.md, test-report.md
```

## Prerequisites & Setup

- Flutter stable (`3.50.1+`), Dart (`3.14+`)
- Android SDK (API 36) + JDK 17 (for Gradle) + JDK 25+ (for Firebase Emulators)
- Node 24 LTS, Firebase CLI, Xcode + CocoaPods (for iOS)

Verify tools and install dependencies:
```bash
./scripts/setup.sh
```

## Running the Local Demo

1. **Start Firebase Emulators** (Terminal 1):
   ```bash
   source scripts/env.sh
   firebase emulators:start --project demo-khanashare --only auth,firestore,functions,storage
   ```
   Emulator UI is at `http://127.0.0.1:4000`.

2. **Seed Demo Data** (Terminal 2):
   ```bash
   source scripts/env.sh
   FIREBASE_PROJECT_ID=demo-khanashare FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 node scripts/seed-demo.mjs
   ```

3. **Run Flutter App in Demo Mode** (Terminal 3):
   ```bash
   cd apps/mobile
   flutter run --dart-define=APP_ENV=demo
   ```

### Demo Test Accounts (Auth Emulator)

In demo mode, tap **Send OTP** and wait for the six-digit field to fill, then tap **Verify & Continue**. If it stays blank, use the code for the current request from the [Auth Emulator](http://127.0.0.1:4000/auth) or emulator terminal. Resending starts a new verification session. Production uses SMS.

| Role | Phone (E.164) | Notes |
|---|---|---|
| Demo Consumer A | `+923001110001` | 1 collected order, 1 reserved order |
| Demo Consumer B | `+923001110002` | Clean consumer account |
| Demo Bakery (F-10) | `+923001110003` | Verified `BAKERY`, 10 pastry boxes |
| Demo Restaurant (G-9) | `+923001110004` | Verified `RESTAURANT`, 12 meal boxes |
| Demo Grocery (F-11) | `+923001110005` | Verified `GROCERY`, yogurt + bananas |
| Demo Hall (G-13) | `+923001110006` | Verified `WEDDING_HALL`, scheduled event |
| Demo Individual Host | `+923001110007` | Direct 20-portion + Charity 150-portion donations |
| Demo Welfare A | `+923001110008` | Verified `CHARITY` (capacity 100/day) |
| Demo Welfare B | `+923001110009` | Verified `CHARITY` (capacity 80/day) |
| Demo Applicant | `+923001110010` | Pending bakery application |
| Demo Admin / Super-admin | `+923001110099` | Active `admin` claim + `adminAccess` |

## Documentation

- [Architecture Decisions](docs/decisions.md)
- [Threat Model](docs/threat-model.md)
- [Deployment & Launch Gates](docs/deployment.md)
- [7-Step Demo Walkthrough](docs/demo-guide.md)
- [Test Report & Acceptance Matrix](docs/test-report.md)
- [Known Issues & Limitations](docs/known-issues.md)
