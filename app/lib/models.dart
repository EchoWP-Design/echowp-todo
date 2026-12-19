/// Datenmodell: Familienmitglied, Eintrag (ToDo oder Einkauf) und reine Hilfslogik.
library;

import 'dart:math';

/// Die beiden Reiter der App.
enum ListKind {
  todo('todo', 'ToDo'),
  shop('shop', 'Einkauf'),
  note('note', 'Hinweis');

  final String id;
  final String label;
  const ListKind(this.id, this.label);

  static ListKind fromId(String? id) => switch (id) {
    'shop' => ListKind.shop,
    'note' => ListKind.note,
    _ => ListKind.todo,
  };
}

/// Farben zur Auswahl für die Familienmitglieder (Funktionsfarben, dürfen bunt sein).
const personColors = <int>[
  0xFFFF5A5F, // Rot
  0xFFFF9F1C, // Orange
  0xFFFFD400, // EchoWP-Gelb
  0xFF3DDC84, // Grün
  0xFF2EC4B6, // Türkis
  0xFF4DA3FF, // Blau
  0xFFA06CD5, // Lila
  0xFFFF6FB5, // Pink
  0xFFC08552, // Braun
  0xFFE0E0E0, // Hellgrau
];

/// ToDo für einen Tag oder für die Kalenderwoche.
enum TodoScope {
  day('day'),
  week('week');

  final String id;
  const TodoScope(this.id);

  static TodoScope fromId(String? id) => id == 'day' ? TodoScope.day : TodoScope.week;
}

class Member {
  final String uid;
  final String name;
  final int color;

  /// Anzahl abgehakter ToDos (für Medaillen). Wird nie über [toMap] geschrieben,
  /// sondern nur per Zähler (+1 / −1) oder beim Zurücksetzen.
  final int solved;

  const Member({required this.uid, required this.name, required this.color, this.solved = 0});

  Map<String, dynamic> toMap() => {'name': name, 'color': color};

  Member copyWith({String? name, int? color, int? solved}) =>
      Member(uid: uid, name: name ?? this.name, color: color ?? this.color, solved: solved ?? this.solved);

  static Member fromMap(String uid, Map<String, dynamic> m) => Member(
    uid: uid,
    name: (m['name'] as String?)?.trim().isNotEmpty == true ? (m['name'] as String).trim() : 'Unbekannt',
    color: (m['color'] as num?)?.toInt() ?? personColors.first,
    solved: max(0, (m['solved'] as num?)?.toInt() ?? 0),
  );
}

// ---------- Medaillen ----------

/// Medaillen-Stufen nach Anzahl abgehakter ToDos.
enum Medal {
  bronze(5, 'Bronze', 0xFFCD7F32),
  silber(10, 'Silber', 0xFFC9CED6),
  gold(20, 'Gold', 0xFFFFC72C),
  platin(50, 'Platin', 0xFF9FD8E8),
  diamant(100, 'Diamant', 0xFF6FE3FF);

  final int needed;
  final String label;
  final int color;
  const Medal(this.needed, this.label, this.color);
}

/// Höchste erreichte Medaille, `null` unter 5 erledigten ToDos.
Medal? medalFor(int solved) {
  Medal? best;
  for (final m in Medal.values) {
    if (solved >= m.needed) best = m;
  }
  return best;
}

/// Nächste Stufe, `null` wenn Diamant erreicht ist.
Medal? nextMedal(int solved) {
  for (final m in Medal.values) {
    if (solved < m.needed) return m;
  }
  return null;
}

/// Neue Medaille, falls der Zähler von [before] auf [after] eine Stufe überschreitet.
Medal? medalReached(int before, int after) {
  final a = medalFor(after);
  return (a != null && a != medalFor(before) && after > before) ? a : null;
}

/// Zählt das Abhaken eines Eintrags für die Medaillen? Nur ToDos, keine Einkäufe.
bool countsForMedals(Item i) => i.list == ListKind.todo;

class Item {
  final String id;
  final ListKind list;
  final String text;
  final String createdBy;
  final String createdByName;
  final int createdColor;

