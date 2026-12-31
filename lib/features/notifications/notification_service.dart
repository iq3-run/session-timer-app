import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:session_timer/core/async/serial_queue.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

// Android notification channels are immutable once created — changing
// importance/priority in code has no effect on a device that already has
// this channel ID from an earlier app version, since Android silently
// ignores re-creation with different settings for the same ID. Bumping to
// a new ID (rather than deleting/recreating the old one, which users may
// have customized) is the documented way to roll out new channel defaults:
// https://developer.android.com/develop/ui/compose/notifications/channels
const _androidChannelId = 'flash_points_v2';
const _androidChannelName = 'フラッシュポイント通知';
const _androidChannelDescription = '完了時刻・指定時刻・タイマーのフラッシュポイントの通知';
// Max so a flash-point notification appears as a heads-up popup instead of
// only showing silently in the shade.
const Importance _flashImportance = Importance.max;
// Separate from the flash channel so it can be muted on its own.
const _advanceChannelId = 'session_advance';
const _advanceChannelName = '○日前の通知';
const _advanceChannelDescription = 'セッションの○日前の通知';
const _notificationTitle = 'セッションタイマー';

/// iOS keeps only this many pending notifications.
const _maxIosPendingNotifications = 64;

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(FlutterLocalNotificationsPlugin()),
);

/// Schedules a device notification for every future flash-point instant,
/// mirroring what `FlashOverlay` shows on screen. Unlike the flash overlay
/// (foreground-only), notifications are pre-scheduled via `zonedSchedule`
/// so they still arrive while the app is backgrounded or not running.
class NotificationService {
  NotificationService(
    this._plugin, {
    Future<String> Function()? localTimezoneIdentifier,
  }) : _localTimezoneIdentifier =
           localTimezoneIdentifier ??
           (() async => (await FlutterTimezone.getLocalTimezone()).identifier);

  final FlutterLocalNotificationsPlugin _plugin;

  /// Injectable so tests can supply a fixed zone instead of hitting the
  /// `flutter_timezone` platform channel.
  final Future<String> Function() _localTimezoneIdentifier;

  /// Memoized so concurrent callers (e.g. `NotificationScheduler.initState`
  /// racing an early `rescheduleAll`) share one in-flight initialization
  /// instead of double-initializing the plugin or reading `tz.local` before
  /// it's been set. Reset to `null` on failure so a transient error (e.g. a
  /// platform channel not ready yet) doesn't permanently disable the
  /// feature for the rest of the app session.
  Future<void>? _initFuture;

  Future<void> init() =>
      _initFuture ??= _initNow().catchError((Object e, StackTrace st) {
        _initFuture = null;
        Error.throwWithStackTrace(e, st);
      });

