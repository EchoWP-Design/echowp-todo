/// Geräte-Dienste: Mitteilungen, Startbildschirm-Widgets, Hintergrund-Abgleich.
/// Gemeinsam genutzt von App, FCM-Hintergrund-Handler und WorkManager.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import 'backend.dart';
import 'models.dart';

/// Schlüssel der lokalen Einstellungen.
class Keys {
  static const code = 'family_code';
  static const uid = 'uid';
  static const name = 'my_name';
  static const color = 'my_color';
  static const joinedAt = 'joined_at';
  static const notified = 'notified_ids';
  static String seen(ListKind l) => 'seen_${l.id}';
  static String notify(ListKind l) => 'notify_${l.id}';
  static const lastUpdateCheck = 'last_update_check';
  static const updateFound = 'update_gefunden';
  static const reminded = 'reminded_keys';
  static const whatsNewSeen = 'neu_gesehen';
}

/// Welche Einträge sollen eine Mitteilung auslösen? Nur offene Einträge anderer, die nach dem
/// Beitritt angelegt und noch nicht gemeldet wurden. Liefert die neuen Einträge.
List<Item> itemsToNotify(
  List<Item> items,
  String myUid,
  Set<String> alreadyNotified,
  DateTime? joinedAt, {
  Set<ListKind> enabled = const {ListKind.todo, ListKind.shop, ListKind.note},
}) => items
    .where(
      (i) =>
          !i.done &&
          i.createdBy != myUid &&
          enabled.contains(i.list) &&
          !alreadyNotified.contains(i.id) &&
          (joinedAt == null || i.createdOrNow.isAfter(joinedAt)),
    )
    .toList();

/// Gemeldete IDs merken (begrenzte Liste, damit nichts doppelt kommt – egal ob über Push oder Abgleich).
Set<String> rememberNotified(Set<String> old, Iterable<String> ids, {int max = 300}) {
  final list = [...old, ...ids.where((i) => !old.contains(i))];
  return list.skip(list.length > max ? list.length - max : 0).toSet();
}

/// Inhalt für das Widget: offene Einträge (neueste zuerst) mit Farbe der Person.
String widgetJson(List<Item> items, ListKind list, {int max = 12, DateTime? now}) {
  final n = now ?? DateTime.now();
  final open =
      (list == ListKind.todo
              ? [
                  ...todosFor(items, TodoScope.day, n),
                  ...todosFor(items, TodoScope.week, n),
                  ...upcomingTodos(items, n),
                ]
              : sortedItems(items, list))
          .where((i) => !i.done)
          .take(max);
  String label(Item i) {
    var t = i.assignees.isEmpty ? i.text : '${i.text} → ${i.assignees.map((m) => m.name).join(', ')}';
    if (i.list == ListKind.todo && i.scope == TodoScope.week) t = '$t (Woche)';
    if (i.list == ListKind.todo && i.scope == TodoScope.day && i.periodKey.compareTo(dayKey(n)) > 0) {
      t = i.periodKey == dayKey(tomorrowOf(n)) ? '$t (morgen)' : '$t (${shortDay(i.periodKey)})';
    }
    return dueState(i, n) == DueState.ok ? t : '⚠ $t';
  }

  return jsonEncode([
    for (final i in open) {'t': label(i), 'c': i.createdColor},
  ]);
}

/// Welche Samstags-Erinnerungen sind noch fällig (noch nicht gezeigt)?
List<Item> remindersDue(List<Item> items, String myUid, Set<String> reminded, DateTime now) =>
    weekReminders(items, myUid, now).where((i) => !reminded.contains(reminderKey(i, now))).toList();

abstract class DeviceServices {
  Future<void> init();
  Future<void> requestPermission();

  /// [myUid]: für „hat dir ein ToDo gegeben“.
  Future<void> showNewItems(List<Item> items, {String? myUid});
  Future<void> updateWidgets(List<Item> items, {bool joined = true});
  Future<void> showReminders(List<Item> items);
  Future<void> startBackgroundSync();
  Future<void> stopBackgroundSync();

  /// Fokus-Timer: Mitteilung mit Ton zum Zeitpunkt [at], auch wenn die App geschlossen ist.
  Future<void> scheduleFocusEnd(DateTime at);
  Future<void> cancelFocusEnd();

  /// Starts aus Widget oder Mitteilung: echowptodo://todo, echowptodo://shop, echowptodo://add/todo …
  Stream<Uri> launches();
}

