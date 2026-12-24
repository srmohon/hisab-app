# Hisab App v2 (Flutter, Offline)

Built for Mohon. Works without internet — all data stays on the phone.

## Features

- **Dashboard:** Total balance, income, cost, and separate balances for **bKash / Cash / Nagad / Rocket / Dutch Bangla Bank**. Upcoming project deliveries are also shown.
- **Accounts:** All earning and costing records. Add income/cost with category, note, payment method (bKash/Cash/Nagad/Rocket/Dutch Bangla Bank) and date. Long-press an item to delete it.
- **Project Orders:** Project name, customer, full price, advance, **due calculated automatically**, delivery date. Add equipment/expenses to each project (item + price); **total cost** and **profit (price - cost)** are calculated automatically.
- **Daily notification:** Every day at 9 AM before delivery, the phone shows a notification — "X days left for delivery". Marking a project as delivered stops its notification.
- **Side drawer:** Dashboard / Accounts / Project Orders from the left menu. Clean UI, no clutter.

## Build the APK online (GitHub Actions)

1. Create a GitHub repository and upload everything in this folder, including the `.github` folder.
2. GitHub builds the APK automatically. Open the **Actions** tab to watch the build.
3. When it finishes, download **hisab-app-apk** from the run — the APK is inside.

## Build the APK on a PC

1. Install the Flutter SDK: https://docs.flutter.dev/get-started/install
2. In this folder, create the Android project structure (needed once):
