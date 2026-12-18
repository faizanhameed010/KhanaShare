# 7-Step Demonstration Walkthrough (§20)

Start Firebase Emulators (`firebase emulators:start --project demo-khanashare`), run `node scripts/seed-demo.mjs`, and launch `flutter run --dart-define=APP_ENV=demo`.

1. **Consumer Browse & Reserve:** Sign in as Demo Consumer A (`+923001110001`). Browse Home/Explore categories (Prepared, Groceries, Produce), open **Surplus Pastry Box (DEMO)**, inspect safety/allergen details, and reserve 2 boxes (Rs. 700 cash due at pickup).
2. **Seller Fulfillment & Replay Rejection:** Sign in as Demo Bakery (`+923001110003`), switch dashboard to **Demo Bakery (F-10)** → **Orders**, mark ready. Consumer opens **Orders** → **Show Pickup QR & Code**; seller enters fallback code and confirms cash received → `COLLECTED` (`CASH_RECORDED`). Re-entering the code is rejected.
3. **Groceries & Produce Safety:** Sign in as Demo Grocery (`+923001110005`), view/create packaged grocery (with marked `USE_BY` date) and fresh produce (with condition assessment). Expired dates or broken seals are rejected by backend validation.
4. **Individual Wedding Donation (Route A Direct):** Sign in as Demo Individual Host (`+923001110007`), submit a direct donation in **Donate** (no business required). Approve schedule as Demo Admin (`+923001110099`), confirm actual food as Host & open. Consumer reserves zero-cost portions in **Free Food**.
5. **Charity Split Allocation (Route B):** Sign in as Demo Welfare A (`+923001110008`), switch to **Charity Hub**, accept 100 portions of the 150-portion donation, confirm pickup, and record anonymized distribution (no beneficiary PII).
6. **Admin Application Review & Safety Recall:** Sign in as Demo Admin (`+923001110099`) → **Account → Management (Admin)**, approve Demo Applicant's pending bakery application, then open **Safety Reports** tab and quarantine a listing (cancels active orders `CANCELED_SAFETY` and sends `SAFETY_RECALL` notification).
7. **Urdu RTL Localization:** Open **Account → Language** and toggle to **اردو (RTL)** to verify RTL layout and localized labels.