  Future<void> _initNow() async {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation(await _localTimezoneIdentifier()));

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const darwinSettings = DarwinInitializationSettings();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
      ),
    );
    await _createChannels();
  }

  // Android otherwise creates a channel only when its first notification is
  // shown, so it could not be muted until then.
  Future<void> _createChannels() async {
    await _createChannel(
      const AndroidNotificationChannel(
        _androidChannelId,
        _androidChannelName,
        description: _androidChannelDescription,
        importance: _flashImportance,
      ),
    );
    await _createChannel(
      const AndroidNotificationChannel(
        _advanceChannelId,
        _advanceChannelName,
        description: _advanceChannelDescription,
      ),
    );
  }

  // A failure only delays the channel to its first notification, so it must
  // not fail init and with it every notification.
  Future<void> _createChannel(AndroidNotificationChannel channel) async {
    try {
      await _androidPlugin?.createNotificationChannel(channel);
    } on Exception catch (e) {
      debugPrint('Could not create channel ${channel.id}: $e');
    }
  }

  Future<void> requestPermissions() async {
    await _androidPlugin?.requestNotificationsPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);
  }

  /// Whether alarms can fire at their exact time. Null where there is no such
  /// permission (not Android).
  Future<bool?> exactAlarmsAllowed() async =>
      _androidPlugin?.canScheduleExactNotifications();

  /// Opens the system screen where the user grants exact alarms. Not for
  /// startup: it takes the user out of the app.
  Future<void> requestExactAlarms() async {
    await _androidPlugin?.requestExactAlarmsPermission();
  }

  AndroidFlutterLocalNotificationsPlugin? get _androidPlugin => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  /// Serializes [rescheduleAll] calls so an in-flight cancel-and-rebuild
  /// can't be interleaved with a newer one — e.g. two rapid state edits
  /// (add two time targets back-to-back) would otherwise race, letting the
  /// older call's later `zonedSchedule`s land after the newer call's
  /// cancellation and leave stale notifications behind. Mirrors
  /// `StopwatchController`/`TimeTargetsController`'s `_mutationQueue`
  /// pattern (see [SerialQueue]).
  final SerialQueue _rescheduleQueue = SerialQueue();

  /// Cancels every pending scheduled notification and re-schedules one for
  /// each of [events] whose instant hasn't passed yet. Notifications already
  /// shown stay, so opening the app doesn't wipe an unread reminder. Called
  /// whenever the candidate list changes (completion/target/timer edited).
  ///
  /// [FlashEvent.instant]s are on the NTP-corrected clock, but the OS fires
  /// the alarm by the device clock: each is registered [ntpOffsetMs] earlier
  /// (the offset is `corrected − device`), so it rings when the corrected
  /// clock reaches the instant, in step with the flash on screen.
  Future<void> rescheduleAll(List<FlashEvent> events, {int ntpOffsetMs = 0}) =>
      _rescheduleQueue.run(() => _rescheduleNow(events, ntpOffsetMs));

  /// Event ids whose notification was dropped because the flash for them
  /// started on screen (see [cancelForEvent]), mapped to their instant. A
  /// [rescheduleAll] landing inside the flash window would otherwise
  /// schedule the same still-future notification again.
  final Map<String, DateTime> _suppressed = {};

  /// Drops the notification for [event]: its flash is playing on screen
  /// right now, so the notification would only be a duplicate. Meant to be
  /// called when the flash starts — the flash begins
  /// [flashAnimationDuration] before [FlashEvent.instant], which is when the
  /// notification is due, so there is time to cancel it before it appears.
  /// A notification that has already been shown is removed too. Best effort:
  /// if it still shows, that is harmless.
  Future<void> cancelForEvent(FlashEvent event) {
    _suppressed[event.id] = event.instant;
    return _rescheduleQueue.run(() async {
      await init();
      await _plugin.cancel(id: _notificationId(event.id));
    });
  }

  /// Forgets every suppression, so the next [rescheduleAll] schedules the
  /// notifications again. For when the app leaves the foreground: a flash
  /// that was cancelled for but is no longer being watched (the user pressed
  /// Home or the screen turned off mid-flash) must still notify.
  ///
  /// Returns whether there was anything to forget.
  bool clearSuppressed() {
    final hadAny = _suppressed.isNotEmpty;
    _suppressed.clear();
    return hadAny;
  }

  Future<void> _rescheduleNow(List<FlashEvent> events, int ntpOffsetMs) async {
    await init();
    await _plugin.cancelAllPendingNotifications();
    final offset = Duration(milliseconds: ntpOffsetMs);
    final now = DateTime.now().add(offset);
    // Suppression only matters until the event's instant; forgetting it
    // afterwards lets a later schedule that reuses the id notify normally.
    // (Not pruned by "is it still a candidate": a source briefly reading as
    // empty while loading or failing would drop the suppression of a flash
    // that is still playing.)
    _suppressed.removeWhere((_, instant) => !instant.isAfter(now));
    final upcoming = _soonestPending(events, now);
    final scheduleMode = await _scheduleMode();
    await Future.wait(
      upcoming.map(
        (event) => _plugin.zonedSchedule(
          id: _notificationId(event.id),
          title: _notificationTitle,
          body: event.label,
          scheduledDate: tz.TZDateTime.from(
            event.instant.subtract(offset),
            tz.local,
          ),
          notificationDetails: _detailsFor(event.kind),
          androidScheduleMode: scheduleMode,
        ),
      ),
    );
  }

  /// The events still to notify. On iOS only the soonest ones that fit, so
  /// that far-off notices cannot push out the imminent ones.
  Iterable<FlashEvent> _soonestPending(List<FlashEvent> events, DateTime now) {
    final pending = events.where(
      (event) =>
          event.instant.isAfter(now) && !_suppressed.containsKey(event.id),
    );
    if (defaultTargetPlatform != TargetPlatform.iOS) return pending;
    final soonestFirst = pending.toList()
      ..sort((a, b) => a.instant.compareTo(b.instant));
    return soonestFirst.take(_maxIosPendingNotifications);
  }

  /// Exact scheduling requires the user to have granted `SCHEDULE_EXACT_ALARM`
  /// (Android 12+); re-checked on every reschedule rather than cached, since
  /// the user can flip it in system settings at any time without the app
  /// knowing. Non-Android platforms (where `_androidPlugin` is null) fall
  /// back to inexact too — the value is only read on Android regardless, but
  /// keeps this method meaningful platform-agnostically.
  Future<AndroidScheduleMode> _scheduleMode() async {
    final exactAllowed = await exactAlarmsAllowed() ?? false;
    return exactAllowed
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
  }

  static NotificationDetails _detailsFor(FlashEventKind kind) => switch (kind) {
    FlashEventKind.flash => _flashDetails,
    FlashEventKind.advance => _advanceDetails,
  };

  // Default importance: a reminder days ahead needs no heads-up popup.
  static const _advanceDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      _advanceChannelId,
      _advanceChannelName,
      channelDescription: _advanceChannelDescription,
    ),
  );

  static const _flashDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      _androidChannelId,
      _androidChannelName,
      channelDescription: _androidChannelDescription,
      importance: _flashImportance,
      priority: Priority.high,
    ),
  );
}

/// Masks a hash down to a positive 32-bit int, as `zonedSchedule` requires.
const _int32SignMask = 0x7fffffff;

/// Collisions between two [FlashEvent.id]s are astronomically unlikely
/// given this app's event volume (a few hundred at most) — accepted.
int _notificationId(String eventId) => eventId.hashCode & _int32SignMask;
