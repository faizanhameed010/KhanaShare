# Known Issues & MVP Limitations

1. **Simulated External Dependencies (Demo Mode):**
   - Phone OTP uses Firebase Auth Emulator (no real SMS billing/delivery).
   - FCM push notifications are written to the canonical in-app `notifications/{uid}/items` inbox and `outbox` collection; live APNs/FCM push transport requires a configured staging/production Firebase project.
   - Evidence malware scanning in `finalizeEvidence` marks uploads `VERIFIED` in emulator mode; production requires a Cloud Storage malware-scanning pipeline and EXIF stripping on public derivatives.
2. **Untested Targets / Release Gates:**
   - Physical Android and physical iOS devices were not tested in this environment (verified on Android debug APK build, iOS 27.3 Simulator launch, and Firebase Emulator Suite).
   - Release signing (`APP_ENV=prod`) intentionally throws `UnsupportedError` until `flutterfire configure` is run against an owner-approved Firebase project.
3. **Scope Boundaries:**
   - Cash on pickup only (no online payment gateway, commissions, or delivery fleet).
   - Public launch requires Islamabad (ICT) & Punjab Food Authority regulatory review and qualified food-safety sign-off on `policies/{versionId}`.
