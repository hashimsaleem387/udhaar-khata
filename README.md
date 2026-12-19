# Udhaar Khata

A simple offline app for shopkeepers to track customer **udhaar** (credit).
Built with Flutter for daily use at **Kohasar Mart**.

All data is saved on the phone itself: no internet or account needed.

## Features

**Navigation**
- Bottom bar: Home · Customers · Reminders · Analytics · Settings

**Customers Directory**
- Search by name (Urdu too) or phone in any style (`0300`, `92300`), filter chips (All, Has dues, Overdue, Promise today, Broken promise, Cleared, High risk, Archived) and 5 sort orders (including trust score, lowest first)
- Each row: initials, phone, last entry, status badge, trust tier (A–E) and the balance behind its eye
- Swipe right to call, swipe left for a WhatsApp or SMS reminder (opens your apps; the app itself never calls or texts)
- Archived customers can be opened and restored

**Customers**
- Add, edit and archive customers (name required, phone optional)
- Per-customer settings: days to pay, monthly pay day, credit limit, reminders on/off, message language, WhatsApp or SMS
- Change days to pay, monthly day or reminders for many customers at once (Reminders → Due settings for many)
- Pakistani mobile numbers checked, saved as `+923001234567` and shown as `0300-1234567`
- Warning when a customer with the same name or phone number already exists
- Archiving a customer asks first, hides them and keeps their whole khata

**Udhaar and payments**
- Two big buttons on each khata: **Udhaar Diya** and **Payment Mili** (amount, date and an optional note)
- **Quick add** (button on Home): pick a customer (most recent first) → tap Rs 100 / 500 / 1,000 or type on the big number pad → Udhaar or Payment. Undo right after
- Part payments are normal payments; **Settle as bad debt** (⋮ on the khata) writes off the whole balance or part of it with a reason. It stays in the khata (grey) and counts as a loss in Analytics
- A small vibration when an entry is saved
- Customer screen header: status, trust badge (tap for the reasons), balance, "Due since N days", next promise, "Last reminded", over-limit warning, and Call · WhatsApp · SMS · Reminders · Settings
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

**Promises ("Customer kab dega?")**
- Quick chips (Aaj shaam, Kal, 3 din, 1 hafta, Mahine ke aakhir) or any date and time
- A notification at that time with Send WhatsApp · Send SMS · Mark paid · Snooze 1 day
- Promises become kept / partly kept / broken by themselves (on payment, on app open, and daily in the background)
- A warning before giving more udhaar to someone who broke promises or is over their limit (Save anyway / Cancel)

**Reminders Center** (Reminders tab)
- The app never sends anything by itself: every reminder opens WhatsApp or SMS with the message ready, and you press Send
- Automatic rules: 1 day before the due date, on the due date, then every 3 days when overdue, getting firmer (friendly → firm → final). Respects quiet hours (21:00–09:00), at most 2 reminders per customer a week, and each customer's on/off
- **Due today** list, plus a daily notification at 10:00: *"Aaj 8 customers ko remind karna hai · Rs 34,500 expected"*
- **Bulk reminders**: pick a list (all with dues, overdue, by age, above an amount, broken promise, high risk), untick anyone, check each message, then send one by one; coming back from WhatsApp moves to the next person. Paused runs can be resumed from History
- **New reminder**: write to one customer, send now or plan a time
- **Templates**: edit the messages (Roman Urdu, English, Urdu) with `{name} {amount} {due_date} {days_overdue} {shop_name} {shop_phone} {payment_info} {last_payment_date}` and a live preview
- **History**: every reminder with date, channel, message and status, per customer too
- Optional receipt after each entry: *"Rs 1,200 udhaar add hua · New balance Rs 5,600"*
- All sending goes through one `ReminderSender` interface, so automatic WhatsApp/SMS can be added later without changing the screens