  /// Zeitpunkt des Anlegens; `null`, solange der Server ihn noch nicht bestätigt hat.
  final DateTime? createdAt;
  final bool done;
  final String? doneBy;
  final String? doneByName;
  final int? doneColor;
  final DateTime? doneAt;

  /// Tag (`2026-12-13`) oder Kalenderwoche (`2026-W50`), nur bei ToDos.
  final TodoScope scope;
  final String? period;

  /// Zuständige Personen (nur ToDo); leer = für alle.
  final List<Member> assignees;

  /// Wer bei einem ToDo für mehrere Personen seinen Teil schon abgehakt hat.
  final List<Member> checks;

  const Item({
    required this.id,
    required this.list,
    required this.text,
    required this.createdBy,
    required this.createdByName,
    required this.createdColor,
    this.createdAt,
    this.done = false,
    this.doneBy,
    this.doneByName,
    this.doneColor,
    this.doneAt,
    this.assignees = const [],
    this.checks = const [],
    this.scope = TodoScope.week,
    this.period,
  });

  /// Felder für das Anlegen (Zeitstempel setzt das Backend).
  Map<String, dynamic> toNewMap() => {
    'list': list.id,
    'text': text,
    'createdBy': createdBy,
    'createdByName': createdByName,
    'createdColor': createdColor,
    'done': false,
    if (list == ListKind.todo) 'scope': scope.id,
    if (list == ListKind.todo && period != null) 'period': period,
    if (list == ListKind.todo && assignees.isNotEmpty) 'assignees': assigneesToList(assignees),
  };

  static Item fromMap(String id, Map<String, dynamic> m) => Item(
    id: id,
    list: ListKind.fromId(m['list'] as String?),
    text: (m['text'] as String?) ?? '',
    createdBy: (m['createdBy'] as String?) ?? '',
    createdByName: (m['createdByName'] as String?) ?? 'Unbekannt',
    createdColor: (m['createdColor'] as num?)?.toInt() ?? personColors.first,
    createdAt: asDate(m['createdAt']),
    done: m['done'] == true,
    doneBy: m['doneBy'] as String?,
    doneByName: m['doneByName'] as String?,
    doneColor: (m['doneColor'] as num?)?.toInt(),
    doneAt: asDate(m['doneAt']),
    assignees: assigneesFromMap(m),
    checks: checksFromMap(m['checks']),
    scope: TodoScope.fromId(m['scope'] as String?),
    period: m['period'] as String?,
  );

  /// Zeitraum; ältere Einträge ohne Angabe gehören zur Woche bzw. zum Tag ihres Anlegens.
  String get periodKey => period ?? (scope == TodoScope.day ? dayKey(createdOrNow) : weekKey(createdOrNow));

  /// Ein Eintrag ohne Server-Zeit gilt als „gerade eben“.
  DateTime get createdOrNow => createdAt ?? DateTime.now();
}

/// Wandelt Firestore-Timestamps, DateTime oder Millisekunden in DateTime.
DateTime? asDate(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  try {
    // Firestore-Timestamp ohne harte Abhängigkeit (hat toDate()).
    final d = (v as dynamic).toDate();
    if (d is DateTime) return d;
  } catch (_) {}
  return null;
}

// ---------- Familiencode ----------

/// Ohne leicht verwechselbare Zeichen (0/O, 1/I/L).
const _codeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const codeLength = 10;

String newFamilyCode([Random? random]) {
  final r = random ?? Random.secure();
  return List.generate(codeLength, (_) => _codeAlphabet[r.nextInt(_codeAlphabet.length)]).join();
}

/// Eingabe säubern: Leerzeichen/Bindestriche raus, Großbuchstaben, verwechselbare Zeichen ersetzen.
/// Eingabe säubern: Leerzeichen und Bindestriche raus, Großbuchstaben.
String normalizeCode(String input) => input.toUpperCase().replaceAll(RegExp(r'[\s\-_.]'), '');

bool isValidCode(String code) => code.length == codeLength && code.split('').every((c) => _codeAlphabet.contains(c));

/// Für die Anzeige: „ABCDE-FGHJK“.
String prettyCode(String code) => code.length == codeLength ? '${code.substring(0, 5)}-${code.substring(5)}' : code;

