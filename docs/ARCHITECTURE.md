# How Udhaar Khata works

A plain-English map of the code: which file does what, and how one
"Udhaar Diya" travels through the app.

## The big picture

The app has four layers. Each layer only talks to the one below it.

```
 Screens & widgets   (lib/screens, lib/widgets)      what you see and tap
        │
 Services            (lib/services)                  the thinking: rules, scores, reports
        │
 Repositories        (lib/data)                      read and write the database
        │
 SQLite database     (one file on the phone, IndexedDB on the web)
```

- **Models** (`lib/models`) are plain data classes such as Customer,
  LedgerEntry, PaymentPromise and AppSettings. Every layer uses them.
- **Money is always whole paisa (an `int`)**, never a decimal. Rs 1,250 is
  stored as `125000`. Only `core/utils/money_format.dart` turns it into
  "Rs 1,250" for the screen.
- **Nothing ever leaves the phone by itself.** Reminders open WhatsApp or
  SMS with the message already typed, and you press Send. Backups, PDFs and
  CSVs go out only through the share sheet when you tap a button.

## The data flow: "Udhaar Diya" → balance → scores → reminders → analytics

1. **You save an entry.** `entry_form_screen.dart` (or Quick add in
   `widgets/quick_add_sheet.dart`) first checks `services/credit_warning.dart`
   (over the limit? low trust?). It then calls
   `LedgerRepository.addEntry`.
