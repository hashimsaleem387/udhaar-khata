# Manual test checklist

Tick each box by hand on a real Android phone. Each step says what to do
and, after the arrow, what should happen.

> **Your shop phone has real data.** Do the steps marked ⚠️ (restore,
> delete, write-off, archive) on a spare phone or on the web version
> (`flutter run -d chrome`), or only on a test customer you add for this.
> Make a backup first (section 10).

**Before you start:** add two test customers, "Test Ali" with a phone number
and "Test Bilal" without one.

---

## 1. Navigation and Home
- [ ] Open the app → the bottom bar shows Home · Customers · Reminders · Analytics · Settings.
- [ ] Home → "Total Udhaar Outstanding" shows `Rs ••••••`. Tap the eye → the amount shows, then hides again after about 10 seconds.
- [ ] Send the app to the background and come back → amounts are hidden again.
- [ ] Tap "Customers on Udhaar" → the Customers tab opens on "Has dues".
- [ ] Type part of a name in Home search → the list filters while you type.
- [ ] Use the sort button → it switches between highest balance and A to Z.
- [ ] With no customers at all (fresh install or web) → the button says "Add customer". With customers → it says "Quick add".

## 2. Customers
- [ ] Customers tab → + → save with no name → you see an error and nothing is saved.
- [ ] Add a customer with phone `03001234567` → it is shown as `0300-1234567`.
- [ ] Type a wrong phone (e.g. `12345`) → you see an error.
- [ ] Add a customer with the same name or phone as one that exists → a "already exists" warning appears.
- [ ] Search by phone as `0300…`, `92300…` and `+92300…` → the same customer is found each time.
- [ ] Tap each filter chip (All, Has dues, Overdue, Promise today, Broken promise, Cleared, High risk, Archived) → the full label is visible (not cut off) and the list changes.
- [ ] Swipe a customer right → the phone's dialer opens (no call is made).
- [ ] Swipe left → choose WhatsApp or SMS → the app opens with the message typed in; you press Send yourself.
- [ ] ⚠️ Archive "Test Bilal" (⋮ → Archive) → it asks first, Bilal disappears from All, shows under Archived, and can be restored.

## 3. Udhaar and payments
- [ ] Open Test Ali → **Udhaar Diya** → Rs 1,000 → Save → a short vibration, the balance becomes Rs 1,000 and a due date appears.
- [ ] **Payment Mili** → Rs 300 → the balance becomes Rs 700 and the timeline shows the balance after each entry.
- [ ] Pay Rs 1,000 more → the balance shows an **advance** in green.
- [ ] Tap an entry → Edit → changing it asks for a reason; the change shows "edited".
- [ ] ⚠️ Tap an entry → Delete → it asks for a reason, disappears, and **Undo** brings it back.
- [ ] Customer header shows status, trust badge ("New customer: not enough history yet" for a new one), "Due since N days", and Call · WhatsApp · SMS · Reminders · Settings.

## 4. Quick add
- [ ] Home → **Quick add** → the customer you used last is at the top.
- [ ] Search a name → pick it → the amount pad opens.
- [ ] Tap **Rs 500** → the amount shows Rs 500. Type `00` and ⌫ → the number changes correctly. A leading `0` is ignored.
- [ ] Tap **Udhaar Diya** → a vibration and a message with **Undo**. Tap Undo → the entry is gone and the balance is back.
- [ ] Quick add a **Payment Mili** → the balance goes down.
- [ ] Give udhaar to a customer over their credit limit → the warning appears with Save anyway / Cancel.

## 5. Settle as bad debt ⚠️ (test customer only)
- [ ] A customer with nothing owed → ⋮ shows only Archive.
- [ ] Test Ali owing money → ⋮ → **Settle as bad debt** → Whole balance → Write off without a reason → "Please write a short reason" appears.
- [ ] Enter a reason → Write off → the balance is Rs 0, and the entry is grey, saying "Bad debt: <reason>". Undo works.
- [ ] Do it again with **Only part of it** and an amount above the balance → an error, nothing saved.
- [ ] Analytics → "Written off" shows the amount.

## 6. Promises ("Customer kab dega?")
- [ ] On a khata, tap "Customer kab dega? Add a promise" → pick **Aaj shaam** → the next promise shows in the header.
- [ ] Set a promise 2 minutes from now → a notification arrives with Send WhatsApp · Send SMS · Mark paid · Snooze 1 day. Try each button.
- [ ] Let a promise pass with no payment, then reopen the app → it shows as broken and the customer gets a purple dot.
- [ ] Give more udhaar to that customer → the broken-promise warning appears.