// ---------- Anzeige-Logik ----------

/// Kurzform für Zeitangaben: „gerade eben“, „heute 10:14“, „gestern 09:00“, „12.12. 18:30“.
String shortTime(DateTime? t, {DateTime? now}) {
  if (t == null) return 'gerade eben';
  final n = now ?? DateTime.now();
  final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) {
    if (n.difference(t).inMinutes.abs() < 1) return 'gerade eben';
    return 'heute $hm';
  }
  if (diff == 1) return 'gestern $hm';
  final dm = '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')}.';
  return t.year == n.year ? '$dm $hm' : '$dm${t.year} $hm';
}

/// Sortierung: offene Einträge zuerst (neueste oben), erledigte danach (zuletzt erledigte oben).
List<Item> sortedItems(Iterable<Item> items, ListKind list) {
  final open = items.where((i) => i.list == list && !i.done).toList()
    ..sort((a, b) => b.createdOrNow.compareTo(a.createdOrNow));
  final done = items.where((i) => i.list == list && i.done).toList()
    ..sort((a, b) => (b.doneAt ?? b.createdOrNow).compareTo(a.doneAt ?? a.createdOrNow));
  return [...open, ...done];
}

/// Zahl für die Plakette am Reiter: offene Einträge anderer, die nach [lastSeen] angelegt wurden.
int newCount(Iterable<Item> items, ListKind list, String myUid, DateTime? lastSeen) => items
    .where(
      (i) =>
          i.list == list && !i.done && i.createdBy != myUid && (lastSeen == null || i.createdOrNow.isAfter(lastSeen)),
    )
    .length;

/// Erste freie Farbe (für Vorschlag beim Beitreten).
int suggestColor(Iterable<Member> members) {
  final used = members.map((m) => m.color).toSet();
  return personColors.firstWhere((c) => !used.contains(c), orElse: () => personColors.first);
}

/// Text für Mitteilung und Widget, z. B. „Neues ToDo von Anna“.
String notificationTitle(ListKind list, String byName, {bool forMe = false, String? forName}) {
  if (list == ListKind.shop) return '$byName braucht etwas vom Einkauf';
  if (list == ListKind.note) return 'Hinweis von $byName';
  if (forMe) return '$byName hat dir ein ToDo gegeben';
  if (forName != null) return 'Neues ToDo von $byName für $forName';
  return 'Neues ToDo von $byName';
}

/// Filter „Für mich“: mir zugewiesen oder für alle.
bool isForMe(Item i, String myUid) => i.assignees.isEmpty || i.assignees.any((m) => m.uid == myUid);

bool isAssignedTo(Item i, String myUid) => i.assignees.any((m) => m.uid == myUid);

List<Map<String, dynamic>> assigneesToList(List<Member> ms) => [
  for (final m in ms) {'uid': m.uid, 'name': m.name, 'color': m.color},
];

/// Liest `assignees` (Liste) und alte Einträge mit einem einzelnen `assignedTo` (Version 1.1/1.2).
List<Member> assigneesFromMap(Map<String, dynamic> m) {
  final list = m['assignees'];
  if (list is List) {
    return [
      for (final a in list)
        if (a is Map && a['uid'] is String) Member.fromMap(a['uid'] as String, a.cast<String, dynamic>()),
    ];
  }
  final uid = m['assignedTo'];
  if (uid is String) {
    return [
      Member(
        uid: uid,
        name: (m['assignedName'] as String?) ?? 'Unbekannt',
        color: (m['assignedColor'] as num?)?.toInt() ?? personColors.first,
      ),
    ];
  }
  return const [];
}

/// Liest die Haken einzelner Personen (`checks: {uid: {name, color}}`).
List<Member> checksFromMap(Object? v) => [
  if (v is Map)
    for (final e in v.entries)
      if (e.key is String && e.value is Map) Member.fromMap(e.key as String, (e.value as Map).cast<String, dynamic>()),
];

Map<String, dynamic> checksToMap(List<Member> ms) => {
  for (final m in ms) m.uid: {'name': m.name, 'color': m.color},
};