/// Für Tests: macht nichts, merkt sich nur die Aufrufe.
class NoDeviceServices implements DeviceServices {
  final shown = <Item>[];
  var widgetUpdates = 0;
  @override
  Future<void> init() async {}
  @override
  Future<void> requestPermission() async {}
  @override
  Future<void> showNewItems(List<Item> items, {String? myUid}) async => shown.addAll(items);
  @override
  Future<void> updateWidgets(List<Item> items, {bool joined = true}) async => widgetUpdates++;
  final reminders = <Item>[];
  @override
  Future<void> showReminders(List<Item> items) async => reminders.addAll(items);
  @override
  Future<void> startBackgroundSync() async {}
  @override
  Future<void> stopBackgroundSync() async {}
  final launchCtl = StreamController<Uri>.broadcast();
  @override
  Stream<Uri> launches() => launchCtl.stream;

  /// Geplantes Ende des Fokus-Timers (null = keins).
  DateTime? focusAlarm;
  @override
  Future<void> scheduleFocusEnd(DateTime at) async => focusAlarm = at;
  @override
  Future<void> cancelFocusEnd() async => focusAlarm = null;
}

const _channelId = 'neue_eintraege';
const _focusChannel = 'fokus_timer';
const _focusNoteId = 800001;
const _syncTask = 'echowp_todo_abgleich';

class AndroidDeviceServices implements DeviceServices {
  final _notes = FlutterLocalNotificationsPlugin();
  final _tapCtl = StreamController<Uri>.broadcast();
  bool _ready = false;

  static Uri _uriFor(String? payload) => Uri.parse('echowptodo://${ListKind.fromId(payload).id}');

  @override
  Stream<Uri> launches() async* {
    try {
      final d = await _notes.getNotificationAppLaunchDetails();
      if (d?.didNotificationLaunchApp == true) yield _uriFor(d!.notificationResponse?.payload);
    } catch (e) {
      debugPrint('Start aus Mitteilung: $e');
    }
    try {
      final first = await HomeWidget.initiallyLaunchedFromHomeWidget();
      if (first != null) yield first;
    } catch (e) {
      debugPrint('Start aus Widget: $e');
    }
    final widget = HomeWidget.widgetClicked
        .where((u) => u != null)
        .cast<Uri>()
        .handleError((Object e) => debugPrint('Widget-Klick: $e'));
    yield* StreamGroupLite.merge([widget, _tapCtl.stream]);
  }

  @override
  Future<void> init() async {
    if (_ready) return;
    await _notes.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_todo')),
      onDidReceiveNotificationResponse: (r) => _tapCtl.add(_uriFor(r.payload)),
    );
    await _notes
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            _channelId,
            'Neue Einträge',
            description: 'Neue ToDos und Einkaufswünsche der Familie',
            importance: Importance.high,
          ),
        );
    await _notes
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            _focusChannel,
            'Fokus-Timer',
            description: 'Meldet, wenn die Fokus-Zeit um ist',
            importance: Importance.max,
          ),
        );
    tzdata.initializeTimeZones();
    _ready = true;
  }

  @override
  Future<void> requestPermission() async {
    try {
      await _notes
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('Mitteilungs-Erlaubnis: $e');
    }
  }

  @override
  Future<void> showNewItems(List<Item> items, {String? myUid}) async {
    await init();
    for (final i in items) {
      await _notes.show(
        id: i.id.hashCode & 0x7fffffff,
        title: notificationTitle(
          i.list,
          i.createdByName,
          forMe: myUid != null && isAssignedTo(i, myUid),
          forName: i.assignees.isEmpty ? null : joinNames(i.assignees.map((m) => m.name).toList()),
        ),
        body: i.text,
        payload: i.list.id,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            'Neue Einträge',
            importance: Importance.high,
            priority: Priority.high,
            color: Color(i.createdColor),
            groupKey: 'echowp_todo_${i.list.id}',
          ),
        ),
      );
    }
  }

  @override
  Future<void> showReminders(List<Item> items) async {
    if (items.isEmpty) return;
    await init();
    final body = items.length == 1 ? items.first.text : items.map((i) => '• ${i.text}').join('\n');
    await _notes.show(
      id: 900000 + weekNumber(DateTime.now()),
      title: items.length == 1
          ? 'Erinnerung: Wochen-ToDo noch offen'
          : 'Erinnerung: ${items.length} Wochen-ToDos noch offen',
      body: body,
      payload: 'todo',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Neue Einträge',
          importance: Importance.high,
          priority: Priority.high,
          color: const Color(0xFFFF5A5F),
          styleInformation: BigTextStyleInformation(body),
        ),
      ),
    );
  }

  @override
  Future<void> updateWidgets(List<Item> items, {bool joined = true}) async {
    try {
      for (final l in ListKind.values) {
        await HomeWidget.saveWidgetData<String>('${l.id}_json', joined ? widgetJson(items, l) : '[]');
        await HomeWidget.saveWidgetData<String>(
          '${l.id}_count',
          '${items.where((i) => i.list == l && !i.done).length}',
        );
      }
      await HomeWidget.saveWidgetData<bool>('joined', joined);
      await HomeWidget.updateWidget(androidName: 'TodoWidgetProvider');
      await HomeWidget.updateWidget(androidName: 'ShopWidgetProvider');
    } catch (e) {
      debugPrint('Widget-Aktualisierung: $e');
    }
  }

  @override
  Future<void> startBackgroundSync() async {
    try {
      await Workmanager().initialize(backgroundSyncDispatcher);
      await Workmanager().registerPeriodicTask(
        _syncTask,
        _syncTask,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } catch (e) {
      debugPrint('Hintergrund-Abgleich: $e');
    }
  }

  @override
  Future<void> scheduleFocusEnd(DateTime at) async {
    try {
      await init();
      final android = _notes.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final exact = await android?.canScheduleExactNotifications() ?? false;
      await _notes.zonedSchedule(
        id: _focusNoteId,
        title: 'Fokus-Zeit ist um',
        body: 'Stark durchgezogen! Zeit für eine Pause.',
        payload: 'todo',
        scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _focusChannel,
            'Fokus-Timer',
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.alarm,
            color: Color(0xFFFFD400),
          ),
        ),
      );
    } catch (e) {
      debugPrint('Fokus-Timer planen: $e');
    }
  }

  @override
  Future<void> cancelFocusEnd() async {
    try {
      await _notes.cancel(id: _focusNoteId);
    } catch (e) {
      debugPrint('Fokus-Timer abbrechen: $e');
    }
  }

  @override
  Future<void> stopBackgroundSync() async {
    try {
      await Workmanager().cancelByUniqueName(_syncTask);
    } catch (_) {}
  }
}

