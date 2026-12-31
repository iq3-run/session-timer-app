---
name: project-notification-scheduler-patterns
description: Findings from reviewing feat/device-notifications (lib/features/notifications/) — mutation-queue gap for external side effects, and a comment-policy distinction (plan-file citations vs. stable spec-doc citations)
metadata:
  type: project
---

# Device-notifications PR review patterns (2026-08-09)

## Established mutation-queue pattern should extend to fire-and-forget external side effects

This repo already has a deliberate `Future<void> _mutationQueue` + `.then()` chain pattern
(`stopwatch_controller.dart`, `time_targets_controller.dart` — see
[[project_stopwatch_pr_patterns]]) for serializing concurrent async mutations against shared
state. `notification_service.dart`'s `rescheduleAll()` mutates external OS-level shared state
(the plugin's scheduled-notification set: `cancelAll()` then a loop of `zonedSchedule()` calls)
but has **no serialization**, and it's invoked fire-and-forget (`unawaited(...)`) from
`notification_scheduler.dart`'s `ref.listen` callback on every change to
`notificationCandidateEventsProvider` (which recomputes independently whenever completion,
targets, or timer state changes — three separate providers, not batched). Two edits close
together (e.g. adding two time targets quickly) can fire two overlapping `rescheduleAll` calls;
if the older, slower call's later `zonedSchedule` iterations complete *after* the newer call's
`cancelAll()`, stale/wrong notifications get left scheduled. Flagged as **Critical** in the
initial review (2026-08-09) — the fix pattern is the same queue idiom already established
elsewhere in this repo, so if a similar unserialized-async-loop-over-a-platform-channel shows up
in a future PR, cite this precedent immediately rather than treating it as a fresh discovery.

**Watch for this shape generally**: any `ref.listen(...)` callback that calls an `async` method
which itself loops multiple `await`s over a shared external resource (platform channel, file,
network) without a queue/generation-guard is a candidate for this same race, not just in the
notifications module.

## Comment-policy: plan-file citations are task references, not accepted WHY-doc citations

This repo's accepted long-WHY-comment convention (see [[project_stopwatch_pr_patterns]]) already
tolerates citing **stable, persistent** docs like `docs/session-timer-spec.md` (e.g.
`flash_event.dart`'s "3-5節" references) — those describe product behavior independent of any
one PR. `feat/device-notifications` introduced a different pattern: several comments cited
`plans/feat-device-notifications.md` — e.g. `notification_service.dart`'s class doc ("see
plans/feat-device-notifications.md for why this differs...") and its `_notificationId` doc
("accepted, see Items to Confirm in plans/feat-device-notifications.md"), plus
`notification_event_source.dart` and a manifest XML comment. A `plans/*.md` file is this
specific task's planning artifact (analogous to "see issue #123"), which CLAUDE.md's comment
policy explicitly forbids referencing from source comments — the length exemption for WHY-blocks
doesn't cover this per the same precedent already recorded for `ensureRunning()` in
[[project_stopwatch_pr_patterns]]. Flagged as Warning; fix is to inline the actual rationale
(or drop the trailing citation) rather than pointing at the plan file. Watch for this specifically
whenever a PR's own `plans/*.md` gets cited *from inside implementation comments* — distinguish
that from citing `docs/*.md` spec files, which remains fine.

## Resolved (2026-08-09, same PR #21 branch, commit 9cd8790, code-reviewer-driven fix)

The unserialized `rescheduleAll` race above was fixed by adding `_rescheduleQueue` (`Future<void>`
field, synchronous read-then-reassign per call, `.catchError((_) {})` only on the chain-continuation
so the queue itself never gets stuck on a rejected link) — verified on re-review to structurally
match `StopwatchController._mutationQueue`/`_mutate` exactly: atomic synchronous swap (no `await`
between reading `previous` and writing `_rescheduleQueue`, so no interleaving window even with two
synchronous `rescheduleAll()` calls back to back), no dropped calls (every call's `_rescheduleNow`
still runs because `previous` is always the *caught* version), no deadlock. The `init()`
memoization-caches-failure gap noted below was also fixed the same commit
(`_initFuture = null` inside a `catchError`, then `Error.throwWithStackTrace` to rethrow with the
original stack) — reviewed and confirmed this doesn't race `_rescheduleNow`'s internal `await init()`
call: `_initFuture` and `_rescheduleQueue` are independent memoized-future fields, and Dart's
single-threaded event loop means the synchronous portions of each never interleave. `Future.wait`
parallelizing the per-event `zonedSchedule` calls (replacing the old sequential `for` loop) was also
reviewed as safe: each call schedules an independently-keyed notification (no ordering dependency
between them), `cancelAll()` still runs before all of them, and default `eagerError: false` means one
failing `zonedSchedule` no longer aborts scheduling of the remaining events the way the old
sequential loop did — a net robustness improvement, not a lost guarantee.

**Gap found on this re-review, closed same PR**: the fix commit (9cd8790) shipped with no
regression test proving the queue prevents interleaving. A follow-up commit on the same PR #23
branch (7fc4a0b, "test: add regression test for rescheduleAll serialization") added one —
`test/features/notifications/notification_service_test.dart`'s "serializes overlapping calls
instead of interleaving their cancelAll/zonedSchedule steps" test, which gates a mocked
`zonedSchedule` on a `Completer` and asserts the recorded method-call order stays strictly
`cancelAll → zonedSchedule → cancelAll → zonedSchedule` across two overlapping calls, rather than
both `cancelAll`s landing first. **Still no test for `init()` retrying after a failure** — that
gap remains open. Watch whether this becomes a pattern — if a future queue/race fix in this repo
ships without a proving test *and it doesn't get added before merge*, it's worth raising as a
repo-wide gap rather than a one-off.

## `Future<void>? _cache ??= _computeOnce()` memoization pattern — verify failure semantics

`NotificationService.init()` uses `_initFuture ??= _initNow()` to memoize/dedupe concurrent
initializers. This is a fine pattern for the happy path but as written it also **permanently
caches a failure** — if `_initNow()` throws once, every later `init()` call returns the same
already-errored `Future` forever (no retry), silently disabling a "best-effort" feature for the
rest of the app session. Flagged as Warning; the fix is to reset the cached field to `null` in an
error path so the next call retries. Check for this same `??=`-memoize-a-Future shape elsewhere
before assuming any future instance is safe — it depends on whether retry-after-failure was
actually intended.

## `requestExactAlarmsPermission()` does not re-prompt once granted — verified in plugin source (2026-08-09, issue #39 PR)

Reviewed `flutter_local_notifications` 22.2.0's Android implementation
(`FlutterLocalNotificationsPlugin.java`, `requestExactAlarmsPermission`): it calls
`alarmManager.canScheduleExactAlarms()` itself first and only launches the
`ACTION_REQUEST_SCHEDULE_EXACT_ALARM` settings screen when not already granted; if already
granted it completes immediately with no UI. So `NotificationScheduler._bootstrap` calling
`requestPermissions()` unconditionally on every app launch does **not** re-prompt/re-interrupt a
user who already granted it — confirmed not a bug, don't flag this shape again without
re-checking the installed plugin version first (a future upgrade could change this). Note: for a
user who has *not* granted it, this does send them to the Settings screen on every launch until
they do — that matches Android's own recommended pattern for this permission (no "don't ask
again" concept exists for it) and was treated as acceptable, not a violation.

`canScheduleExactNotifications()`/`_scheduleMode()` being called on every `_rescheduleNow` (not
cached) was also reviewed as fine cost-wise — the native handler is a synchronous
`AlarmManager.canScheduleExactAlarms()` check (no I/O), and `rescheduleAll` already serializes via
`_rescheduleQueue` (see race note above), so one more cheap channel round-trip per reschedule is
not a real perf concern. Minor: it does sit between `cancelAll()` and the `zonedSchedule` loop, so
a (very unlikely, given the above) exception there would leave zero notifications scheduled until
the next successful reschedule — flagged only as a Suggestion, not worth blocking on.

**Test-gap pattern, resolved same PR**: an earlier revision added a field to `_notificationDetails`
(`priority: Priority.high` alongside `importance: Importance.max`) with only an `importance`
assertion; CodeRabbit caught the gap and the `priority` assertion was added to the same test
before merge (`test/features/notifications/notification_service_test.dart`, "schedules at max
importance and high priority"). Still worth watching for this "added two related fields, tested
one" shape in future notification-detail PRs.

**Channel ID must be bumped when changing importance/priority** (found by CodeRabbit, issue #39):
Android notification channels are immutable once created — re-creating an existing channel ID with
different `importance`/sound/etc. is silently ignored by the OS for any device that already has
that channel from an earlier app version. The `_androidChannelId` constant in
`notification_service.dart` was bumped from `'flash_points'` to `'flash_points_v2'` alongside the
`Importance.max`/`Priority.high` change so the new defaults actually take effect, rather than
deleting/recreating the old channel (which would also discard any user customization of it). Any
future change to channel-level notification behavior (importance, sound, vibration pattern, etc.)
needs the same treatment — check for this whenever `_notificationDetails`'s `AndroidNotificationDetails`
channel-level fields change, not just when `zonedSchedule`'s per-call fields change.

## Advance ("N days before") notices, issue #131 (2026-12-30 JST)

`notificationCandidateEventsProvider` returns null until every source has a value, so each newly
added source is a new way to block all existing flash notifications; flagged for the schedule and
advance-settings sources (both fall back via `?? const`, so the gate is unnecessary). Advance
notices reuse the `flash_points_v2` max-importance channel, so users cannot mute them separately
(flagged as Warning). Boot receiver and `RECEIVE_BOOT_COMPLETED` follow the plugin README; the
22.2.0 plugin source was not available locally, so that part is unverified.

Channel split (2026-12-31 JST, user decision): advance notices now use `session_advance` at default
importance, chosen by `FlashEvent.kind`; the shared-channel warning above is resolved.
Verified in plugin 22.2.0 source (Windows pub cache, `/mnt/c/Users/*/AppData/Local/Pub/Cache`):
Android channels are created only when a notification is shown, not at `zonedSchedule`, and an
existing channel's name/description is not updated by default. README states iOS keeps only 64
pending notifications; no cap in `_rescheduleNow` was flagged in this review.

Both channels created at init (2026-12-31 JST), verified in 22.2.0 source: explicit
`createNotificationChannel` ignores `channelAction` and calls Android's create on every launch, so
name/description of an existing channel do update on this path (importance is never raised).
`AndroidNotificationChannel` and `AndroidNotificationDetails` defaults match for sound, vibration,
badge, lights and audio usage; only explicit non-default fields must be kept in step.

## Startup exact-alarm request removed, issue #179 (2026-12-31 JST)

Supersedes the issue #39 note above: exact alarms are requested only from the settings button,
never at startup (decided spec). Reschedule on resume happens only when that permission changed,
on purpose: every resume would drop late, undelivered inexact alarms. Reschedules use
`cancelAllPendingNotifications()` so shown notifications stay; verified in 22.2.0 source that the
removed `cancel(id)` path still clears a shown one. Do not re-flag either choice. When permission
behaviour changes, grep `AndroidManifest.xml` comments too: they name the Dart method that asks.

Related: [[project_stopwatch_pr_patterns]], [[project_readme_maintenance_gap]]