// ---------- ToDos für mehrere Personen ----------

/// Muss jede zugewiesene Person selbst abhaken? Gilt für ToDos an mindestens zwei Personen.
bool needsAll(Item i) => i.list == ListKind.todo && i.assignees.length >= 2;

/// Abhaken pro Person. Alte, schon ganz erledigte ToDos (ohne einzelne Haken) bleiben beim alten Verhalten.
bool usesChecks(Item i) => needsAll(i) && !(i.done && i.checks.isEmpty);

bool hasChecked(Item i, String uid) => i.checks.any((m) => m.uid == uid);

/// Zugewiesene, die ihren Teil noch nicht abgehakt haben.
List<Member> stillOpen(Item i) => i.done
    ? const []
    : [
        for (final a in i.assignees)
          if (!hasChecked(i, a.uid)) a,
      ];

/// Haken von [by] setzen oder rausnehmen. Liefert die neuen Haken und ob das ToDo damit
/// erledigt ist (erst, wenn alle Zugewiesenen abgehakt haben).
(List<Member>, bool) applyCheck(Item i, Member by, bool on) {
  final rest = [
    for (final m in i.checks)
      if (m.uid != by.uid) m,
  ];
  final checks = on ? [...rest, by] : rest;
  return (checks, allChecked(i.assignees, checks));
}

bool allChecked(List<Member> assignees, List<Member> checks) =>
    assignees.isNotEmpty && assignees.every((a) => checks.any((c) => c.uid == a.uid));

/// Haken, die nach einer neuen Zuweisung übrig bleiben (nur von Personen, die noch zuständig sind).
List<Member> checksAfterAssign(Item i, List<Member> to) => [
  for (final c in i.checks)
    if (to.any((a) => a.uid == c.uid)) c,
];

/// „Anna“, „Anna und Ben“, „Anna, Ben und Lena“.
String joinNames(List<String> names) {
  if (names.isEmpty) return '';
  if (names.length == 1) return names.first;
  return '${names.sublist(0, names.length - 1).join(', ')} und ${names.last}';
}

// ---------- Tage und Kalenderwochen (ISO 8601, Woche Mo–So) ----------

String _two(int n) => n.toString().padLeft(2, '0');