/// Holt die Liste im Hintergrund, meldet Neues und aktualisiert die Widgets.
/// Läuft im FCM-Hintergrund-Handler und alle 15 Minuten über WorkManager.
Future<void> syncInBackground() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final code = prefs.getString(Keys.code);
  final uid = prefs.getString(Keys.uid);
  if (code == null || uid == null) return;
  if (!await ensureFirebase()) return;
  final backend = FirebaseBackend();
  await backend.signIn();
  final items = await backend.itemsOnce(code);
  final services = AndroidDeviceServices();
  final notified = (prefs.getStringList(Keys.notified) ?? const []).toSet();
  final joined = DateTime.tryParse(prefs.getString(Keys.joinedAt) ?? '');
  final enabled = {
    for (final l in ListKind.values)
      if (prefs.getBool(Keys.notify(l)) ?? true) l,
  };
  final fresh = itemsToNotify(items, uid, notified, joined, enabled: enabled);
  if (fresh.isNotEmpty) {
    await services.showNewItems(fresh, myUid: uid);
  }
  // Auch abgeschaltete Listen als „gesehen“ merken, damit beim Einschalten nichts nachkommt.
  final all = itemsToNotify(items, uid, notified, joined);
  await prefs.setStringList(Keys.notified, rememberNotified(notified, all.map((i) => i.id)).toList());
  final now = DateTime.now();
  final reminded = (prefs.getStringList(Keys.reminded) ?? const []).toSet();
  final due = remindersDue(items, uid, reminded, now);
  if (due.isNotEmpty) {
    await services.showReminders(due);
    await prefs.setStringList(Keys.reminded, rememberNotified(reminded, due.map((i) => reminderKey(i, now))).toList());
  }
  await services.updateWidgets(items);
}

@pragma('vm:entry-point')
void backgroundSyncDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      await syncInBackground();
    } catch (e) {
      debugPrint('Abgleich fehlgeschlagen: $e');
    }
    return true;
  });
}

/// FCM-Nachricht, während die App geschlossen ist oder im Hintergrund läuft.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  try {
    await syncInBackground();
  } catch (e) {
    debugPrint('Push-Verarbeitung fehlgeschlagen: $e');
  }
}

/// Zwei Streams zusammenführen (ohne Zusatzpaket).
class StreamGroupLite {
  static Stream<T> merge<T>(List<Stream<T>> streams) {
    late StreamController<T> ctl;
    final subs = <StreamSubscription<T>>[];
    ctl = StreamController<T>(
      onListen: () {
        for (final s in streams) {
          subs.add(s.listen(ctl.add, onError: ctl.addError));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return ctl.stream;
  }
}
