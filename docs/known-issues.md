# Known Issues & MVP Limitations

1. **Simulated External Dependencies (Demo Mode):**
   - Phone OTP uses Firebase Auth Emulator (no real SMS billing/delivery).
   - FCM push notifications are written to the canonical in-app `notifications/{uid}/items` inbox and `outbox` collection; live APNs/FCM push transport requires a configured staging/production Firebase project.
   - Evidence malware scanning in `finalizeEvidence` marks uploads `VERIFIED` in emulator mode; production requires a Cloud Storage malware-scanning pipeline and EXIF stripping on public derivatives.
2. **Untested Targets / Release Gates:**
   - Physical Android and physical iOS devices were not tested in this environment (verified on Android debug APK build, iOS 27.3 Simulator launch, and Firebase Emulator Suite).
   - Production Firebase options exist. Signed release builds, live App Check, real SMS delivery and native project configuration still require verification.
   - Production evidence stays pending until an external scanner approves it. The mobile submission flow currently requires a retry if scanning is incomplete.
   - Donation expiry removes public availability and blocks handover. Outstanding reservations and charity capacity remain committed until canceled.
   - The map uses public OpenStreetMap tiles. Review provider usage limits and select a production tile service before scaling.
3. **Scope Boundaries:**
   - Cash on pickup only (no online payment gateway, commissions, or delivery fleet).
   - Public launch requires Islamabad (ICT) & Punjab Food Authority regulatory review and qualified food-safety sign-off on `policies/{versionId}`.
