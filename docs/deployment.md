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

### Environment and account rollout

- Debug builds default to `demo`. Set `APP_ENV` explicitly for release builds. Only `demo` uses emulator OTP autofill, sample documents and the named demo app.
- For staging, supply the staging native Firebase files in an isolated build workspace. Run `flutter run --dart-define=APP_ENV=staging --dart-define=STAGING_PROJECT_ID=khanashare-staging` with the approved staging ID. Startup rejects the production ID and any mismatch with the native project. Use the matching phone callback scheme on iOS. Restore production native files before a production build.
- Deploy updated functions, Firestore rules and indexes together before installing this client. Populate the approved service areas in Firestore. The first bootstrap migrates older profiles using the previous placeholder name. A new profile must save a name and a valid city/area before using protected operations.
- Google and Apple buttons are disabled by default. Configure Firebase providers and matching OAuth client IDs, Android signing fingerprints, iOS Google reversed client ID URL scheme and Apple sign-in capability first. Enable each independently with `--dart-define=ENABLE_GOOGLE_LOGIN=true` or `--dart-define=ENABLE_APPLE_LOGIN=true`. Test signup, phone verification, account linking, collision handling and recovery on signed devices before enabling for users.
- Existing users can link another provider under Account while they still have access. Verify that sign-in through the linked provider returns the original UID. A new social account still needs a verified Pakistani mobile number. There is no manual recovery flow when all linked methods are lost.
- Account deletion requests suspend access immediately. Define and test the operational process for outstanding pickups, organization ownership, data retention and actual removal of Auth and Firestore data before accepting real accounts.
- Review historical application records for legacy `privateNotes`. Move them out of applicant-readable documents before launch. New internal notes are stored in the restricted reviewNotes subcollection.
- Approved charities start disabled. An owner or manager can enable offers and set collection limits under Charity Hub → Collection settings.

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
