# Hisab App v2 (Flutter, Offline)

Mohon er jonno banano. Internet charai chole, sob data phone ei thake.

## Ki ki ase

- **Dashboard:** Total balance, income, cost, ar **bKash / Cash balance alada** kore dekha jay. Samne kon project delivery dite hobe setao dekha jay.
- **Hisab:** Earning ar Costing er sob hisab. Income/Cost add, category, note, bKash/Cash/Nagad/Bank, date. Delete korte item long-press.
- **Project Orders:** Project er naam, customer, full price, advance, **due auto hisab**, delivery date. Prottek project e equipment/khoroch add kora jay (ki kinso + price), **total cost** ar **profit (price - cost)** auto dekha jay.
- **Daily notification:** Delivery er age protidin sokal 9 tay phone e notification asbe — "Delivery dite X din baki". Delivered mark korle notification bondho hoye jabe.
- **Side drawer:** Bame menu theke Dashboard / Hisab / Project Orders. Hibijibi nai, clean UI.

## APK banano (PC te)

1. Flutter SDK install thakte hobe: https://docs.flutter.dev/get-started/install
2. Ei folder e giye prothome Android project structure banaw (ekbar e lagbe):
   ```
   flutter create .
   ```
   (lib/main.dart ar pubspec.yaml thakbe, sudhu android/ folder toiri hobe)
3. Package gula namaw:
   ```
   flutter pub get
   ```
4. Phone USB diye connect kore test:
   ```
   flutter run
   ```
5. APK banaw:
   ```
   flutter build apk --release
   ```
   APK paba: `build/app/outputs/flutter-apk/app-release.apk`
   Oita phone e pathiye install koro.

## Notification er jonno joruri

- App prothombar khulle **notification permission** chaibe — Allow dio. Na dile daily reminder asbe na.
- Android 13+ e permission na dile notification dekhabe na. Settings > Apps > Hisab App > Notifications thekeo on kora jay.
- Kisu phone e (Xiaomi/Redmi) battery saver app bondho kore dey, notification miss hote pare. Settings > Apps > Hisab App > Battery > **Unrestricted** kore dio, ar Autostart on rakho.
- Notification protidin sokal 9 tay asbe. App majhe majhe khulle din er hisab refresh hoye jay.

## Note

- Data shared_preferences e JSON hishebe phone ei save thake. App uninstall korle data muche jabe, tai majhe majhe hisab er screenshot/backup rekho.
- v1 (web app) er data eikhane auto asbe na, notun kore entry dite hobe.
