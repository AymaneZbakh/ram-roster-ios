# RAM Roster build plan

**Goal:** the app in design.md, tested on a simulated iPhone, delivered as an `.ipa`.
**Spec:** design.md. **Built in this session, one part after the other.** No Swift compiler on the PC: every check runs on GitHub's Mac.

| Part | Files | Proved by |
|---|---|---|
| 1. Read a roster | Shared/Roster.swift, Shared/Airports.swift, Shared/Times.swift | RosterTests: every kind of activity, crewId as text or number, broken entries skipped, not-a-roster refused |
| 2. Month and next duty | Shared/Month.swift | MonthTests: layover days, grouped free days, totals without passenger flights, UTC against local day, next duty during a trip |
| 3. Sign in | Sources/Portal.swift, Vault.swift, RamPage.swift | PortalTests: SAML and login forms, entities, trusted addresses only |
| 4. Changes and alerts | Sources/Changes.swift, Alerts.swift, LiveWatch.swift, RosterStore.swift | ChangesTests: moved 4 min against 5, past ignored, cancelled, swap, pilot, text of the alert |
| 5. Screens | Sources/Style.swift and one file per page | UI tests with pictures, light and dark |
| 6. Ideas | Widget/, Countdown.swift, Wake.swift, Weather.swift, Hours.swift, FlyingWith.swift, Family.swift, AppleCalendar.swift | IdeasTests: wake times, METAR words, 28-day window edges, family text |
| 7. Whole path | .github/portal.py, UITests/ | sign in on a fake portal, wrong password sent once, offline restart, changed roster detected with an alert |

## Review focus

1. Roster refused or empty after a good one: the good one stays on screen.
2. Password changed at RAM: one attempt, then a clear message, no account lock.
3. A new month published: one summary alert, not thirty.
4. A flight that crosses midnight, and a trip that crosses a month.
5. Phone in a place other than Morocco: family text stays in Casablanca time, reminders follow the phone.
