import 'dart:convert';
import 'dart:math';

import 'package:echowp_todo/models.dart';
import 'package:echowp_todo/services.dart';
import 'package:flutter_test/flutter_test.dart';

Item it(String id, {ListKind list = ListKind.todo, String by = 'a', DateTime? at, bool done = false, int c = 1}) =>
    Item(
      id: id,
      list: list,
      text: 'T$id',
      createdBy: by,
      createdByName: by,
      createdColor: c,
      createdAt: at,
      done: done,
      doneAt: done ? at : null,
    );

void main() {
  test('Familiencode: Länge, Alphabet, Eingabe-Bereinigung', () {
    final c = newFamilyCode(Random(1));
    expect(c.length, codeLength);
    expect(isValidCode(c), isTrue);
    expect(normalizeCode(' ${prettyCode(c).toLowerCase()} '), c);
    expect(isValidCode('ABCDE-FGHJK'), isFalse); // Bindestrich nicht bereinigt
    expect(isValidCode('ABCDEFGHJ0'), isFalse); // 0 kommt nicht vor
    expect(prettyCode('ABCDEFGHJK'), 'ABCDE-FGHJK');
  });

  test('Zeitangaben', () {
    final now = DateTime(2026, 12, 13, 12, 0);
    expect(shortTime(null, now: now), 'gerade eben');
    expect(shortTime(DateTime(2026, 12, 13, 9, 5), now: now), 'heute 09:05');
    expect(shortTime(DateTime(2026, 12, 12, 18, 30), now: now), 'gestern 18:30');
    expect(shortTime(DateTime(2026, 12, 1, 7, 0), now: now), '01.12. 07:00');
    expect(shortTime(DateTime(2025, 12, 1, 7, 0), now: now), '01.12.2025 07:00');
  });

  test('Sortierung: offen (neueste oben), dann erledigt', () {
    final t = DateTime(2026, 1, 1);
    final s = sortedItems([
      it('1', at: t),
      it('2', at: t.add(const Duration(hours: 1))),
      it('3', at: t.add(const Duration(hours: 2)), done: true),
      it('4', list: ListKind.shop, at: t),
    ], ListKind.todo);
    expect(s.map((i) => i.id), ['2', '1', '3']);
  });

  test('Plakette zählt nur neue offene Einträge anderer', () {
    final seen = DateTime(2026, 1, 1, 12);
    final items = [
      it('alt', at: DateTime(2026, 1, 1, 11)),
      it('neu', at: DateTime(2026, 1, 1, 13)),
      it('meins', by: 'ich', at: DateTime(2026, 1, 1, 13)),
      it('erledigt', at: DateTime(2026, 1, 1, 13), done: true),
      it('einkauf', list: ListKind.shop, at: DateTime(2026, 1, 1, 13)),
    ];
    expect(newCount(items, ListKind.todo, 'ich', seen), 1);
    expect(newCount(items, ListKind.shop, 'ich', seen), 1);
    expect(newCount(items, ListKind.todo, 'ich', null), 2);
  });

  test('Mitteilungen: nur fremde, neue, noch nicht gemeldete Einträge', () {
    final joined = DateTime(2026, 1, 1, 12);
    final items = [
      it('vorBeitritt', at: DateTime(2026, 1, 1, 11)),
      it('neu', at: DateTime(2026, 1, 1, 13)),
      it('gemeldet', at: DateTime(2026, 1, 1, 13)),
      it('meins', by: 'ich', at: DateTime(2026, 1, 1, 13)),
      it('einkauf', list: ListKind.shop, at: DateTime(2026, 1, 1, 13)),
    ];
    expect(itemsToNotify(items, 'ich', {'gemeldet'}, joined).map((i) => i.id), ['neu', 'einkauf']);
    expect(itemsToNotify(items, 'ich', {'gemeldet'}, joined, enabled: {ListKind.shop}).map((i) => i.id), ['einkauf']);
  });

  test('Gemeldete IDs bleiben begrenzt', () {
    final s = rememberNotified({'a', 'b'}, ['c', 'a', 'd'], max: 3);
    expect(s, {'b', 'c', 'd'});
  });

  test('Widget-Inhalt: offene Einträge mit Farbe', () {
    final t = DateTime(2026, 1, 1);
    final j = jsonDecode(widgetJson([
      it('1', list: ListKind.shop, at: t, c: 0xFFFF0000),
      it('2', list: ListKind.shop, at: t, done: true),
      it('3', at: t),
    ], ListKind.shop)) as List;
    expect(j, [
      {'t': 'T1', 'c': 0xFFFF0000}
    ]);
  });

  test('Farbvorschlag nimmt die erste freie Farbe', () {
    expect(suggestColor([Member(uid: 'a', name: 'A', color: personColors[0])]), personColors[1]);
    expect(suggestColor(const []), personColors[0]);
  });

  test('Eintrag aus Firestore-Daten lesen', () {
    final i = Item.fromMap('x', {
      'list': 'shop',
      'text': 'Milch',
      'createdBy': 'u1',
      'createdByName': 'Anna',
      'createdColor': 0xFF4DA3FF,
      'createdAt': DateTime(2026, 1, 2),
      'done': true,
      'doneBy': 'u2',
      'doneByName': 'Ben',
      'doneAt': 1700000000000,
    });
    expect(i.list, ListKind.shop);
    expect(i.done, isTrue);
    expect(i.doneByName, 'Ben');
    expect(i.doneAt, DateTime.fromMillisecondsSinceEpoch(1700000000000));
    expect(Item.fromMap('y', const {}).createdAt, isNull);
  });

  test('Mitteilungstext und Filter bei zugewiesenen ToDos', () {
    expect(notificationTitle(ListKind.todo, 'Anna', forMe: true), 'Anna hat dir ein ToDo gegeben');
    expect(notificationTitle(ListKind.todo, 'Anna', forName: 'Ben'), 'Neues ToDo von Anna für Ben');
    expect(notificationTitle(ListKind.todo, 'Anna'), 'Neues ToDo von Anna');
    expect(notificationTitle(ListKind.shop, 'Anna'), 'Anna braucht etwas vom Einkauf');
    final a = Item.fromMap('a', {'assignedTo': 'ben', 'assignedName': 'Ben', 'assignedColor': 5});
    expect(isForMe(a, 'ben'), isTrue);
    expect(isForMe(a, 'ich'), isFalse);
    expect(isForMe(it('b'), 'ich'), isTrue);
    expect(a.toNewMap()['assignedTo'], 'ben');
    expect(it('c').toNewMap().containsKey('assignedTo'), isFalse);
  });
}
