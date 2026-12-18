# KhanaShare Test Report & Acceptance Matrix (§19)

**Date:** 18 December 2026  
**Environment:** Local macOS (Flutter `3.50.1`, Dart `3.14.0`, Node `24.24.0`, Firebase Emulator Suite `demo-khanashare`).

## Automated Verification Runs

| Suite | Command | Result |
|---|---|---|
| Secrets audit | `git ls-files \| grep -E "(\.env$\|service-account\|adminsdk\|\.jks$\|\.keystore$)"` | `NO_SECRETS_TRACKED` |
| Dependency audit | `cd functions && npm audit --omit=dev` | `found 0 vulnerabilities` |
| Functions TypeScript | `cd functions && npm run lint` | Passed (0 errors) |
| Functions unit tests | `cd functions && npm test` | **5 files, 10 tests passed** |
| Firestore security rules | `cd functions && npm run test:rules` | **5 files, 11 tests passed** |
| Emulator integration | `cd functions && npm run test:integration` | **6 files, 7 tests passed** |
| Flutter format & analyze | `cd apps/mobile && dart format --output=none --set-exit-if-changed lib test && flutter analyze` | **0 issues** |
| Flutter unit/widget tests | `cd apps/mobile && flutter test` | **8 tests passed** |
| Android debug APK | `cd apps/mobile && flutter build apk --debug --dart-define=APP_ENV=demo` | Built `build/app/outputs/flutter-apk/app-debug.apk` |
| iOS Simulator run | `flutter run -d C94100D5-99C0-4EE1-9A40-431DC5F6EA46 --dart-define=APP_ENV=demo` | Built & connected to emulators on iPhone 18 Pro (iOS 27.3) |

## Acceptance Criteria Matrix (AT-01 .. AT-22)

| ID | Criterion | Evidence | Status |
|---|---|---|---|
| **AT-01** | Same test phone -> same UID & profile; invalid OTP rejected | `phase1.integration.test.ts` (`bootstrapProfile` idempotency), `phone.test.ts` | **PASS** (emulator) |
| **AT-02** | Non-admin denied admin deep link, Firestore writes & callables | `auth_guard_widget_test.dart`, `identity.rules.test.ts`, `phase1.integration.test.ts` | **PASS** |
| **AT-03** | Multi-role apply; only approved context operational; no self-approval | `phase1.integration.test.ts` (`reviewApplication` self-approval & org creation) | **PASS** |
| **AT-04** | Admin suspends org -> active listings paused & blocked | `phase6.integration.test.ts` (`adminModerate` `ORGANIZATION` `SUSPEND`) | **PASS** |
| **AT-05** | Atomic reserve, price snapshot & race for final unit | `phase3.integration.test.ts` (`Promise.allSettled` race) | **PASS** |
| **AT-06** | Idempotent replay returns original order; same key/diff qty rejected | `phase3.integration.test.ts` (`runIdempotent` `CONFLICT`) | **PASS** |
| **AT-07** | Grocery rejects expired/ambiguous date & broken seal; safe batch publishes | `safety.test.ts`, `phase2.integration.test.ts` | **PASS** |
| **AT-08** | Produce rejects spoiled declaration & missing assessment | `safety.test.ts`, `phase2.integration.test.ts` | **PASS** |
| **AT-09** | Seller price edit leaves committed order unchanged; stale checkout prompts `PRICE_CHANGED` | `phase2.integration.test.ts`, `phase3.integration.test.ts` | **PASS** |
| **AT-10** | Buyer cancel releases stock once if safe; quarantined/expired not restocked | `phase3.integration.test.ts`, `phase6.integration.test.ts` | **PASS** |
| **AT-11** | Pickup QR/fallback: wrong seller/code/replay fail; valid pickup records cash once | `pickup.test.ts`, `phase3.integration.test.ts`, `order_qr_widget_test.dart` | **PASS** |
| **AT-12** | Individual wedding donation without org; pending not public; evidence private | `donations.rules.test.ts`, `phase4.integration.test.ts` | **PASS** |
| **AT-13** | Direct donation split (3 individual + 10 coordinator = 13/20, 7 left) | `phase4.integration.test.ts` | **PASS** |
| **AT-14** | Charity 150-portion split (100 + 50, 3rd fails); ineligible charity blocked | `charity.rules.test.ts`, `phase5.integration.test.ts` | **PASS** |
| **AT-15** | Charity capacity enforced; cancel releases once; collected vs distributed reconciled | `phase5.integration.test.ts` | **PASS** |
| **AT-16** | Scheduled event not openable until actual food confirmed | `phase4.integration.test.ts` | **PASS** |
| **AT-17** | Safety recall blocks new reservations, cancels active orders & notifies buyers | `phase6.integration.test.ts` | **PASS** |
| **AT-18** | Direct client writes & cross-tenant reads denied | `identity/catalog/orders/donations/charity.rules.test.ts` | **PASS** |
| **AT-19** | Upload size/MIME rules enforced; private evidence never public | `storage.rules`, `applications.ts` (`prepareUpload` / `finalizeEvidence`) | **PASS** (emulator; prod malware scan pending) |
| **AT-20** | English/Urdu localization & RTL layout | `l10n_rtl_widget_test.dart` | **PASS** (offline/text-scaling manual check recommended on physical device) |
| **AT-21** | Metrics count completed transactions; collected distinct from distributed | `pickup.ts`, `charity.ts` (`metricsDaily`) | **PASS** |
| **AT-22** | Demo seed/reset refuses non-`demo-` projects; `APP_ENV=prod` excludes emulators | `widget_test.dart`, `seed-demo.mjs`, `app_env.dart` | **PASS** |

## Untested / Pending Release Gates
- Physical Android & physical iOS device runs (verified on Android debug APK build + iPhone 18 Pro iOS 27.3 Simulator).
- Live Firebase project (`APP_ENV=prod`) with Play Integrity / App Attest, real SMS OTP, and APNs/FCM push delivery.