**Analytics** (Analytics tab)
- Date range: This month · Last month · 3 months · 6 months · Custom; all numbers hide behind one eye
- Overview: total outstanding, overdue, at risk, given vs collected, collection rate, days to get paid back, written off, expected money in 7 / 30 days (promises × how often they are kept), and a warning when the top 5 customers hold over half the udhaar (only when more than 5 owe)
- How old the udhaar is (0–7, 8–30, 31–60, 61–90, 90+ days) and a 6-month given vs collected chart; tap an age group to see those customers
- What to do today: promises due, past due date, broken promises, paid nothing this month, owes from earlier months, disappearing customers (no visit in 15+ days, changeable), over the limit. Each list has **Remind all in this list**
- Insights in plain words, e.g. *"1 customer crossed 30 days this week (Rs 1,000)."* (at most 5, biggest money first)
- **Trust score** (0–100, tiers A–E) and **loyalty score**, simple rules with the reasons shown; customers with fewer than 3 udhaar entries are "New"
- Customer groups: Champions · Watch closely · Occasional good · Problem
- Per customer: every payment number, the scores with reasons, and a **suggested credit limit** you can accept or edit
- Tier D/E also shows in the warning before giving more udhaar, and counts as "High risk"
- Export the report as PDF, the summary and customer list as CSV; share a customer's **statement as PDF** from their khata (fingerprint/PIN first if that setting is on). Made on the phone, nothing uploaded

**Backup & restore** (Settings)
- **Back up now** makes one file with everything (customers, entries, promises, reminders, templates, settings, log) to save to Google Drive or send to yourself
- **Restore from a file** checks the file first (right app, not from a newer version, no broken links), shows what is in it, then replaces everything. A copy of the old data is kept on the phone, and if anything fails nothing is changed
- A note on Home when the last backup is older than 7 days (14, 30 or never: your choice)

**Polish**
- Amounts shown as `Rs 12,400`, dates as `17 Dec 2026`
- Friendly empty screens and confirm-before-delete everywhere

## More docs

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): which file does what, and how an entry flows to balance, scores, reminders and analytics
- [docs/MANUAL_TEST_CHECKLIST.md](docs/MANUAL_TEST_CHECKLIST.md): step-by-step checks for every feature on a real phone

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

### Release builds

```bash
flutter build apk --release   # build\app\outputs\flutter-apk\app-release.apk
flutter build web --release   # build\web (serve it from any web host)
```

- The APK holds three phone types (arm64, arm32, x86), so it is about 63 MB; a phone only uses its own part. `flutter build apk --split-per-abi` makes three smaller files.
- **Signing:** the release APK is signed with the debug key for now (`android/app/build.gradle.kts`). Android only installs an update over the old app when both are signed with the same key. If you switch to your own release key later, the phone will refuse the update, and uninstalling deletes all data. So **make a backup (Settings → Backup & restore) first**, install, then restore it.

## Packages

| Package | Why |
|---|---|
| `sqflite` | Offline database on the phone |
| `sqflite_common_ffi_web` | The same database in the browser (web build) |
| `path` | Builds the database file path |
| `intl` | Number formatting (`Rs 12,400`) |
| `local_auth` | Fingerprint / phone PIN for app lock and showing amounts |
| `url_launcher` | Opens WhatsApp / SMS / the dialer with everything filled in |
| `flutter_local_notifications` | Promise reminders and the daily list, on this phone |
| `timezone`, `flutter_timezone` | Reminders at the right local time (Asia/Karachi) |
| `workmanager` | The daily background check (promises, today's reminders) |
| `google_fonts` | Inter font |
| `pdf` | Makes the statement and report PDFs on the phone |
| `share_plus` | Shares a PDF or CSV (WhatsApp, Gmail, Drive...) |
| `file_picker` | Picks a backup file to restore |
| `sqflite_common_ffi` (tests only) | Real SQLite in tests, to check database upgrades |

## Project structure

```
lib/
  main.dart              App start, theme, first screen
  core/theme/            Colours, spacing, text styles, app theme
  core/utils/            Phone, date, money, search helpers
  models/                Customer, LedgerEntry, PaymentPromise, Reminder, ...
  data/                  Database, tables + upgrades, repositories
  services/              Business logic: balance/FIFO, due dates, promises,
                         reminder rules, templates, ReminderSender,
                         analytics, scores, PDF/CSV export
  screens/               Home, customers, khata, forms, Reminders, Analytics
  widgets/               Reusable pieces (tiles, cards, dialogs, empty states)
test/                    Unit, widget and database tests
```

### Database (version 5)

All money is stored as **integer paisa** (Rs 1 = 100).

- `customers`: details, due-date and reminder settings, archive flag, and
  cached numbers (balance, oldest unpaid udhaar, last activity/payment)
- `ledger_entries`: creditGiven / paymentReceived / writeOff / adjustment,
  amount in paisa, due date, soft delete, edit reason
- `payment_promises`, `reminders`, `reminder_batches`, `reminder_templates`
  (an automatic reminder has a `rule_key`, unique per customer, so it is
  never planned twice)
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
