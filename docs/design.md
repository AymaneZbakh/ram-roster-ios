# Roster for iPhone: design

Approved by Aymane on 2026-12-29: "the mix" (pictures: mix-main.png, mix-ideas.png) plus all eight ideas (ideas.png).

## What it is for

Open the app and see the roster: beautiful, simple, readable with no signal. The roster is the main thing. The calendar is a side option.

## What was asked

- Enter the RAM login once, as in Ma Paie. The app then fetches the roster by itself. No passphrase.
- The mix: boarding pass for the next duty, month day by day under it, red duty page, calendar grid.
- All eight ideas: widget, live countdown, wake-up planner, airport weather, hours and limits, what changed, flying with, message to family.
- The smooth scroll fade of Ma Paie and B737 W&B.
- A notification when the roster changes, as soon as possible after it changes in Jeppesen CrewAccess. Not hours later like the GitHub sync.
- An optional calendar link for family.
- Haptics, in the style of B737 W&B: light taps for months, days, tabs, switches and steppers; success, failure and roster change each feel different. Automatic looks stay silent unless they find a change.

## How fast a change is noticed

CrewAccess offers no message to apps when a roster changes, so the app has to look. Push from a server would need a server holding the RAM password, and a paid Apple account. Neither is assumed.

| When | How often the app looks |
|---|---|
| App open | every minute |
| Live watch on, app closed with the Home gesture | every 2, 5 or 15 minutes, as chosen (5 at first) |
| Live watch off | when iOS allows it, often 15 minutes to several hours |

Live watch keeps the app awake with iOS's location mode, the only general one iOS offers for this. The position is never read, saved or sent. iOS shows its location sign meanwhile, and it costs battery, so it is a switch, off at first. The app offers it once, right after the first sign-in, and says what it is for before iOS asks anything. Settings has the same switch and explanation. If iOS or a restart stops it, a notification says so: a watch that died in silence would be worse than none.

## Would make it a failure

- Asking for the login again and again, or locking the RAM account by retrying a refused password.
- An empty screen when offline.
- A missed change with no sign that the app had stopped looking.
- A crowded screen.

## Approaches considered

1. **Read the encrypted file published by Roster-import.** Needs the passphrase and is hours old. Rejected by Aymane.
2. **Wrap the web page in an app.** Quick, but not native and no direct sign-in.
3. **Native app that signs in to CrewAccess itself (chosen).** Same sign-in steps as Ma Paie, same Swift style as B737 W&B.

## Screens

Three tabs with Ma Paie's top bar (logo, month, refresh).

- **Roster:** boarding pass, a card when something changed, the month day by day (past days folded), the month's totals, then "Hours and limits" and "Flying with".
- **Duty:** red route header, wake-up and family buttons, timeline, weather now, crew. Tapping a colleague opens the ways to reach that person (see crew-contacts.md).
- **Calendar:** month grid, the day's duties, "Share with family", "Add to iPhone Calendar".
- **Settings:** RAM account, times, alerts and Live watch, countdown, Face ID, appearance.

## Rules

- Login kept in the iPhone Keychain, on this device only, and sent only to `adfs.royalairmaroc.com`.
- A refused password is never sent twice. The app waits for a new one.
- If RAM asks for an extra step, RAM's own page opens inside the app.
- The last roster is saved on the phone. A failed refresh never removes it, and the screen says how old it is.
- Changes count only for future duties: added, removed, cancelled, moved by 5 minutes or more, report moved, pilot changed.
- A day with nothing in the roster says "No duty". "Day off" is used only when RAM says so.
- Limits have no built-in values: the user enters them.
- Reminders are notifications, not alarms, and the planner says so.
- iPhone Calendar: the app owns one calendar named "Roster", changes only that one, and writes each entry as Roster-import does (aircraft, pilots and purser, hotel, trip). The page that shares it says that names are in it.
- Family link: any calendar link, pasted once and stored on the phone, never in the code. The app explains how to get one from the Roster calendar in iCloud.
- Weather comes from aviationweather.gov. Only airport codes are sent.

## Builder's calls

- SwiftUI, iOS 17 and later, Liquid Glass on iOS 26, English, iPhone and iPad.
- Public GitHub repository, so GitHub builds it for free. Nothing private goes in it: sample rosters, names and the test password are made up.
- Built on GitHub's Macs into an `.ipa` for Sideloadly. The app group used by the widget is read from the install itself, because Sideloadly renames it.
