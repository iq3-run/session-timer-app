---
name: project-numbered-panels
description: Issue #178 part 2 (2027-01-02 JST) - numbered timer panels; where a running timer is stopped with its panel, and what a new persisted controller must be added to
metadata:
  type: project
---

# Numbered panels (issue #178, part 2)

- `PanelPlacement.number` identifies the timer, not `id` (`id` is per orientation and reused).
  `PanelKind.maxNumber` is the one place that says which kinds are numbered.
- "○分後の時刻" is numbered too (part 3). `minutes_later_json` keeps panel 1 at the top level and the
  rest under `others`, so old and new apps read each other's exports; do not flatten it.
- `PanelTimers.stoppingLeftOut` compares the layouts in effect before and after a change, so a failed
  save stops nothing. Anything new that replaces layouts has to go through it.
- Timer 1 can run from the home-screen widget without a panel; it is not stopped for that.
- A new persisted controller needs an entry in `PersistenceErrorToast`, `transferKeys` and
  `SettingsTransferService._notifiersOf`. The first was missed here at first (names and layouts).
- A modal sheet is limited to 9/16 of the screen unless `isScrollControlled`; `TimerSetupSheet`
  overflowed by about 142 px at 780x360. Fixed in the same PR by pinning the start button and
  scrolling the rest; check landscape for any new sheet.
