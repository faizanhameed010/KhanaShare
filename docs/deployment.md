# Deployment & Launch Checklist

> **Important:** Never deploy to a paid or production Firebase project without explicit owner approval, billing budgets, and regulatory/food-safety sign-off (§01, §21, §22).

## 1. Firebase Project & Billing (Staging / Production)
- [ ] Create owner-approved Firebase project (`khanashare-staging` / `khanashare-prod`) on Blaze plan with billing budgets & alerts configured.
- [ ] Check the project ID and app IDs in `apps/mobile/lib/firebase_options.dart` against the approved target and native configuration. Run `flutterfire configure` in `apps/mobile` if they differ.
- [ ] Enable Firebase Phone Authentication, configure Pakistan (`+92`) SMS region allowlist and quotas.
- [ ] Configure Secret Manager for `PICKUP_TOKEN_SECRET` (minimum 32-byte random secret).
- [ ] Register Play Integrity and DeviceCheck for production App Check. Verify attestation on signed builds before setting `ENFORCE_APP_CHECK=true` for Functions.
- [ ] Connect a trusted scanner to new pending evidence records. Validate the private object, then set `evidence/{id}.scanStatus` to `VERIFIED` only after a clean result. Test rejection and retry with the submission UI. Recheck any legacy records that bypassed scanning.
- [ ] For existing charity donations, backfill `offerOrgIds` with the original matched organization IDs from `charityOffers/{orgId}/items/{donationId}` before accepting new allocations. Newly matched donations store this list automatically. Reseed disposable demo data to refresh fixtures.
- [ ] Deploy indexes, rules, and functions **only after** all tests pass:
  ```bash
  firebase deploy --project <approved-project> --only firestore:indexes,firestore:rules,storage,functions
  ```

## 2. Android Signing & Release Build
- Set real `applicationId` (currently `pk.khanashare.app` in `apps/mobile/android/app/build.gradle.kts`).
- Use JDK 17 for Gradle. Provide `storeFile` (absolute path or relative to the app module), `storePassword`, `keyAlias` and `keyPassword` in the ignored `apps/mobile/android/key.properties`. Without it the release is unsigned. Register signing fingerprints in Firebase Console for Phone Auth and Play Integrity.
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
