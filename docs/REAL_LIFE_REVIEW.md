# Real-life review (v3, Phase 7)

A check of the app against a real day at Kohasar Mart. Date: 22 Dec 2026.
Everything below is covered by automated tests (`test/real_life_test.dart`,
`test/screen_audit_test.dart`, `test/sync_store_test.dart`) unless it says
"needs a real phone".

## Fixed in this phase

| Problem | What could happen | Fix |
|---|---|---|
| Typing or pasting **"12.50"** in an amount box | Saved as **Rs 1,250**, 100 times too much. Some keyboards (e.g. Samsung) show a "." key. | All amount boxes now drop everything after a dot. Commas and spaces are ignored ("1,25,000" → 125000). |
| Very long number in the **write-off** box | The dialog failed on save, with no message. | Limited to 9 digits like the other boxes. |
| **Bulk reminders** on a small (320 dp) phone | A big amount ran 32 px off the edge of the row. | The amount now shrinks to fit. |

## Checked and OK

- **Rush hour**: 150 entries in a row across 30 customers. Every balance
  is exact to the paisa, and each save is quick.
- **200+ customers**: searching 260 customers takes well under one frame
  per letter typed. Sorting by balance is correct.
- **Big amounts**: Rs 125,000 plus Rs 9,999,999 twenty times add up
  exactly (money is kept as whole paisa, never as decimals).
- **Long, Urdu, emoji names, "&" and "#"**: saved, shown and found by
  search. Every screen is checked on a 360 dp phone (text 1×, 1.3×, 2×,
  light and dark) and a 320 dp phone (text 1× and 1.3×), with amounts
  hidden and shown. Nothing overflows.
- **Bad input**: empty or zero amount, letters, minus signs, wrong phone
  numbers, decimals and pasted text are all handled.
- **WhatsApp / SMS**: messages with items, "&", "#", "?" and Urdu arrive
  exactly as written. A bad phone number opens nothing.
- **PDF**: a 400-entry statement makes a proper many-page PDF.
- **Offline for hours**: every change is saved on the phone first and
  waits in a queue. The cloud copy on the phone has no size limit, so
  nothing is lost before the internet comes back.
- **Both phones at once**: entries from both phones are kept (an edit
  makes a new version; nothing overwrites the other phone's work).

## Open points (your decision)

1. **Urdu names in the PDF show as "????"**. The app shows them fine,
   but the built-in PDF font has only English letters. Fix: bundle an
   Urdu font (about 1–5 MB more in the app). Not done without asking.
2. **Same new customer added on both phones while offline** gives two
   khatas with the same name. Each one is correct, but the money is
   split. The form warns about a duplicate name only on the same phone.
   A "merge two customers" option would fix this. That is a bigger
   feature, so it needs your OK.
3. **Needs a real phone**: dark mode at night, the save tick and the
   flying avatar, real WhatsApp sending, and sync between the two real
   phones (after the Firebase steps). See `MANUAL_TEST_CHECKLIST.md`.
   Don't install on the shop phone until you have tried it on a spare
   phone or the emulator.