String dayKey(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// ISO-Kalenderwoche: (Jahr, Woche). Woche 1 enthält den 4. Januar.
(int, int) isoWeek(DateTime d) {
  final date = DateTime.utc(d.year, d.month, d.day);
  final thursday = date.add(Duration(days: 4 - date.weekday));
  final jan1 = DateTime.utc(thursday.year, 1, 1);
  final week = (thursday.difference(jan1).inDays ~/ 7) + 1;
  return (thursday.year, week);
}

String weekKey(DateTime d) {
  final (y, w) = isoWeek(d);
  return '$y-W${_two(w)}';
}

int weekNumber(DateTime d) => isoWeek(d).$2;

/// Montag 0:00 der Woche aus `2026-W50`.
DateTime weekStart(String key) {
  final m = RegExp(r'^(\d{4})-W(\d{2})$').firstMatch(key);
  if (m == null) return DateTime(1970);
  final y = int.parse(m.group(1)!), w = int.parse(m.group(2)!);
  final jan4 = DateTime(y, 1, 4);
  final mondayW1 = DateTime(y, 1, 4 - (jan4.weekday - 1));
  return DateTime(mondayW1.year, mondayW1.month, mondayW1.day + (w - 1) * 7);
}

/// Ablauf einer Woche: Sonntag 24:00 (= Montag 0:00 der Folgewoche).
DateTime weekDeadline(String key) {
  final s = weekStart(key);
  return DateTime(s.year, s.month, s.day + 7);
}

/// `2026-12-12` → „Sa. 12.12.“
String shortDay(String key) {
  final d = DateTime.tryParse(key);
  if (d == null) return key;
  const names = ['Mo.', 'Di.', 'Mi.', 'Do.', 'Fr.', 'Sa.', 'So.'];
  return '${names[d.weekday - 1]} ${_two(d.day)}.${_two(d.month)}.';
}

enum DueState { ok, warn, overdue }

/// Wochen-ToDo: ab 2 Tage vor dem letzten Wochentag Sonntag (also ab Freitag 0:00) Warnung, nach Ablauf überfällig.
/// Tages-ToDo: überfällig, wenn der Tag vorbei ist.
DueState dueState(Item i, DateTime now) {
  if (i.list != ListKind.todo || i.done) return DueState.ok;
  if (i.scope == TodoScope.day) {
    return i.periodKey.compareTo(dayKey(now)) < 0 ? DueState.overdue : DueState.ok;
  }
  final end = weekDeadline(i.periodKey);
  if (!now.isBefore(end)) return DueState.overdue;
  if (!now.isBefore(DateTime(end.year, end.month, end.day - 3))) return DueState.warn;
  return DueState.ok;
}

/// Einträge eines ToDo-Bereichs: aktueller Tag/Woche, dazu noch offene aus früheren Zeiträumen.
List<Item> todosFor(Iterable<Item> items, TodoScope scope, DateTime now) {
  final current = scope == TodoScope.day ? dayKey(now) : weekKey(now);
  return sortedItems(items, ListKind.todo)
      .where((i) => i.scope == scope && (i.periodKey == current || (!i.done && i.periodKey.compareTo(current) < 0)))
      .toList();
}

/// Erster Moment des Folgetags (sommerzeitsicher).
DateTime tomorrowOf(DateTime now) => DateTime(now.year, now.month, now.day + 1);

/// Tag in [offset] Tagen (0 = heute, 1 = morgen …), sommerzeitsicher.
DateTime dayIn(DateTime now, int offset) => DateTime(now.year, now.month, now.day + offset);

/// Wie viele Tage im Voraus ein Tages-ToDo angelegt werden kann (heute bis in 6 Tagen).
const maxDayOffset = 6;

/// Für das Bearbeiten: welcher Knopf bei „Bis wann?“ passt zum ToDo? (Tag 0–6 bzw. Woche);
/// `null`, wenn der Zeitraum schon vorbei ist (dann bleibt er, solange nichts anderes gewählt wird).
(TodoScope, int)? whenOf(Item i, DateTime now) {
  if (i.scope == TodoScope.week) return i.periodKey == weekKey(now) ? (TodoScope.week, 0) : null;
  for (var n = 0; n <= maxDayOffset; n++) {
    if (i.periodKey == dayKey(dayIn(now, n))) return (TodoScope.day, n);
  }
  return null;
}

/// Tages-ToDos für einen späteren Tag (morgen oder ein gewählter Wochentag), nach Tag sortiert.
List<Item> upcomingTodos(Iterable<Item> items, DateTime now) {
  final today = dayKey(now);
  final list = sortedItems(
    items,
    ListKind.todo,
  ).where((i) => i.scope == TodoScope.day && i.periodKey.compareTo(today) > 0).toList();
  // stabil nach Tag sortieren (innerhalb eines Tages bleibt: offen vor erledigt)
  final order = {for (final (n, i) in list.indexed) i.id: n};
  return list..sort((a, b) {
    final c = a.periodKey.compareTo(b.periodKey);
    return c != 0 ? c : order[a.id]!.compareTo(order[b.id]!);
  });
}

/// „Morgen“ bzw. Wochentag („Freitag“) für die Überschrift eines späteren Tages.
String dayTitle(String key, DateTime now) {
  if (key == dayKey(tomorrowOf(now))) return 'Morgen';
  final d = DateTime.tryParse(key);
  if (d == null) return key;
  const names = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
  return names[d.weekday - 1];
}

/// Hinweise (bleiben, bis die Person, die sie geschrieben hat, sie löscht), neueste zuerst.
List<Item> notes(Iterable<Item> items) => sortedItems(items, ListKind.note);

/// Ändern: Hinweise nur, wer sie geschrieben hat; ToDos und Einkauf alle.
bool canEdit(Item i, String? myUid) => i.list != ListKind.note || i.createdBy == myUid;

/// Löschen: ToDos und Hinweise nur, wer sie erstellt hat (schützt vor versehentlichem Löschen);
/// Einkauf alle. Erledigte ToDos räumt die App nach [autoDeleteAfter] selbst weg.
bool canDelete(Item i, String? myUid) => i.list == ListKind.shop || i.createdBy == myUid;

/// So lange bleibt ein erledigtes ToDo noch stehen (Zeit für „Rückgängig“), dann wird es gelöscht.
const autoDeleteAfter = Duration(seconds: 30);

/// Erledigte ToDos (alle Haken dran), deren Zeit abgelaufen ist.
List<Item> autoDeletable(Iterable<Item> items, DateTime now) => [
  for (final i in items)
    if (i.list == ListKind.todo && i.done && i.doneAt != null && now.difference(i.doneAt!) >= autoDeleteAfter) i,
];

/// Nächster Zeitpunkt, an dem ein erledigtes ToDo verschwinden soll (`null` = keins wartet).
DateTime? nextAutoDelete(Iterable<Item> items) {
  DateTime? next;
  for (final i in items) {
    if (i.list != ListKind.todo || !i.done || i.doneAt == null) continue;
    final at = i.doneAt!.add(autoDeleteAfter);
    if (next == null || at.isBefore(next)) next = at;
  }
  return next;
}

/// Macht dieser Haken das ToDo fertig (dann verschwindet es bald)?
bool wouldComplete(Item i, String myUid) {
  if (i.list != ListKind.todo || i.done) return false;
  if (!usesChecks(i)) return true;
  final by = i.assignees.firstWhere(
    (a) => a.uid == myUid,
    orElse: () => Member(uid: myUid, name: '', color: 0),
  );
  return applyCheck(i, by, true).$2;
}

/// Samstags-Erinnerung: ab Samstag 10 Uhr für offene Wochen-ToDos der laufenden Woche,
/// die mir zugewiesen sind oder für alle gelten.
const reminderHour = 10;

List<Item> weekReminders(Iterable<Item> items, String myUid, DateTime now) {
  if (now.weekday != DateTime.saturday || now.hour < reminderHour) return const [];
  final wk = weekKey(now);
  return items
      .where(
        (i) =>
            i.list == ListKind.todo &&
            i.scope == TodoScope.week &&
            !i.done &&
            i.periodKey.compareTo(wk) <= 0 &&
            isForMe(i, myUid) &&
            !hasChecked(i, myUid),
      )
      .toList();
}

/// Schlüssel, damit pro ToDo und Woche nur einmal erinnert wird.
String reminderKey(Item i, DateTime now) => 'r_${i.id}_${weekKey(now)}';

// ---------- Bausteine für neue ToDos ----------

/// Platzhalter im Baustein, der mit Freitext gefüllt wird.
const templateGap = '…';

const todoTemplates = <String>[
  'Geschirrspüler ausräumen',
  'Zimmer aufräumen',
  'Geschirr runterbringen',
  'Wäsche runterbringen',
  'Wäsche hochnehmen',
  'Katze füttern',
  'Katze rauslassen',
  'Holz nachlegen',
  'Bitte melden!',
  '$templateGap lernen',
];

/// Text und Cursorposition, wenn ein Baustein angetippt wird: bei „… lernen“ bleibt
/// der Cursor vorne stehen, damit man das Fach direkt eintippen kann.
(String, int) applyTemplate(String template) {
  final gap = template.indexOf(templateGap);
  if (gap < 0) return (template, template.length);
  final text = template.replaceFirst('$templateGap ', '').replaceFirst(templateGap, '');
  return (gap == 0 ? ' $text' : text, gap);
}

// ---------- Geburtstage ----------

/// Fester Geburtstag der Familie (liegt in Firestore unter `families/{code}/birthdays`,
/// nicht im Code, weil das Repo öffentlich ist).
class Birthday {
  final String id;
  final String name;
  final int year;
  final int month;
  final int day;
  const Birthday({required this.id, required this.name, required this.year, required this.month, required this.day});

  Map<String, dynamic> toMap() => {'name': name, 'year': year, 'month': month, 'day': day};

  static Birthday? fromMap(String id, Map<String, dynamic> m) {
    final name = m['name'], y = m['year'], mo = m['month'], d = m['day'];
    if (name is! String || y is! int || mo is! int || d is! int) return null;
    if (!_validDate(y, mo, d)) return null;
    return Birthday(id: id, name: name, year: y, month: mo, day: d);
  }

  /// „09.03.1979“
  String get dateText => '${_two(day)}.${_two(month)}.$year';
}

bool _validDate(int y, int m, int d) {
  if (y < 1900 || y > 2200 || m < 1 || m > 12 || d < 1) return false;
  final dt = DateTime(y, m, d);
  return dt.month == m && dt.day == d;
}

/// Geburtstag im Jahr [year]; der 29.02. fällt in Nicht-Schaltjahren auf den 28.02.
DateTime birthdayIn(Birthday b, int year) {
  if (b.month == 2 && b.day == 29 && DateTime(year, 2, 29).month != 2) return DateTime(year, 2, 28);
  return DateTime(year, b.month, b.day);
}

/// Ab so vielen Tagen vorher steht ein Geburtstag in den Hinweisen.
const birthdayLeadDays = 7;

/// Ein anstehender Geburtstag: wann, wer, wie alt.
class BirthdayHint {
  final Birthday birthday;
  final DateTime date;
  final int daysLeft;
  final int age;
  const BirthdayHint(this.birthday, this.date, this.daysLeft, this.age);
}

/// Geburtstage von heute bis [birthdayLeadDays] Tage voraus, nach Datum sortiert.
/// Am Tag nach dem Geburtstag verschwindet er von selbst.
List<BirthdayHint> upcomingBirthdays(Iterable<Birthday> list, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final out = <BirthdayHint>[];
  for (final b in list) {
    var date = birthdayIn(b, today.year);
    if (date.isBefore(today)) date = birthdayIn(b, today.year + 1);
    // Kalendertage zählen (UTC, damit die Zeitumstellung nicht stört)
    final days = DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    if (days > birthdayLeadDays) continue;
    final age = date.year - b.year;
    if (age < 1) continue;
    out.add(BirthdayHint(b, date, days, age));
  }
  out.sort((a, b) {
    final c = a.daysLeft.compareTo(b.daysLeft);
    return c != 0 ? c : a.birthday.name.compareTo(b.birthday.name);
  });
  return out;
}

/// „Heute“, „Morgen“ oder „Sa. 21.02.“
String birthdayWhen(BirthdayHint h) => switch (h.daysLeft) {
  0 => 'Heute',
  1 => 'Morgen',
  _ => shortDay(dayKey(h.date)),
};

/// „1 Jahr“, „48 Jahre“
String ageText(int age) => age == 1 ? '1 Jahr' : '$age Jahre';

/// Zeile im Format „Wann – Name – Alter“.
String birthdayLine(BirthdayHint h) => '${birthdayWhen(h)} – ${h.birthday.name} – ${ageText(h.age)}';

/// Liest eine eingefügte Liste, z. B. „Jan 09.03.1979, Opa Werner 05.03.1954“.
/// Trennung per Zeilenumbruch, Komma oder Semikolon; Datum als TT.MM.JJJJ.
/// Liefert die erkannten Einträge (ohne id) und die nicht erkannten Stücke.
(List<Birthday>, List<String>) parseBirthdays(String text) {
  final ok = <Birthday>[];
  final bad = <String>[];
  final re = RegExp(r'^(.*?)[\s:–-]*(\d{1,2})\.(\d{1,2})\.(\d{4})[\s:–-]*(.*?)$');
  for (final raw in text.split(RegExp(r'[\n,;]'))) {
    final part = raw.trim();
    if (part.isEmpty) continue;
    final m = re.firstMatch(part);
    if (m == null) {
      bad.add(part);
      continue;
    }
    final name = '${m[1]!.trim()} ${m[5]!.trim()}'.trim();
    final d = int.parse(m[2]!), mo = int.parse(m[3]!), y = int.parse(m[4]!);
    if (name.isEmpty || name.length > 30 || !_validDate(y, mo, d)) {
      bad.add(part);
      continue;
    }
    ok.add(Birthday(id: '', name: name, year: y, month: mo, day: d));
  }
  return (ok, bad);
}
