import 'package:echowp_todo/updater.dart';
import 'package:echowp_todo/changelog.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:echowp_todo/products.dart';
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
  test('Erledigte ToDos: nach 30 Sekunden automatisch löschen', () {
    final t0 = DateTime(2026, 12, 19, 12);
    Item done(String id, {ListKind l = ListKind.todo, DateTime? at}) => Item(
      id: id,
      list: l,
      text: id,
      createdBy: 'a',
      createdByName: 'a',
      createdColor: 1,
      done: true,
      doneAt: at ?? t0,
    );
    final items = [done('alt'), done('neu', at: t0.add(const Duration(seconds: 20))), done('kauf', l: ListKind.shop)];
    expect(autoDeletable(items, t0.add(const Duration(seconds: 29))), isEmpty);
    expect(autoDeletable(items, t0.add(const Duration(seconds: 30))).map((i) => i.id), ['alt']);
    expect(nextAutoDelete(items), t0.add(autoDeleteAfter));
    const a = Member(uid: 'a', name: 'A', color: 1), b = Member(uid: 'b', name: 'B', color: 2);
    final two = Item(
      id: 'x',
      list: ListKind.todo,
      text: 'x',
      createdBy: 'a',
      createdByName: 'a',
      createdColor: 1,
      assignees: [a, b],
    );
    expect(wouldComplete(two, 'a'), isFalse);
    expect(
      wouldComplete(
        Item.fromMap('y', {
          ...two.toNewMap(),
          'checks': checksToMap([b]),
        }),
        'a',
      ),
      isTrue,
    );
  });

  test('ToDo für mehrere: Haken pro Person, erledigt erst, wenn alle abgehakt haben', () {
    const a = Member(uid: 'a', name: 'Anna', color: 1), b = Member(uid: 'b', name: 'Ben', color: 2);
    final i = Item.fromMap('x', {
      'list': 'todo',
      'text': 'Keller',
      'assignees': assigneesToList([a, b]),
      'checks': checksToMap([a]),
    });
    expect(needsAll(i), isTrue);
    expect(usesChecks(i), isTrue);
    expect(hasChecked(i, 'a'), isTrue);
    expect(stillOpen(i).map((m) => m.uid), ['b']);
    final (c1, d1) = applyCheck(i, b, true);
    expect(c1.map((m) => m.uid).toSet(), {'a', 'b'});
    expect(d1, isTrue);
    final (c2, d2) = applyCheck(i, a, false);
    expect(c2, isEmpty);
    expect(d2, isFalse);
    expect(checksAfterAssign(i, [b]), isEmpty);
    expect(allChecked([a], checksAfterAssign(i, [a])), isTrue);
    // Nur eine Person oder für alle: wie bisher
    expect(
      needsAll(
        Item.fromMap('y', {
          'list': 'todo',
          'assignees': assigneesToList([a]),
        }),
      ),
      isFalse,
    );
    // Altes, schon erledigtes ToDo ohne Einzel-Haken bleibt beim alten Verhalten
    expect(
      usesChecks(
        Item.fromMap('z', {
          'list': 'todo',
          'done': true,
          'assignees': assigneesToList([a, b]),
        }),
      ),
      isFalse,
    );
    expect(checksToMap([a]), {
      'a': {'name': 'Anna', 'color': 1},
    });
  });

  test('Bearbeiten: passender Knopf bei „Bis wann?“', () {
    final now = DateTime(2026, 12, 19, 9); // Samstag, KW 51
    Item todo(TodoScope s, String p) => Item(
      id: 'x',
      list: ListKind.todo,
      text: 't',
      createdBy: 'a',
      createdByName: 'a',
      createdColor: 1,
      scope: s,
      period: p,
    );
    expect(whenOf(todo(TodoScope.day, '2026-12-19'), now), (TodoScope.day, 0));
    expect(whenOf(todo(TodoScope.day, '2026-12-20'), now), (TodoScope.day, 1));
    expect(whenOf(todo(TodoScope.day, '2026-12-25'), now), (TodoScope.day, 6));
    expect(whenOf(todo(TodoScope.day, '2026-12-17'), now), isNull);
    expect(whenOf(todo(TodoScope.week, '2026-W51'), now), (TodoScope.week, 0));
    expect(whenOf(todo(TodoScope.week, '2026-W50'), now), isNull);
  });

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
    final j =
        jsonDecode(
              widgetJson([
                it('1', list: ListKind.shop, at: t, c: 0xFFFF0000),
                it('2', list: ListKind.shop, at: t, done: true),
                it('3', at: t),
              ], ListKind.shop),
            )
            as List;
    expect(j, [
      {'t': 'T1', 'c': 0xFFFF0000},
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
    // altes Format (1.1/1.2) mit einer Person
    final a = Item.fromMap('a', {'assignedTo': 'ben', 'assignedName': 'Ben', 'assignedColor': 5});
    expect(a.assignees.single.name, 'Ben');
    expect(isForMe(a, 'ben'), isTrue);
    expect(isForMe(a, 'ich'), isFalse);
    expect(isForMe(it('b'), 'ich'), isTrue);
    // neues Format mit mehreren Personen
    final b = Item.fromMap('b', {
      'list': 'todo',
      'assignees': [
        {'uid': 'ben', 'name': 'Ben', 'color': 1},
        {'uid': 'lena', 'name': 'Lena', 'color': 2},
      ],
    });
    expect(b.assignees.map((m) => m.name), ['Ben', 'Lena']);
    expect(isForMe(b, 'lena'), isTrue);
    expect(isAssignedTo(b, 'ich'), isFalse);
    expect((b.toNewMap()['assignees'] as List).length, 2);
    expect(it('c').toNewMap().containsKey('assignees'), isFalse);
    expect(joinNames(['Anna']), 'Anna');
    expect(joinNames(['Anna', 'Ben']), 'Anna und Ben');
    expect(joinNames(['Anna', 'Ben', 'Lena']), 'Anna, Ben und Lena');
  });

  test('Kalenderwochen nach ISO 8601', () {
    expect(weekKey(DateTime(2026, 12, 13)), '2026-W50'); // Sonntag
    expect(weekKey(DateTime(2026, 12, 14)), '2026-W51'); // Montag
    expect(weekKey(DateTime(2027, 1, 1)), '2026-W53');
    expect(weekKey(DateTime(2025, 12, 29)), '2026-W01');
    expect(weekStart('2026-W50'), DateTime(2026, 12, 7));
    expect(weekStart('2026-W01'), DateTime(2025, 12, 29));
    expect(weekDeadline('2026-W50'), DateTime(2026, 12, 14));
    expect(shortDay('2026-12-12'), 'Sa. 12.12.');
  });

  test('Fälligkeit und Samstags-Erinnerung', () {
    Item w(String id, {String? to, bool done = false, String period = '2026-W50'}) => Item(
      id: id,
      list: ListKind.todo,
      text: id,
      createdBy: 'a',
      createdByName: 'A',
      createdColor: 1,
      done: done,
      scope: TodoScope.week,
      period: period,
      assignees: to == null ? const [] : [Member(uid: to, name: to, color: 1)],
    );
    final d = Item(
      id: 'd',
      list: ListKind.todo,
      text: 'd',
      createdBy: 'a',
      createdByName: 'A',
      createdColor: 1,
      scope: TodoScope.day,
      period: '2026-12-10',
    );
    expect(dueState(w('x'), DateTime(2026, 12, 10, 23)), DueState.ok); // Donnerstag
    expect(dueState(w('x'), DateTime(2026, 12, 11)), DueState.warn); // Freitag 0:00
    expect(dueState(w('x'), DateTime(2026, 12, 14)), DueState.overdue);
    expect(dueState(w('x', done: true), DateTime(2026, 12, 14)), DueState.ok);
    expect(dueState(d, DateTime(2026, 12, 10, 22)), DueState.ok);
    expect(dueState(d, DateTime(2026, 12, 11, 1)), DueState.overdue);

    final items = [w('alle'), w('meins', to: 'ich'), w('fremd', to: 'ben'), w('fertig', done: true), d];
    expect(weekReminders(items, 'ich', DateTime(2026, 12, 12, 9)), isEmpty); // Samstag vor 10 Uhr
    expect(weekReminders(items, 'ich', DateTime(2026, 12, 11, 12)), isEmpty); // Freitag
    expect(weekReminders(items, 'ich', DateTime(2026, 12, 12, 10)).map((i) => i.id), ['alle', 'meins']);
    final sat = DateTime(2026, 12, 12, 11);
    final already = {reminderKey(items[0], sat)};
    expect(remindersDue(items, 'ich', already, sat).map((i) => i.id), ['meins']);
  });

  test('Tages- und Wochenliste: aktueller Zeitraum plus offene ältere', () {
    Item x(String id, TodoScope sc, String p, {bool done = false}) => Item(
      id: id,
      list: ListKind.todo,
      text: id,
      createdBy: 'a',
      createdByName: 'A',
      createdColor: 1,
      createdAt: DateTime(2026, 12, 1),
      scope: sc,
      period: p,
      done: done,
    );
    final now = DateTime(2026, 12, 13, 12);
    final items = [
      x('heute', TodoScope.day, '2026-12-13'),
      x('gestern_offen', TodoScope.day, '2026-12-12'),
      x('gestern_fertig', TodoScope.day, '2026-12-12', done: true),
      x('woche', TodoScope.week, '2026-W50'),
      x('vorwoche_offen', TodoScope.week, '2026-W49'),
      x('vorwoche_fertig', TodoScope.week, '2026-W49', done: true),
    ];
    expect(todosFor(items, TodoScope.day, now).map((i) => i.id).toSet(), {'heute', 'gestern_offen'});
    expect(todosFor(items, TodoScope.week, now).map((i) => i.id).toSet(), {'woche', 'vorwoche_offen'});
  });

  test('Bausteine: fester Text und „… lernen“ mit Cursor vorne', () {
    expect(todoTemplates.length, 10);
    expect(applyTemplate('Katze füttern'), ('Katze füttern', 13));
    expect(applyTemplate('… lernen'), (' lernen', 0));
  });

  test('Medaillen: Stufen 5/10/20/50/100, nächste Stufe, neu erreicht', () {
    expect(medalFor(0), isNull);
    expect(medalFor(4), isNull);
    expect(medalFor(5), Medal.bronze);
    expect(medalFor(19), Medal.silber);
    expect(medalFor(20), Medal.gold);
    expect(medalFor(50), Medal.platin);
    expect(medalFor(250), Medal.diamant);
    expect(nextMedal(0), Medal.bronze);
    expect(nextMedal(12), Medal.gold);
    expect(nextMedal(100), isNull);
    expect(medalReached(4, 5), Medal.bronze);
    expect(medalReached(5, 6), isNull);
    expect(medalReached(10, 9), isNull);
    expect(medalReached(99, 100), Medal.diamant);
    // Zähler aus Firestore; negative Werte (Haken raus ohne Abhaken) zählen als 0
    expect(Member.fromMap('a', {'name': 'Anna', 'color': 1, 'solved': 12}).solved, 12);
    expect(Member.fromMap('a', {'name': 'Anna', 'color': 1, 'solved': -1}).solved, 0);
    expect(Member.fromMap('a', {'name': 'Anna', 'color': 1}).solved, 0);
    expect(Member.fromMap('a', {'name': 'Anna', 'color': 1, 'solved': 3}).toMap().containsKey('solved'), isFalse);
  });

  test('Barcode: Prüfung, Produktname aus Open Food Facts, Anzahl', () {
    expect(isProductBarcode('4008400402222'), isTrue);
    expect(isProductBarcode('40084004'), isTrue);
    expect(isProductBarcode('12345'), isFalse);
    expect(isProductBarcode('https://x.de'), isFalse);
    expect(
      productLabel({'product_name': 'H-Milch 3,5%', 'brands': 'Weihenstephan,Müller', 'quantity': '1 l'}),
      'Weihenstephan H-Milch 3,5% 1 l',
    );
    expect(
      productLabel({'product_name_de': 'Nutella', 'product_name': 'Nutella spread', 'brands': 'Ferrero'}),
      'Ferrero Nutella',
    );
    expect(productLabel({'product_name': 'Ferrero Küsschen', 'brands': 'Ferrero'}), 'Ferrero Küsschen');
    expect(productLabel({'brands': 'Ferrero'}), isNull);
    expect(withQuantity(1, 'Milch'), 'Milch');
    expect(withQuantity(3, ' Milch '), '3× Milch');
  });

  test('Produktsuche: erste Datenbank ohne Treffer, zweite kennt es; ohne Netz null', () async {
    final asked = <String>[];
    final lookup = ProductLookup(
      client: MockClient((r) async {
        asked.add(r.url.host);
        expect(r.headers['User-Agent'], startsWith('EchoWP-ToDo/'));
        if (r.url.host == 'world.openfoodfacts.org') return http.Response('{"status":0}', 404);
        return http.Response(
          jsonEncode({
            'status': 1,
            'product': {'product_name': 'Spülmittel', 'brands': 'Pril'},
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    expect(await lookup.name('4015000000000'), 'Pril Spülmittel');
    expect(asked, ['world.openfoodfacts.org', 'world.openproductsfacts.org']);
    final offline = ProductLookup(client: MockClient((r) async => throw Exception('kein Netz')));
    expect(await offline.name('4015000000000'), isNull);
    expect(await offline.name('abc'), isNull);
  });

  test('Neu in dieser Version: Eintrag passt zur Version, Auswahl je nach Lage', () {
    expect(changelog.first.version, appVersion, reason: 'changelog.dart oben ergänzen');
    expect(whatsNew(appVersion, appVersion, isUpdate: true), isEmpty);
    expect(whatsNew('1.6.0', null, isUpdate: false).map((e) => e.version), ['1.6.0', '1.5.0', '1.4.0']);
    expect(whatsNew('1.7.0', '1.5.0', isUpdate: true).map((e) => e.version), ['1.7.0', '1.6.0']);
    expect(whatsNew('1.6.0', null, isUpdate: true).map((e) => e.version), ['1.6.0']);
    expect(whatsNew('1.6.0', '1.4.0', isUpdate: true).map((e) => e.version), ['1.6.0', '1.5.0']);
  });

  test('Geburtstage: 7 Tage vorher sichtbar, am Tag danach weg, Alter und Format', () {
    const anna = Birthday(id: 'a', name: 'Anna', year: 1980, month: 12, day: 24);
    const ben = Birthday(id: 'b', name: 'Ben', year: 2010, month: 12, day: 24);
    const carla = Birthday(id: 'c', name: 'Carla', year: 1990, month: 1, day: 2);
    const dora = Birthday(id: 'd', name: 'Dora', year: 2024, month: 12, day: 18);
    final all = [anna, ben, carla, dora];

    // 16.12.: Dora (18.12.) in 2 Tagen; Anna/Ben (24.12.) erst in 8 Tagen → noch nicht
    var h = upcomingBirthdays(all, DateTime(2026, 12, 16, 9));
    expect(h.map(birthdayLine), ['Fr. 18.12. – Dora – 2 Jahre']);

    // 17.12.: Dora morgen, Anna und Ben genau 7 Tage vorher → untereinander, nach Datum
    h = upcomingBirthdays(all, DateTime(2026, 12, 17, 23, 59));
    expect(h.map(birthdayLine), [
      'Morgen – Dora – 2 Jahre',
      'Do. 24.12. – Anna – 46 Jahre',
      'Do. 24.12. – Ben – 16 Jahre',
    ]);

    // Am Geburtstag: „Heute“; am Tag danach verschwunden
    expect(upcomingBirthdays(all, DateTime(2026, 12, 18)).first.daysLeft, 0);
    expect(birthdayLine(upcomingBirthdays(all, DateTime(2026, 12, 18)).first), 'Heute – Dora – 2 Jahre');
    expect(upcomingBirthdays(all, DateTime(2026, 12, 19)).map((x) => x.birthday.name), ['Anna', 'Ben']);
    expect(upcomingBirthdays(all, DateTime(2026, 12, 26)).map((x) => x.birthday.name), ['Carla']);

    // Über den Jahreswechsel: Carla (2.1.) wird im neuen Jahr 37
    final c = upcomingBirthdays([carla], DateTime(2026, 12, 28)).single;
    expect(c.daysLeft, 5);
    expect(birthdayLine(c), 'Sa. 02.01. – Carla – 37 Jahre');
    expect(ageText(1), '1 Jahr');

    // 29.02. in Nicht-Schaltjahren am 28.02.
    const e = Birthday(id: 'e', name: 'Emil', year: 2000, month: 2, day: 29);
    expect(birthdayIn(e, 2027), DateTime(2027, 2, 28));
    expect(birthdayIn(e, 2028), DateTime(2028, 2, 29));
    expect(upcomingBirthdays([e], DateTime(2027, 2, 28)).single.daysLeft, 0);

    // Aus Firestore lesen, kaputte Daten ignorieren
    expect(Birthday.fromMap('x', {'name': 'Anna', 'year': 1980, 'month': 12, 'day': 24})!.dateText, '24.12.1980');
    expect(Birthday.fromMap('x', {'name': 'Anna', 'year': 1980, 'month': 2, 'day': 31}), isNull);
    expect(Birthday.fromMap('x', {'name': 'Anna'}), isNull);
  });

  test('Geburtstage als Liste einfügen', () {
    final (ok, bad) = parseBirthdays(
      'Anna 24.12.1980, Opa Bernd 05.03.1954\nCarla: 2.1.1990; Quatsch; Dora 31.02.2000',
    );
    expect(ok.map((b) => '${b.name}|${b.dateText}'), ['Anna|24.12.1980', 'Opa Bernd|05.03.1954', 'Carla|02.01.1990']);
    expect(bad, ['Quatsch', 'Dora 31.02.2000']);
  });
}
