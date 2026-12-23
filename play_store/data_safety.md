# Data safety answers (Play Console → App content → Data safety)

Based on what the code really does: Firebase Authentication and Cloud
Firestore. No analytics, crash reporting, ads or other tracking libraries.

## Overview
| Question | Answer |
|---|---|
| Does your app collect or share any of the required user data types? | **Yes** |
| Is all of the user data collected by your app encrypted in transit? | **Yes** |
| Which methods of account creation does your app support? | **OAuth** (Google) |
| Delete account URL | https://udhaar-khata-22658.web.app/delete-account.html |
| Can users request that some or all of their data is deleted, without deleting their account? | **Yes**, same URL |

## Data types: tick these
All: **Collected = yes, Shared = no, Processed ephemerally = no.**
(Google Firebase only stores the data for us as a service provider: Google
does not count that as "sharing". Messages the user sends through WhatsApp or
SMS are started by the user: also not "sharing".)

| Category → type | What it is | Required or optional | Purposes |
|---|---|---|---|
| Personal info → Name | Google name, owner name, customers' names | Required | App functionality, Account management |
| Personal info → Email address | Google account | Required | App functionality, Account management |
| Personal info → User IDs | Firebase user ID | Required | App functionality, Account management |
| Personal info → Phone number | Shop phone, customers' phones | Optional | App functionality |
| Personal info → Address | Customers' addresses, shop city | Optional | App functionality |
| Financial info → Other financial info | Udhaar, payments, balances, promises | Optional | App functionality |
| Photos and videos → Photos | Only if the user picks a shop logo | Optional | App functionality |
| App activity → Other user-generated content | Notes, items, tags | Optional | App functionality |

New users must sign in, so name, email and user ID are "Required". The rest is
what the shopkeeper chooses to write in the khata.

## Do NOT tick
Location, contacts (the app never reads the phone's contacts), messages, audio,
files, calendar, health, web history, device or advertising ID, crash logs,
diagnostics, purchase history, credit score or payment info.

## Other declarations in "App content"
| Form | Answer |
|---|---|
| Ads | **No**, the app has no ads |
| Advertising ID | **No** |
| Government app | No |
| Financial features | **My app doesn't provide any financial features** (it is a record book: no loans, transfers or payments). If a reviewer disagrees, choose "Other" and use the last line of the full description. |
| Health | None |
| News | No |
| Target age | **18 and over** |
| Exact alarms | The app uses SCHEDULE_EXACT_ALARM (the user switches it on), not USE_EXACT_ALARM: normally no form is needed. If asked: "reminders at a time the user chose for a customer's promise". |
