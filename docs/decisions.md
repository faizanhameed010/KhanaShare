# Architecture decision record

| # | Decision | Rationale |
|---|---|---|
| D-01 | Monorepo `apps/mobile` (Flutter) + `functions` (TS, Cloud Functions 2nd gen) + rules/indexes at root | Mandated by brief §18. |
| D-02 | Local demo runs entirely on Firebase Emulator Suite with project id `demo-khanashare` | `demo-` prefixed projects cannot reach real cloud resources; no billing or credentials needed (§21). |
| D-03 | Phone OTP is the only sign-in method; no passwords stored anywhere | §03 security correction to the original SHA-256 proposal. |
| D-04 | All mutations via callable functions with Zod validation, requestId idempotency receipts and Firestore transactions; clients never write orders/stock/allocations | §15–§17. |
| D-05 | Node 24 LTS for Functions (supported 2nd-gen runtime; firebase JS SDK requires >=24.12) | Cloud Functions supported runtimes are LTS lines. |
| D-06 | State management: flutter_riverpod; routing: go_router; i18n: ARB (en, ur) | Suggested packages in §18. |
| D-07 | Environment chosen by `--dart-define=APP_ENV=demo|prod`; emulator wiring only exists behind `APP_ENV==demo` constant so release prod builds tree-shake it | §18 "emulator endpoints must never be selectable in production". |
| D-08 | Money stored as integer paisa; timestamps as UTC Firestore Timestamps; dayKey in Asia/Karachi | §13 conventions. |
| D-09 | Android application id `pk.khanashare.app`; iOS bundle id `pk.khanashare.app` | Placeholder; owner may change before signing. |
