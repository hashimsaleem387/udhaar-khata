# Udhaar Khata

A simple offline app for shopkeepers to track customer **udhaar** (credit).
Built with Flutter for daily use at **Kohasar Mart**.

All data is saved on the phone itself: no internet or account needed.

## Features

**Navigation**
- Bottom bar: Home · Customers · Reminders · Analytics · Settings (Reminders and Analytics are coming next)

**Customers Directory**
- Search by name (Urdu too) or phone in any style (`0300`, `92300`), filter chips (All, Has dues, Overdue, Promise today, Broken promise, Cleared, High risk, Archived) and 4 sort orders
- Each row: initials, phone, last entry, status badge and the balance behind its eye
- Swipe right to call, swipe left for a WhatsApp or SMS reminder (opens your apps; the app itself never calls or texts)
- Archived customers can be opened and restored

**Customers**
- Add, edit and archive customers (name required, phone optional)
- Per-customer settings: days to pay, monthly pay day, credit limit, reminders on/off, message language
- Pakistani mobile numbers checked, saved as `+923001234567` and shown as `0300-1234567`
- Warning when a customer with the same name or phone number already exists
- Archiving a customer asks first, hides them and keeps their whole khata

**Udhaar and payments**
- Two big buttons on each khata: **Udhaar Diya** and **Payment Mili** (amount, date and an optional note)
- Customer screen header: status, balance, "Due since N days", next promise, over-limit warning, and Call · WhatsApp · SMS · Settings
- Timeline grouped by day with the balance after every entry; tap an entry to edit it (reason required) or delete it (with Undo)
- Deleted entries are only hidden, and every change is written to an activity log as proof
- Each udhaar gets a due date (customer setting or the shop default of 7 days)
- Balance is always calculated from the history, never typed in, and cached for speed
- Advance payments (customer paid extra) shown separately in green

**Privacy**
- Amounts hidden as `Rs ••••••` until you tap the eye; they hide again after 10 seconds and when the app goes to the background
- One eye per customer, plus Show all / Hide all in the app bar
- Optional: fingerprint/PIN before showing amounts, app lock, and blocking screenshots (Settings → Privacy & security)

**Home screen**
- "Total Udhaar Outstanding" with the overdue part, and "Customers on Udhaar" (overdue count, promises due today)
- A coloured status dot on each customer: green cleared, grey not due yet, amber due soon, red overdue, purple broke a promise
- Tap "Customers on Udhaar" to open the Customers tab on "Has dues"
- Search customers by name while typing
- Sort by highest balance (default) or by name A to Z

**WhatsApp reminder**
- One tap opens WhatsApp with the message ready:
  *"Assalam o Alaikum Zahid Khan, your udhaar balance at Kohasar Mart is Rs 12,400. Shukriya!"*
- Hidden for customers without a phone number

**Polish**
- Amounts shown as `Rs 12,400`, dates as `17 Dec 2026`
- Friendly empty screens and confirm-before-delete everywhere

## Screenshots

> Placeholders: take screenshots on the phone and save them in `docs/screenshots/` with these names.

| Home | Customer detail | Add entry | WhatsApp reminder |
|---|---|---|---|
| ![Home](docs/screenshots/home.png) | ![Customer detail](docs/screenshots/customer_detail.png) | ![Add entry](docs/screenshots/add_entry.png) | ![WhatsApp reminder](docs/screenshots/whatsapp.png) |

## How to run

```bash
flutter pub get
flutter run          # on an Android phone or emulator
flutter test         # run all tests
flutter analyze      # check the code
```

Use a phone, an emulator or Chrome (`flutter run -d chrome`). The Windows desktop build has no database.

On the web, the database runs as SQLite in WebAssembly. The files `web/sqlite3.wasm` and
`web/sqflite_sw.js` come from `dart run sqflite_common_ffi_web:setup`. Run it again after
upgrading `sqflite_common_ffi_web`.

## Packages

| Package | Why |
|---|---|
| `sqflite` | Offline database on the phone |
| `sqflite_common_ffi_web` | The same database in the browser (web build) |
| `path` | Builds the database file path |
| `intl` | Number formatting (`Rs 12,400`) |
| `local_auth` | Fingerprint / phone PIN for app lock and showing amounts |
| `url_launcher` | Opens WhatsApp for reminders |
| `google_fonts` | Inter font |
| `sqflite_common_ffi` (tests only) | Real SQLite in tests, to check database upgrades |

## Project structure

```
lib/
  main.dart              App start, theme, first screen
  core/theme/            Colours, spacing, text styles, app theme
  core/utils/            Phone, date, money, search helpers
  models/                Customer, LedgerEntry, PaymentPromise, Reminder, ...
  data/                  Database, tables + upgrades, repositories
  services/              Business logic: balance/FIFO, due dates, WhatsApp
  screens/               Home, customer detail, customer form, entry form
  widgets/               Reusable pieces (tiles, cards, dialogs, empty states)
test/                    Unit, widget and database tests
```

### Database (version 3)

All money is stored as **integer paisa** (Rs 1 = 100).

- `customers`: details, due-date and reminder settings, archive flag, and
  cached numbers (balance, oldest unpaid udhaar, last activity/payment)
- `ledger_entries`: creditGiven / paymentReceived / writeOff / adjustment,
  amount in paisa, due date, soft delete, edit reason
- `payment_promises`, `reminders`, `reminder_batches`, `reminder_templates`
- `activity_log`: append-only proof of every change
- `app_settings`: key → value

Balance = credit given − payments − write-offs ± adjustments (deleted
entries are ignored). Payments clear the **oldest** udhaar first (FIFO).

When an older database is upgraded, the old file is first copied to
`udhaar_khata_backup_v<old version>.db`. The upgrade runs as a single step and
changes nothing if any part fails.

## App icon

The current icon is a placeholder (white "Rs" on teal). The big source image is
`assets/icon/app_icon.png`. To use a real icon, replace the five
`android/app/src/main/res/mipmap-*/ic_launcher.png` files (48, 72, 96, 144 and 192 px),
or generate them with the `flutter_launcher_icons` package.
