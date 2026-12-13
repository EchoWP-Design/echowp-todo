/// Datenmodell: Familienmitglied, Eintrag (ToDo oder Einkauf) und reine Hilfslogik.
library;

import 'dart:math';

/// Die beiden Reiter der App.
enum ListKind {
  todo('todo', 'ToDo'),
  shop('shop', 'Einkauf');

  final String id;
  final String label;
  const ListKind(this.id, this.label);

  static ListKind fromId(String? id) => id == 'shop' ? ListKind.shop : ListKind.todo;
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

class Member {
  final String uid;
  final String name;
  final int color;

  const Member({required this.uid, required this.name, required this.color});

  Map<String, dynamic> toMap() => {'name': name, 'color': color};

  static Member fromMap(String uid, Map<String, dynamic> m) => Member(
        uid: uid,
        name: (m['name'] as String?)?.trim().isNotEmpty == true ? (m['name'] as String).trim() : 'Unbekannt',
        color: (m['color'] as num?)?.toInt() ?? personColors.first,
      );
}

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

  /// Zuständige Person (nur ToDo); `null` = für alle.
  final String? assignedTo;
  final String? assignedName;
  final int? assignedColor;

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
    this.assignedTo,
    this.assignedName,
    this.assignedColor,
  });

  /// Felder für das Anlegen (Zeitstempel setzt das Backend).
  Map<String, dynamic> toNewMap() => {
        'list': list.id,
        'text': text,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdColor': createdColor,
        'done': false,
        if (assignedTo != null) ...{
          'assignedTo': assignedTo,
          'assignedName': assignedName,
          'assignedColor': assignedColor,
        },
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
        assignedTo: m['assignedTo'] as String?,
        assignedName: m['assignedName'] as String?,
        assignedColor: (m['assignedColor'] as num?)?.toInt(),
      );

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

bool isValidCode(String code) =>
    code.length == codeLength && code.split('').every((c) => _codeAlphabet.contains(c));

/// Für die Anzeige: „ABCDE-FGHJK“.
String prettyCode(String code) =>
    code.length == codeLength ? '${code.substring(0, 5)}-${code.substring(5)}' : code;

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
    .where((i) =>
        i.list == list &&
        !i.done &&
        i.createdBy != myUid &&
        (lastSeen == null || i.createdOrNow.isAfter(lastSeen)))
    .length;

/// Erste freie Farbe (für Vorschlag beim Beitreten).
int suggestColor(Iterable<Member> members) {
  final used = members.map((m) => m.color).toSet();
  return personColors.firstWhere((c) => !used.contains(c), orElse: () => personColors.first);
}

/// Text für Mitteilung und Widget, z. B. „Neues ToDo von Anna“.
String notificationTitle(ListKind list, String byName, {bool forMe = false, String? forName}) {
  if (list == ListKind.shop) return '$byName braucht etwas vom Einkauf';
  if (forMe) return '$byName hat dir ein ToDo gegeben';
  if (forName != null) return 'Neues ToDo von $byName für $forName';
  return 'Neues ToDo von $byName';
}

/// Filter „Für mich“: mir zugewiesen oder für alle.
bool isForMe(Item i, String myUid) => i.assignedTo == null || i.assignedTo == myUid;
