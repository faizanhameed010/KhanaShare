# Deployment & Launch Checklist

> **Important:** Never deploy to a paid or production Firebase project without explicit owner approval, billing budgets, and regulatory/food-safety sign-off (§01, §21, §22).

## 1. Firebase Project & Billing (Staging / Production)
- [ ] Create owner-approved Firebase project (`khanashare-staging` / `khanashare-prod`) on Blaze plan with billing budgets & alerts configured.
- [ ] Run `flutterfire configure` in `apps/mobile` to generate real `firebase_options.dart` (required when `APP_ENV=prod`, as `bootstrapFirebase()` fails loudly without it).
- [ ] Enable Firebase Phone Authentication, configure Pakistan (`+92`) SMS region allowlist and quotas.
- [ ] Configure Secret Manager for `PICKUP_TOKEN_SECRET` (minimum 32-byte random secret).
- [ ] Enable Firebase App Check: Play Integrity (Android) and App Attest / DeviceCheck (iOS).
- [ ] Deploy indexes, rules, and functions **only after** all tests pass:
  ```bash
  firebase deploy --project <approved-project> --only firestore:indexes,firestore:rules,storage,functions
  ```

## 2. Android Signing & Release Build
- Set real `applicationId` (currently `pk.khanashare.app` in `apps/mobile/android/app/build.gradle.kts`).
- Configure release keystore (`android/key.properties` — gitignored) and register SHA-1 / SHA-256 fingerprints in Firebase Console for Phone Auth & Play Integrity.
- Build release APK/AAB with `APP_ENV=prod`:
  ```bash
  flutter build appbundle --release --dart-define=APP_ENV=prod
  ```

## 3. iOS Signing & APNs Setup
- Set real Bundle Identifier (currently `pk.khanashare.khanaShare` in Xcode `Runner` target).
- Configure Apple Developer Team signing, Push Notifications capability, and upload APNs Auth Key (`.p8`) to Firebase Console → Cloud Messaging.
- Place real `GoogleService-Info.plist` via `flutterfire configure`.

## 4. Non-Technical Launch Gates (Mandatory Before Public Use)
- [ ] Food-safety policy parameters (`policies/{versionId}`) reviewed and approved by qualified food-safety advisor.
- [ ] Local regulatory compliance verified separately for Islamabad (ICT) and Rawalpindi (Punjab Food Authority).
- [ ] Partner agreements, privacy notice, and incident escalation SOPs finalized.
- [ ] Independent security review & penetration test passed.