## 7. Customer settings and privacy
- [ ] Khata → Settings → change days to pay to 15 → the next udhaar gets a due date 15 days ahead.
- [ ] Set a monthly pay day → the next udhaar is due on that day.
- [ ] Turn reminders off for a customer → they no longer show in Due today.
- [ ] Reminders → Due settings for many → change several customers at once → open one to check.
- [ ] Settings → Privacy & security → turn on fingerprint/PIN for amounts → tapping an eye asks for it.
- [ ] Turn on App lock → close and reopen the app → it asks for fingerprint/PIN.
- [ ] Turn on Block screenshots → try a screenshot → it is blocked; the recent-apps preview is blank.

## 8. Reminders Center
- [ ] Reminders → **Due today** lists customers due or overdue today, with the total expected.
- [ ] Around 10:00 the daily notification "Aaj N customers ko remind karna hai" arrives (if any are due).
- [ ] **New reminder** → pick a customer → Send now → WhatsApp/SMS opens with the message. Plan one for later → a notification arrives at that time.
- [ ] **Bulk reminders** → pick "Overdue" → untick one person → Start → after sending in WhatsApp and coming back, the next person opens. Pause halfway → it can be resumed from History.
- [ ] **Templates** → edit a message with `{name}` and `{amount}` → the live preview fills them in. Messages are polite, with no threats.
- [ ] **History** → every reminder shows date, channel, message and status. The same list shows from a khata's Reminders button.
- [ ] Reminder rules → change quiet hours / weekly limit / disappearing days → saved after leaving and returning.
- [ ] Reminder rules → turn on "Send a receipt after every entry" → after a new entry WhatsApp/SMS opens with a short receipt.

## 9. Analytics
- [ ] Analytics → each date range chip (This month, Last month, 3 months, 6 months, Custom) changes the numbers; the chip labels are not cut off.
- [ ] All numbers are hidden until you tap the eye.
- [ ] "How old is the udhaar" → tap an age group → those customers are listed.
- [ ] The 6-month chart shows given (red) and collected (blue) bars.
- [ ] With 5 or fewer customers owing there is **no** "Top 5 customers hold…" warning. With 6 or more, it shows when the top 5 hold more than half.
- [ ] "What to do today" lists → **Remind all in this list** opens Bulk reminders with those people.
- [ ] Insights show at most 5 short lines.
- [ ] A customer with 3+ udhaar entries gets a trust tier A–E; tap the badge → the reasons are listed.
- [ ] Customer analytics → **suggested credit limit** → Accept → it becomes the customer's limit.
- [ ] Export PDF and CSV → the share sheet opens; open the files: numbers match the screen, and the CSV opens in Excel/Sheets.
- [ ] Khata → PDF button → the statement PDF opens with every entry and the balance. Urdu names appear as `?` (the PDF font has no Urdu letters).

## 10. Backup and restore
- [ ] Settings → **Backup & restore** → **Back up now** → (fingerprint if on) → share sheet → save to Google Drive or send to yourself. "Last backup" now shows today.
- [ ] Home no longer shows the "Back up your khata" card.
- [ ] Change "Remind me to back up" to Never → the Home card never appears.
- [ ] ⚠️ (spare phone or web) Add a test customer, then **Restore from a file** → pick the backup → it shows the backup date and counts → Restore → everything matches the backup; the test customer is gone.
- [ ] Restore a photo or PDF instead → a clear "not a backup file" message, nothing changed.

## 11. Settings, look and feel
- [ ] Shop details (name, phone, payment info) → they appear in reminder messages and PDFs.
- [ ] Every screen with no data shows a friendly empty message, not a blank page.
- [ ] Amounts look like `Rs 12,400` and dates like `17 Dec 2026` everywhere.
- [ ] Turn the phone off Wi-Fi/data and use the app → everything works (it needs no internet).
- [ ] Phone font size set to large → text wraps; no buttons are cut off.
- [ ] Settings → **Look** → Dark → the whole app turns dark at once, and whatever you were typing stays. "Same as phone" follows the phone's dark mode (try it at night or in the phone settings).
- [ ] In dark mode: amounts, red/green buttons, charts and the blurred hidden amounts are all easy to read.
- [ ] Home: the total sits on a teal card and rolls up to its value when you show amounts.
- [ ] Save an udhaar → a big tick pops up and fades; the message has **Undo** → Undo → the entry is gone from the khata.
- [ ] Tap a customer in the list → their round initials glide up into the khata.
- [ ] Type `12.50` (or paste `1,200`) in an amount → it becomes `12` (or `1200`), never `1250`.

## 12. After an app update
- [ ] Install the new version **over** the old one (don't uninstall) → all customers and entries are still there.
