# KhanaShare — Implementation checklist

Source of truth: `KhanaShare_Master_Development_Brief` (SRS v1.0, 17 Dec 2026). Acceptance IDs refer to §19.

## Phase 0 — Inspect / scaffold
- [x] Inventory machine tooling (no Flutter/Firebase CLI/JDK/Android SDK found initially)
- [x] Install Flutter stable, JDK 17 + 27, Android cmdline-tools + SDK, Node 24 LTS, Firebase CLI, FlutterFire CLI
- [x] Repo skeleton, .gitignore, firebase.json (emulators), deny-all rules placeholders, .env.example
- [x] Flutter app `apps/mobile` (Android + iOS), package id `pk.khanashare.app`
- [x] demo / prod flavors via `--dart-define=APP_ENV`, emulator endpoints compiled out of prod
- [x] Functions TypeScript project (2nd gen, Node 24, Zod, strict TS) + unit test harness
- [x] CI workflow (format, analyze, unit, rules, emulator integration, build)
- [x] `scripts/setup.sh` that fails clearly on missing tools
- [x] `docs/decisions.md` architecture decision record

## Phase 1 — Identity & roles  (AT-01, AT-02, AT-03, AT-18 partial)
- [x] Shared backend protocol: `errors.ts`, `phone.ts`, `idempotency.ts`, `audit.ts`, `auth.ts`
- [x] Auth callables: `bootstrapProfile`, `updateProfile`, `requestDeletion`
- [x] Organization/application callables: `prepareUpload`, `finalizeEvidence`, `submitApplication`, `withdrawApplication`, `reviewApplication` (no self-approval)
- [x] Admin access callable: `setAdminAccess` (claim + `adminAccess/{uid}`)
- [x] Deny-by-default `firestore.rules`, `storage.rules`, and `firestore.indexes.json`
- [x] Emulator-only `scripts/seed-demo.mjs` and `scripts/bootstrap-admin.mjs`
- [x] Flutter phone OTP auth, onboarding, guest mode, router role guards, account/dashboard switcher, org registration & admin review queue
- [x] Unit, rules, integration, and Flutter widget tests passing
## Phase 2 — Catalog & safety  (AT-07, AT-08, AT-09 partial)
- [x] Versioned `policies/{versionId}` + `config/activePolicy` (fail-closed)
- [x] Food safety & conservative date-only cutoff validation (`safety.ts`)
- [x] Catalog callables: `createListing`, `publishListing`, `updateListing`, `pauseListing`, `resumeListing`, `adjustStock`
- [x] Public projections (`publicListings`) + Firestore rules & composite indexes
- [x] Demo seed updated with safety policy & 4 active + 1 expired demo listings
- [x] Flutter Explore, Listing Detail, Business Listings & Create Listing wizard
- [x] Unit, rules, integration, and Flutter tests passing
## Phase 3 — Orders & pickup  (AT-05, AT-06, AT-09, AT-10, AT-11)
- [x] Order callables: `reserveOrder` (atomic, price snapshot, idempotency), `markReady`, `cancelOrder` (safe restock vs withdraw)
- [x] Pickup verification: `issuePickupToken` (CSPRNG + HMAC + fallback code), `confirmPickup` (single-use, cash recorded, metrics)
- [x] In-app notifications (`notifications/{uid}/items`, `outbox`, `markNotificationRead`)
- [x] Firestore rules & indexes for orders, notifications, pickupSecrets, metricsDaily
- [x] Demo seed updated with collected & reserved orders for Consumer A
- [x] Flutter reservation flow, Orders tabs, QR/fallback display, and Seller pickup verification UI
- [x] Unit, rules, integration, and Flutter tests passing
## Phase 4 — Donations  (AT-12, AT-13, AT-16)
- [x] Event & donation callables: `createDonation`, `submitDonation`, `reviewDonation`, `confirmActualFood`, `openDonation`, `cancelDonation`
- [x] Route A direct collection: `setEventSteward`, `reserveDirectClaim` (with `claimGuards`), `reserveCoordinatorBatch`, `cancelDirectClaim`, `recordBatchHandover`
- [x] Firestore rules & indexes for `events`, `donations`, `publicDonations`, `directClaims`, `eventStewards`, `claimGuards`
- [x] Demo seed updated with scheduled hall event + open direct donation
- [x] Flutter `DonateScreen` & `FreeFoodScreen` wired into navigation
- [x] Unit, rules, integration, and Flutter tests passing
## Phase 5 — Charity  (AT-14, AT-15)
- [x] Deterministic charity matching (`matching.ts`) & `charityOffers/{orgId}/items`
- [x] Charity callables: `updateCharityProfile`, `acceptDonation`, `scheduleCollection`, `cancelAllocation`, `confirmCharityPickup`, `recordDistribution`, `getPrivateHandoverDetails`
- [x] Firestore rules & indexes for `charityProfiles`, `charityCapacity`, `charityOffers`, `allocations`
- [x] Demo seed updated with Demo Welfare A/B profiles & 150-portion charity donation
- [x] Flutter `CharityDashboardScreen` wired into organization context
- [x] Unit, rules, integration, and Flutter tests passing
## Phase 6 — Operations & polish  (AT-04, AT-17, AT-19, AT-20, AT-21)
- [x] Moderation & safety recall: `adminModerate` (org suspend/restore, listing quarantine + async order cancel + recall notifications, user suspend)
- [x] Reports & reviews: `submitReport`, `resolveReport`, `submitReview`
- [x] Scheduled expiry & reconciliation job (`jobs/expiry.ts`)
- [x] English & Urdu ARB localization (`l10n.yaml`, `app_en.arb`, `app_ur.arb`) with RTL + language switcher
- [x] In-app `NotificationsScreen` & Admin Safety Reports / Quarantine tab
- [x] Unit, rules, integration, and Flutter RTL tests passing
## Phase 7 — Release candidate  (AT-22, full report, APK)
- [x] `README.md`, `docs/threat-model.md`, `docs/deployment.md`, `docs/demo-guide.md`, `docs/known-issues.md`
- [x] Secrets & dependency audit (`NO_SECRETS_TRACKED`, `0 vulnerabilities`)
- [x] Full backend (unit, rules, integration) & Flutter test suites passing
- [x] Final Android debug APK built (`app-debug.apk`) & `docs/test-report.md` (AT-01..AT-22) completed
