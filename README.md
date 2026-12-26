# Hospital Manager (Flutter)

A self-contained hospital app. **No server to set up**: everything is stored on the phone in a SQLite
database (`hospital.db`, via sqflite) plus a private photos folder.

## Run it
```bash
cd hospital_app
flutter create .          # one time: generates the android/ios folders (keeps lib/ and pubspec.yaml)
flutter pub get
flutter run
```
iOS only: add to `ios/Runner/Info.plist`
```xml
<key>NSCameraUsageDescription</key><string>Take patient and doctor photos</string>
<key>NSPhotoLibraryUsageDescription</key><string>Choose patient and doctor photos</string>
```

## First launch
You create the administrator account yourself (no default password). Leave "Add sample data" on to see the
app filled with demo patients, doctors and medicines.

## What's inside (from your original web app)
| Area | Features |
|---|---|
| Login / roles | Admin, Doctor, Receptionist, Pharmacist, Nurse. Each role only sees and does what it should. Inactive accounts are blocked. |
| Dashboard | Totals, awaiting-checkup count, gender split, blood groups, recent patients |
| Patients | Register / edit / delete, photo (camera or gallery), search + status filter, discharge / re-admit, registration report by date range, duplicate-CNIC check |
| Doctors | Directory, availability (days + hours), fee, photo, active/inactive |
| Checkups | Waiting and completed queues, symptoms, diagnosis, tests, notes, medicines with live stock check |
| Inventory | Items with category/section, low / out-of-stock badges |
| Medicine report | Medicines given, grouped by patient |
| Staff accounts | Create logins, assign roles, activate / deactivate |

Rules carried over: assigning medicines deducts stock and refuses when stock is short; editing a checkup only
moves the difference; deleting a patient returns their medicines to stock; emails and CNICs must be unique.

## Database
Tables: `roles, users, accounts, patients, doctors, categories, sections, items, patientMedicines, meta`.
Unique constraints on CNIC, doctor email and username, a `CHECK` that stock can never go below zero, and
transactions around checkups and patient deletion, so stock changes either fully apply or not at all.
The schema is created on first launch (`lib/core/store.dart`).

## Good to know
* Data lives only on this device. Uninstalling the app deletes it, and different phones don't share data.
  If staff need to share one set of records, that needs a server (the earlier API plan).
* Passwords are stored as salted, iterated hashes, never in plain text.
* I could not run Flutter in my environment, so this has not been compiled. Expect to fix a few small
  things on first run; send me the error text and I'll correct it.