2. **The entry is saved, with a due date.** `data/ledger_repository.dart`
   writes the row inside one transaction. `services/due_date_calculator.dart`
   picks the due date (the customer's own setting, or the shop default).
   An optional promise ("Customer kab dega?") is saved with it.
3. **The balance is worked out again.** `data/customer_cache.dart` re-adds
   all of that customer's entries with `services/ledger_calculator.dart`
   (oldest udhaar is paid first, "FIFO"). The result is saved on the
   customer row as a cache. The balance is never typed in by hand.
4. **Everyone is told.** `data/data_changes.dart` fires a small "something
   changed" signal. Every open screen that listens reloads itself.
5. **Status and scores.** `services/customer_status.dart` gives the status
   (Clear, Not due yet, Due today, Overdue...).
   `services/customer_metrics.dart` measures each customer (days to pay,
   promises kept...). `services/scoring_service.dart` turns that into a
   trust score (A–E, or "New"), a loyalty score and a segment.
6. **Reminders.** `data/auto_reminder_repository.dart` plans the automatic
   reminders (before due, on the due date, overdue) using
   `services/reminder_rules.dart`. `services/reminder_scheduler.dart` then
   re-plans the phone's notifications whenever data changes. When a
   notification is tapped, `services/notification_router.dart` opens the
   right screen. `services/reminder_sender.dart` is the one way a message is
   sent: it fills the template (`template_renderer.dart`), opens WhatsApp or
   SMS, and logs it. A daily background job (`services/background_tasks.dart`)
   checks for broken promises even when the app is closed.
7. **Analytics.** `data/analytics_repository.dart` reads everything in three
   queries. `services/analytics_service.dart` builds the report on a
   background thread (`compute`): totals, aging, trend, forecast, segments.
   `action_lists.dart` and `insights_service.dart` turn that into "who to
   call" lists and short tips. Bad-debt write-offs count as a loss here.

## Files, folder by folder

### lib/ (top)
- `main.dart`: starts the app. It loads the settings and waits briefly for
  the font, then sets up notifications, the app lock and screen privacy.

### lib/core/
- `theme/`: colours (`app_colors`), spacing, text styles, the app theme,
  and chart colours (checked to be colour-blind safe).
- `utils/`: money formatting, date formatting, Pakistani phone number
  cleanup, and customer search (name or phone).

### lib/models/
Plain data: `customer`, `ledger_entry` (udhaar, payment, write-off),
`payment_promise`, `reminder`, `reminder_template`, `reminder_batch`,
`app_settings`, `activity_log_entry`, `scores` (trust tiers),
`analytics_input`, plus small helpers (`open_credit`, `promise_draft`,
`reminder_item`, `reminder_channel`, `message_language`).

### lib/data/ (the database)
- `schema.dart`: the tables (version 5) and the upgrade steps from older
  versions.
- `app_database.dart`: opens the database file, and saves a copy before a
  restore.
- One repository per table: `customer_`, `ledger_`, `promise_`,
  `reminder_`, `reminder_batch_`, `template_`, `settings_`, and
  `activity_log_repository.dart`.
- `customer_cache.dart`: recomputes the cached balance and status on a
  customer.
- `auto_reminder_repository.dart`: plans the automatic reminders.
- `analytics_repository.dart`: loads everything Analytics needs.
- `backup_repository.dart`: exports every table to JSON and restores it
  safely: all in one go or nothing, with the links checked.
- `data_changes.dart`: the "something changed" signal.
- `default_templates.dart`: the starting reminder messages (polite, no
  threats).

### lib/services/ (the thinking, no screens)
- **Money and dates:** `ledger_calculator` (FIFO), `ledger_timeline`
  (balance after each entry), `due_date_calculator`, `customer_status`,
  `quick_amount` (Quick add keypad), `bad_debt` (write-off rules).
- **Promises:** `promise_evaluator` (kept, broken, moved), `promise_times`.
- **Customers list:** `customer_directory` (filters and sorting),
  `credit_warning`.
- **Scores and analytics:** `customer_metrics`, `scoring_service`,
  `analytics_period`, `analytics_service`, `analytics_loader`,
  `action_lists`, `insights_service`.
- **Reminders:** `reminder_rules`, `reminder_scheduler`, `reminder_sender`,
  `reminder_delivery`, `reminder_messages`, `template_renderer`,
  `whatsapp_service`, `contact_launcher`, `send_queue_controller`,
  `bulk_sources`, `receipt` (short message after an entry).
- **Phone features:** `notification_service`, `notification_router`,
  `background_tasks` (daily job), `auth_service` (fingerprint/PIN),
  `screen_security` (block screenshots), `privacy_controller` (hide amounts,
  confirm before sharing).
- **Files:** `backup_format` (backup file layout and checks), `csv_export`,
  `pdf_export`, `file_share`.
- **Settings:** `settings_controller` holds the current settings for every
  screen.

### lib/screens/
- `app_shell.dart`: the five bottom tabs (Home, Customers, Reminders,
  Analytics, Settings).
- Home: `home_screen` (totals, backup reminder, Quick add), `due_today_screen`.
- Customers: `customers_directory_screen`, `customer_form_screen`,
  `customer_detail_screen` (the khata), `customer_settings_screen`,
  `entry_form_screen`, `promise_form_screen`.
- Reminders: `reminders_screen`, `new_reminder_screen`,
  `bulk_reminder_screen`, `bulk_due_settings_screen`, `send_queue_screen`,
  `reminder_history_screen`, `reminder_rules_screen`, `templates_screen`,
  `template_form_screen`.
- Analytics: `analytics_screen`, `analytics_customers_screen`,
  `customer_analytics_screen`.
- Settings: `settings_screen`, `shop_details_screen`,
  `privacy_settings_screen`, `backup_screen`.

### lib/widgets/
Small reusable pieces: customer tiles and avatars, status and trust badges,
masked amounts (hidden money), the customer picker, the Quick add sheet,
dialogs (confirm, reason, bad debt), the app lock gate, and the analytics
cards in `widgets/analytics/` (aging, trend, overview, insights, action
lists, segments).

## Accounts and shops

- **One file per shop.** `data/khata_registry.dart` remembers which khatas
  are on the phone and which one is open. Every shop has its own database
  file per account; the "phone khata" (`udhaar_khata.db`) is the one that
  is not in any shop. `AppDatabase.instance` always opens the active file.
- **First screen**: `screens/root_gate.dart` shows the open khata, or sign
  in → My shops. A phone that already has a khata can keep using it
  without signing in.
- **Switching** (`ShopSync._switchTo`): closes the screens, stops
  listening, closes the file, opens the other one. `session` goes up, so
  late answers from the cloud for the old khata are ignored.
- **Adding a khata to a shop** (`data/khata_merge.dart`) is used for
  moving the phone khata and for restoring a backup. It matches by uid
  (twice adds nothing), never overwrites newer changes, and compares
  customers, entries and balance before saving: if they differ, nothing
  changes. `services/khata_mover.dart` saves a backup first and afterwards
  reads the shop back from the cloud to compare again. The old file is
  kept.
- **Roles**: owner and staff (stored as `member`). Only the owner edits or
  deletes the shop and lets people in or out. A deleted shop is only
  marked (`deletedAt`) and can be brought back from My shops.
- **Phone number sign-in** is built but off
  (`core/config/app_config.dart`, `PHONE_LOGIN`): SMS costs money.
- **End-to-end test**: `integration_test/shops_test.dart`, run with
  `tool/e2e.sh`: a separate test app and the local Firebase emulators.
- **Web**: Google sign-in opens in a pop-up; `web/offline.js` keeps the
  app's files so it opens without internet.

## Sync between two phones (Firestore)

Both phones keep their own SQLite database, so every screen is fast and
works offline. Firestore is the shared copy in the middle.

```
 this phone's SQLite --triggers--> sync_outbox --SyncStore--> entry_versions
                                                    |
                                   ShopSync (lib/services/sync)
                                                    |  push (saved on the phone,
                                                    v  sent when online)
            Firestore: shops/{shop}/customers, entryVersions, promises
                                                    |  listen
                                                    v
        the other phone's SQLite (written with sync_control.applying = 1)
```

- **Triggers** (`data/sync_tables.dart`, database version 6) notice every
  change from any screen, give new rows a shared `uid`, stamp
  `created_by` / `updated_by` / `updated_at`, and add a line to
  `sync_outbox`.
- **Entries are append-only.** `data/sync_store.dart` turns each change
  into a new row in `entry_versions` (never edited). A delete is a version
  with `is_deleted = 1`. If both phones edit the same entry offline, both
  versions are kept and the later one is what the khata shows. Tap an entry
  to see its history (`widgets/entry_details_sheet.dart`).
- **Balances are never synced**: each phone works them out from the entries.
- **Customers and promises** are plain documents: the newest change
  (`updated_at`) wins. The rules refuse an older edit that arrives late,
  so the cloud always holds the newest one too.
- **Firebase project**: `udhaar-khata-22658` (free Spark plan, no Cloud
  Functions). Config: `lib/firebase_options.dart`,
  `android/app/google-services.json`, `.firebaserc`.
- **Joining**: the owner finds a 6-letter code in Settings → Shop & staff.
  The staff member enters it in My shops, which only *asks* to join; the
  owner taps **Allow**. Only the owner can add or
  remove members.
- **Safe upload**: nothing counts as sent until the cloud confirms it
  (`entry_versions.uploaded`, and `sync_meta.confirmedUpTo` for customers
  and promises). At every start the unconfirmed part is sent again;
  documents have fixed ids, so this never makes duplicates.
- **Who did it**: every customer/promise has `created_by` / `updated_by`
  and every entry version `author_uid`; the rules require these to be
  the signed-in person. Shown as "added by you" / "by Ali".
- **Security**: `firestore.rules`, tested on the emulator in
  `firestore_tests/` (`cd firestore_tests && npm install && npm test`).
  Members only; history is append-only; nothing is ever deleted (customers
  get `deleted: true`); everything else is refused. Deploy with
  `firebase deploy --only firestore:rules,firestore:indexes --project
  udhaar-khata-22658`.

## Safety rules built into the code
- Entries are never really deleted. They are hidden, with a reason, and
  every change is written to the activity log.
- Balances are always recomputed from the history.
- A restore checks the file first, keeps a copy of the old database, and
  changes everything in one transaction (all or nothing).
- No SMS or call-log permissions. The only server is Firebase, and only
  after signing in. Messages are only opened for you to send.

## Tests
`test/` has one file per area (ledger, promises, reminders, scoring,
analytics, exports, backup, quick add...). Database tests run on a real
SQLite file through `sqflite_common_ffi`. Run them all with `flutter test`.
