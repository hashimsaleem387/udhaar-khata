# Udhaar Khata

A simple offline app for shopkeepers to track customer **udhaar** (credit).
Built with Flutter for daily use at **Kohasar Mart**.

All data is saved on the phone itself: no internet or account needed.

## Features

**Customers**
- Add, edit and delete customers (name required, phone optional)
- Pakistani mobile numbers checked and saved in one format: `0300-1234567`
- Warning when a customer with the same name already exists
- Deleting a customer asks first and removes all their records

**Udhaar and payments**
- Record **Udhaar given** and **Payment received** with amount, date and an optional note
- Full history per customer, newest first; long-press an entry to delete it
- Balance is always calculated from the history, never typed in
- Advance payments (customer paid extra) shown separately in green

**Home screen**
- Total udhaar: "You will get Rs X from N customers"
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

Use a phone or emulator: the database (`sqflite`) does not work in the Windows desktop build.

## Packages

| Package | Why |
|---|---|
| `sqflite` | Offline database on the phone |
| `path` | Builds the database file path |
| `url_launcher` | Opens WhatsApp for reminders |
| `google_fonts` | Inter font |

## Project structure

```
lib/
  main.dart              App start, theme, first screen
  core/theme/            Colours, spacing, text styles, app theme
  core/utils/            Phone, date, money, search helpers
  models/                Customer, CustomerTransaction
  services/              DatabaseService (sqflite), WhatsAppService
  screens/               Home, customer detail, customer form, entry form
  widgets/               Reusable pieces (tiles, cards, dialogs, empty states)
test/                    Unit and widget tests
```

### Database

- `customers`: id, name, phone, created_at
- `transactions`: id, customer_id → customers.id (**ON DELETE CASCADE**), type (`gave`/`got`), amount (> 0), date, note

Balance = sum of `gave` − sum of `got`.

## App icon

The current icon is a placeholder (white "Rs" on teal). The big source image is
`assets/icon/app_icon.png`. To use a real icon, replace the five
`android/app/src/main/res/mipmap-*/ic_launcher.png` files (48, 72, 96, 144 and 192 px),
or generate them with the `flutter_launcher_icons` package.
