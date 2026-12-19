import 'package:echowp_todo/updater.dart';
import 'package:echowp_todo/changelog.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:echowp_todo/products.dart';
import 'dart:convert';
import 'package:echowp_todo/app_state.dart';
import 'package:echowp_todo/backend.dart';
import 'package:echowp_todo/focus_timer.dart';
import 'package:echowp_todo/main.dart';
import 'package:echowp_todo/models.dart';
import 'package:echowp_todo/screens/birthdays_screen.dart';
import 'package:echowp_todo/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<(AppState, MemoryBackend, NoDeviceServices)> makeState({bool joined = false}) async {
  SharedPreferences.setMockInitialValues({Keys.whatsNewSeen: appVersion});
  final prefs = await SharedPreferences.getInstance();
  final backend = MemoryBackend(uid: 'ich');
  final device = NoDeviceServices();
  final st = AppState(backend: backend, device: device, prefs: prefs);
  await st.start();
  if (joined) {
    await st.createFamily('Jan', personColors[2]);
    st.justCreated = null;
  }
  return (st, backend, device);
}

Item fremd(String id, ListKind l, String text, {String by = 'anna', String name = 'Anna', int color = 0xFF4DA3FF}) =>
    Item(
      id: id,
      list: l,
      text: text,
      createdBy: by,
      createdByName: name,
      createdColor: color,
      createdAt: DateTime.now().add(const Duration(seconds: 5)),
    );

/// Tippt ein Element im (scrollbaren) Eingabefenster an, notfalls nach dem Hinscrollen.
Future<void> tapIn(WidgetTester t, String key) async {
  await t.pumpAndSettle(); // Textfeld scrollt nach der Eingabe erst zu sich zurück
  final f = find.byKey(Key(key));
  await Scrollable.ensureVisible(t.element(f), alignment: 0.5);
  await t.pumpAndSettle();
  await t.tap(find.byKey(Key(key)));
}

/// Lässt die 30 Sekunden bis zum automatischen Löschen erledigter ToDos verstreichen.
Future<void> afterAutoDelete(WidgetTester t, AppState st) async {
  final base = st.clock;
  st.clock = () => base().add(const Duration(minutes: 1));
  await t.pump(const Duration(seconds: 32));
  await t.pumpAndSettle();
}

void phone(WidgetTester t) {
  t.view.physicalSize = const Size(420 * 3, 900 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('Familie gründen: Name, Farbe, Code wird angezeigt', (t) async {
    phone(t);
    final (st, backend, device) = await makeState();
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.text('Willkommen!'), findsOneWidget);
    await t.tap(find.byKey(const Key('gruenden')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('name')), 'Jan');
    await t.tap(find.byKey(ValueKey('farbe_${personColors[3]}')));
    await t.tap(find.byKey(const Key('fertig')));
    await t.pumpAndSettle();
    expect(find.text('Familie gegründet!'), findsOneWidget);
    expect(find.text(prettyCode(st.code!)), findsOneWidget);
    expect(st.me!.color, personColors[3]);
    expect(backend.subscribed, {st.code});
    await t.tap(find.text('Fertig'));
    await t.pumpAndSettle();
    expect(find.text('Hallo Jan'), findsOneWidget);
    expect(find.text('Nichts zu tun. Herrlich!'), findsOneWidget);
  });

  testWidgets('Beitreten mit Code: vergebene Farbe ist gesperrt', (t) async {
    phone(t);
    final (st, backend, _) = await makeState();
    await backend.createFamily('ABCDEFGHJK', 'anna');
    await backend.saveMember('ABCDEFGHJK', Member(uid: 'anna', name: 'Anna', color: personColors[0]));
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('beitreten')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('code')), 'xxxxx');
    await t.tap(find.text('Weiter'));
    await t.pumpAndSettle();
    expect(find.textContaining('gibt es nicht'), findsOneWidget);
    await t.enterText(find.byKey(const Key('code')), 'abcde-fghjk');
    await t.tap(find.text('Weiter'));
    await t.pumpAndSettle();
    expect(find.text('Schon dabei: Anna'), findsOneWidget);
    await t.tap(find.byKey(ValueKey('farbe_${personColors[0]}'))); // gesperrt
    await t.enterText(find.byKey(const Key('name')), 'Lena');
    await t.tap(find.byKey(const Key('fertig')));
    await t.pumpAndSettle();
    expect(st.code, 'ABCDEFGHJK');
    expect(st.me!.color, personColors[1]);
    expect(find.text('Hallo Lena'), findsOneWidget);
  });

  testWidgets('ToDo anlegen, abhaken: erstellt von / gelöst von', (t) async {
    phone(t);
    final (st, _, _) = await makeState(joined: true);
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('neu')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('eingabe')), 'Müll rausbringen');
    await tapIn(t, 'hinzufuegen');
    await t.pumpAndSettle();
    expect(find.text('Müll rausbringen'), findsOneWidget);
    expect(find.textContaining('erstellt von', findRichText: true), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('anzahl_heute'))).data, '1');
    final id = st.items.single.id;
    await t.tap(find.byKey(Key('haken_$id')));
    await t.pumpAndSettle();
    expect(st.items.single.done, isTrue);
    expect(st.items.single.doneByName, 'Jan');
    expect(find.textContaining('gelöst von', findRichText: true), findsOneWidget);
    await t.tap(find.byKey(const Key('erledigte_todo')));
    await t.pumpAndSettle();
    expect(st.items, isEmpty);
  });

  testWidgets('Plakette am Reiter bei neuem Eintrag eines anderen, verschwindet beim Öffnen', (t) async {
    phone(t);
    final (st, backend, device) = await makeState(joined: true);
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    backend.put(st.code!, fremd('e1', ListKind.shop, 'Milch'));
    backend.put(st.code!, fremd('e2', ListKind.shop, 'Brot'));
    await t.pumpAndSettle();
    expect(st.badge(ListKind.shop), 2);
    final badge = find.descendant(of: find.byKey(const ValueKey('plakette_shop')), matching: find.text('2'));
    expect(badge, findsWidgets);
    expect(device.shown, isEmpty, reason: 'App im Vordergrund: keine Mitteilung');
    await t.tap(find.text('Einkaufsliste'));
    await t.pumpAndSettle();
    expect(st.badge(ListKind.shop), 0);
    expect(find.text('Milch'), findsOneWidget);
    expect(find.text('NEU'), findsNWidgets(2));
    expect(device.widgetUpdates, greaterThan(0));
  });

  testWidgets('Im Hintergrund: Mitteilung für fremden Eintrag, nie doppelt', (t) async {
    phone(t);
    final (st, backend, device) = await makeState(joined: true);
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    st.setForeground(false);
    backend.put(st.code!, fremd('e1', ListKind.todo, 'Rasen mähen'));
    await t.pumpAndSettle();
    backend.put(st.code!, fremd('e1', ListKind.todo, 'Rasen mähen!'));
    await t.pumpAndSettle();
    expect(device.shown.map((i) => i.id), ['e1']);
    await st.setNotify(ListKind.shop, false);
    backend.put(st.code!, fremd('e2', ListKind.shop, 'Eier'));
    await t.pumpAndSettle();
    expect(device.shown.map((i) => i.id), ['e1'], reason: 'Einkauf-Mitteilungen ausgeschaltet');
  });

  testWidgets('Familie verlassen führt zurück zum Start', (t) async {
    phone(t);
    final (st, backend, _) = await makeState(joined: true);
    final code = st.code!;
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('einstellungen')));
    await t.pumpAndSettle();
    expect(find.text(prettyCode(code)), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Familie verlassen'),
      200,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );
    await t.tap(find.text('Familie verlassen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Verlassen'));
    await t.pumpAndSettle();
    expect(find.text('Willkommen!'), findsOneWidget);
    expect(backend.subscribed, isEmpty);
    expect(await backend.membersOnce(code), isEmpty);
  });

  testWidgets('ToDo an mehrere Familienmitglieder geben, Filter „Für mich“', (t) async {
    phone(t);
    final (st, backend, _) = await makeState(joined: true);
    await backend.saveMember(st.code!, Member(uid: 'anna', name: 'Anna', color: personColors[5]));
    await backend.saveMember(st.code!, Member(uid: 'ben', name: 'Ben', color: personColors[6]));
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('neu')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('eingabe')), 'Zimmer aufräumen');
    await tapIn(t, 'fuer_anna');
    await t.pump();
    await tapIn(t, 'fuer_ben');
    await t.pumpAndSettle();
    await tapIn(t, 'hinzufuegen');
    await t.pumpAndSettle();
    expect(st.items.single.assignees.map((m) => m.uid).toSet(), {'anna', 'ben'});
    expect(find.text('Anna'), findsOneWidget);
    expect(find.text('Ben'), findsOneWidget);

    backend.put(
      st.code!,
      Item(
        id: 'x1',
        list: ListKind.todo,
        text: 'Müll raus',
        createdBy: 'anna',
        createdByName: 'Anna',
        createdColor: personColors[5],
        createdAt: DateTime.now(),
        assignees: [Member(uid: 'ich', name: 'Jan', color: personColors[2])],
        scope: TodoScope.day,
        period: dayKey(DateTime.now()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('dich'), findsOneWidget);

    await t.tap(find.byKey(const Key('filter_mich')));
    await t.pumpAndSettle();
    expect(find.text('Müll raus'), findsOneWidget);
    expect(find.text('Zimmer aufräumen'), findsNothing);

    // Zuweisung über „lange drücken“ ändern: für alle
    await t.longPress(find.text('Müll raus'));
    await t.pumpAndSettle();
    expect(find.text('ToDo bearbeiten'), findsOneWidget);
    await tapIn(t, 'fuer_alle');
    await tapIn(t, 'aendern_speichern');
    await t.pumpAndSettle();
    expect(st.items.firstWhere((i) => i.id == 'x1').assignees, isEmpty);
  });

  testWidgets('ToDo für mehrere: erst erledigt, wenn alle abgehakt haben', (t) async {
    phone(t);
    final (st, backend, _) = await makeState(joined: true);
    final code = st.code!;
    final anna = Member(uid: 'anna', name: 'Anna', color: personColors[5]);
    final ben = Member(uid: 'ben', name: 'Ben', color: personColors[6]);
    await backend.saveMember(code, anna);
    await backend.saveMember(code, ben);
    backend.put(
      code,
      Item(
        id: 'z1',
        list: ListKind.todo,
        text: 'Keller aufräumen',
        createdBy: 'anna',
        createdByName: 'Anna',
        createdColor: anna.color,
        createdAt: DateTime.now(),
        assignees: [st.me!, anna],
        scope: TodoScope.day,
        period: dayKey(DateTime.now()),
      ),
    );
    backend.put(
      code,
      Item(
        id: 'z2',
        list: ListKind.todo,
        text: 'Auto waschen',
        createdBy: 'anna',
        createdByName: 'Anna',
        createdColor: anna.color,
        createdAt: DateTime.now(),
        assignees: [anna, ben],
        scope: TodoScope.day,
        period: dayKey(DateTime.now()),
      ),
    );
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    Item item(String id) => st.items.firstWhere((i) => i.id == id);

    // Ich hake meinen Teil ab: noch nicht erledigt
    await t.tap(find.byKey(const Key('haken_z1')));
    await t.pumpAndSettle();
    expect(item('z1').done, isFalse);
    expect(item('z1').checks.map((m) => m.uid), ['ich']);
    expect(find.text('1 von 2 abgehakt · fertig, wenn alle abgehakt haben'), findsOneWidget);
    expect(find.byKey(const Key('teil_z1_ich')), findsOneWidget);
    expect(st.me!.solved, 1);

    // Anna hakt auf ihrem Handy ab: jetzt erledigt
    await backend.setCheck(code, item('z1'), anna, true, countFor: 'anna');
    await t.pumpAndSettle();
    expect(item('z1').done, isTrue);
    expect(find.byKey(const Key('stand_z1')), findsNothing);
    expect(find.textContaining('gelöst von Jan und Anna'), findsOneWidget);
    expect(st.memberById('anna')!.solved, 1);

    // Ich nehme meinen Haken wieder raus: wieder offen, Annas Haken bleibt
    await t.tap(find.byKey(const Key('haken_z1')));
    await t.pumpAndSettle();
    expect(item('z1').done, isFalse);
    expect(item('z1').checks.map((m) => m.uid), ['anna']);
    expect(st.me!.solved, 0);

    // Nicht zuständig: Abhaken geht nicht, Hinweis erscheint
    await t.tap(find.byKey(const Key('haken_z2')));
    await t.pumpAndSettle();
    expect(item('z2').done, isFalse);
    expect(item('z2').checks, isEmpty);
    expect(find.text('Abhaken können nur Anna und Ben – jede Person ihren Teil.'), findsOneWidget);

    // Wird Ben nicht mehr gebraucht und Anna hat schon abgehakt, ist das ToDo erledigt
    await backend.setCheck(code, item('z2'), anna, true);
    await t.pumpAndSettle();
    await st.assign(item('z2'), [anna]);
    await t.pumpAndSettle();
    expect(item('z2').done, isTrue);

    // Erledigte ToDos verschwinden nach 30 Sekunden von selbst, offene bleiben
    await afterAutoDelete(t, st);
    expect(st.items.map((i) => i.id), ['z1']);
  });

  testWidgets('Langes Drücken öffnet das ToDo zum Bearbeiten: Text, Tag, Löschen', (t) async {
    phone(t);
    final (st, backend, _) = await makeState(joined: true);
    final code = st.code!;
    await backend.saveMember(code, Member(uid: 'anna', name: 'Anna', color: personColors[5]));
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    await st.add(ListKind.todo, 'Holz holen', scope: TodoScope.day);
    await t.pumpAndSettle();

    await t.longPress(find.text('Holz holen'));
    await t.pumpAndSettle();
    expect(find.text('ToDo bearbeiten'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Holz holen'), findsOneWidget);
    expect(t.widget<ChoiceChip>(find.byKey(const Key('neu_heute'))).selected, isTrue);
    await t.enterText(find.byKey(const Key('eingabe')), 'Holz holen (2 Körbe)');
    await tapIn(t, 'neu_morgen');
    await t.pump();
    await tapIn(t, 'fuer_anna');
    await t.pump();
    await tapIn(t, 'aendern_speichern');
    await t.pumpAndSettle();
    final i = st.items.single;
    expect(i.text, 'Holz holen (2 Körbe)');
    expect(i.periodKey, dayKey(tomorrowOf(DateTime.now())));
    expect(i.assignees.map((m) => m.uid), ['anna']);
    expect(st.items.length, 1);

    // Zweites Mal: Morgen ist gewählt; Löschen entfernt das ToDo
    await t.longPress(find.text('Holz holen (2 Körbe)'));
    await t.pumpAndSettle();
    expect(t.widget<ChoiceChip>(find.byKey(const Key('neu_morgen'))).selected, isTrue);
    await tapIn(t, 'loeschen');
    await t.pumpAndSettle();
    expect(st.items, isEmpty);
  });

  testWidgets('Bearbeiten eines überfälligen ToDos lässt den Tag stehen', (t) async {
    phone(t);
    final (st, backend, _) = await makeState(joined: true);
    final old = dayKey(DateTime.now().subtract(const Duration(days: 2)));
    backend.put(
      st.code!,
      Item(
        id: 'alt',
        list: ListKind.todo,
        text: 'Rasen mähen',
        createdBy: 'ich',
        createdByName: 'Jan',
        createdColor: personColors[2],
        createdAt: DateTime.now().subtract(const Duration(days: 2)),
        scope: TodoScope.day,
        period: old,
      ),
    );
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    await t.longPress(find.text('Rasen mähen'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('bisher')), findsOneWidget);
    await t.enterText(find.byKey(const Key('eingabe')), 'Rasen mähen!');
    await tapIn(t, 'aendern_speichern');
    await t.pumpAndSettle();
    expect(st.items.single.text, 'Rasen mähen!');
    expect(st.items.single.periodKey, old);
  });

  testWidgets('ToDos löscht nur, wer sie erstellt hat; erledigte verschwinden nach 30 Sekunden', (t) async {
    phone(t);
    final (st, backend, _) = await makeState(joined: true);
    final code = st.code!;
    await backend.saveMember(code, Member(uid: 'anna', name: 'Anna', color: personColors[5]));
    backend.put(code, fremd('a1', ListKind.todo, 'Annas Aufgabe'));
    await st.add(ListKind.todo, 'Meine Aufgabe');
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    Item byText(String x) => st.items.firstWhere((i) => i.text == x);
    expect(canDelete(byText('Annas Aufgabe'), st.uid), isFalse);
    expect(canDelete(byText('Meine Aufgabe'), st.uid), isTrue);
    expect(canEdit(byText('Annas Aufgabe'), st.uid), isTrue);

    // Annas Aufgabe lässt sich nicht wegwischen, im Bearbeiten-Fenster fehlt „Löschen“
    await t.drag(find.text('Annas Aufgabe'), const Offset(-600, 0));
    await t.pumpAndSettle();
    expect(st.items.length, 2);
    await t.longPress(find.text('Annas Aufgabe'));
    await t.pumpAndSettle();
    expect(find.text('ToDo bearbeiten'), findsOneWidget);
    expect(find.byKey(const Key('loeschen')), findsNothing);
    Navigator.of(t.element(find.text('ToDo bearbeiten'))).pop();
    await t.pumpAndSettle();
    await st.delete(byText('Annas Aufgabe'));
    await t.pumpAndSettle();
    expect(st.items.length, 2);

    // Abhaken: Hinweis mit „Rückgängig“, das ToDo bleibt erst noch stehen
    await t.tap(find.byKey(const Key('haken_a1')));
    await t.pump();
    await t.pump(const Duration(seconds: 1)); // Hinweis fährt herein
    expect(find.textContaining('verschwindet in 30 Sekunden'), findsOneWidget);
    await t.tap(find.text('Rückgängig'));
    await t.pumpAndSettle();
    expect(byText('Annas Aufgabe').done, isFalse);

    // Wieder abhaken und 30 Sekunden warten: weg (auch wenn Anna es erstellt hat)
    await t.tap(find.byKey(const Key('haken_a1')));
    await t.pumpAndSettle();
    await afterAutoDelete(t, st);
    expect(st.items.map((i) => i.text), ['Meine Aufgabe']);

    // Eigenes ToDo darf ich wegwischen
    await t.drag(find.text('Meine Aufgabe'), const Offset(-600, 0));
    await t.pumpAndSettle();
    expect(st.items, isEmpty);
  });

  testWidgets('Übersicht: Heute und Woche untereinander, Warnzeichen ab Freitag, Erinnerung am Samstag', (t) async {
    phone(t);
    final (st, backend, device) = await makeState(joined: true);
    var now = DateTime(2026, 12, 9, 9); // Mittwoch, KW 50
    st.clock = () => now;
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.text('Heute'), findsOneWidget);
    expect(find.text('Diese Woche'), findsOneWidget);
    expect(find.text('KW 50 · bis So. 13.12.'), findsOneWidget);

    Future<void> add(String text, {bool week = false}) async {
      await t.tap(find.byKey(const Key('neu')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('eingabe')), text);
      if (week) await tapIn(t, 'neu_woche');
      await t.pumpAndSettle();
      await tapIn(t, 'hinzufuegen');
      await t.pumpAndSettle();
    }

    await add('Spülmaschine');
    await add('Auto waschen', week: true);
    final id = st.items.firstWhere((i) => i.text == 'Auto waschen').id;
    expect(st.items.firstWhere((i) => i.id == id).period, '2026-W50');
    // beide gleichzeitig sichtbar, kein Umschalten
    expect(find.text('Spülmaschine'), findsOneWidget);
    expect(find.text('Auto waschen'), findsOneWidget);
    Text count(String k) => t.widget<Text>(find.byKey(Key('anzahl_$k')));
    expect(count('heute').data, '1');
    expect(count('woche').data, '1');
    expect(find.byKey(Key('warnung_$id')), findsNothing);

    // Freitag: rotes Warnzeichen; Tages-ToDo von Mittwoch ist überfällig
    now = DateTime(2026, 12, 11, 8);
    st.setOnlyMine(false);
    await t.pumpAndSettle();
    expect(find.byKey(Key('warnung_$id')), findsOneWidget);
    expect(find.text('Wochen-ToDo läuft übermorgen ab'), findsOneWidget);
    expect(find.text('überfällig seit Mi. 09.12.'), findsOneWidget);
    expect(device.reminders, isEmpty);

    // Samstag 10 Uhr: Erinnerung (einmal)
    now = DateTime(2026, 12, 12, 10, 5);
    backend.put(st.code!, fremd('anderes', ListKind.shop, 'Milch'));
    await t.pumpAndSettle();
    backend.put(st.code!, fremd('anderes2', ListKind.shop, 'Brot'));
    await t.pumpAndSettle();
    expect(device.reminders.map((i) => i.id), [id]);

    // Nächste Woche: überfällig, bleibt sichtbar
    now = DateTime(2026, 12, 14, 9);
    st.setOnlyMine(false);
    await t.pumpAndSettle();
    expect(find.text('KW 51 · bis So. 20.12.'), findsOneWidget);
    expect(find.text('überfällig seit KW 50'), findsOneWidget);
  });

  testWidgets('Baustein „… lernen“ antippen und Fach eintippen', (t) async {
    phone(t);
    final (st, _, _) = await makeState(joined: true);
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('neu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Katze füttern'));
    await t.pump();
    expect(find.widgetWithText(TextField, 'Katze füttern'), findsOneWidget);
    await t.tap(find.text('… lernen'));
    await t.pump();
    expect(find.text('Was soll gelernt werden? Vorne eintippen.'), findsOneWidget);
    final field = t.widget<TextField>(find.byKey(const Key('eingabe')));
    expect(field.controller!.text, ' lernen');
    expect(field.controller!.selection.baseOffset, 0);
    // Fach eintippen (wie die Tastatur an der Cursorposition)
    field.controller!.value = const TextEditingValue(text: 'Mathe lernen');
    await tapIn(t, 'hinzufuegen');
    await t.pumpAndSettle();
    expect(st.items.single.text, 'Mathe lernen');
  });

  testWidgets('Medaillen-Zähler: abhaken +1, Haken raus −1, Einkauf zählt nicht', (t) async {
    final (st, backend, _) = await makeState(joined: true);
    final c = st.code!;
    await backend.saveMember(c, const Member(uid: 'anna', name: 'Anna', color: 0xFF4DA3FF));
    await st.add(ListKind.todo, 'Müll raus');
    await st.add(ListKind.shop, 'Milch');
    await t.pump();
    Item item(String text) => st.items.firstWhere((i) => i.text == text);

    await st.toggle(item('Müll raus'));
    await t.pump();
    expect(st.me!.solved, 1);
    await st.toggle(item('Müll raus'));
    await t.pump();
    expect(st.me!.solved, 0, reason: 'Abhaken und wieder rausnehmen zählt nicht');

    await st.toggle(item('Milch'));
    await t.pump();
    expect(st.me!.solved, 0);

    // Anna hat abgehakt, ich nehme den Haken raus → Annas Zähler sinkt
    await st.toggle(item('Müll raus')); // ich: 1
    await t.pump();
    await st.toggle(item('Müll raus')); // wieder raus: 0
    backend.put(
      c,
      Item(
        id: 'a1',
        list: ListKind.todo,
        text: 'Katze füttern',
        createdBy: 'anna',
        createdByName: 'Anna',
        createdColor: 0xFF4DA3FF,
        createdAt: DateTime.now(),
        done: true,
        doneBy: 'anna',
        doneByName: 'Anna',
        doneColor: 0xFF4DA3FF,
      ),
    );
    await backend.setDone(c, 'a1', true, st.memberById('anna')!, countFor: 'anna'); // Annas Punkt
    await t.pump();
    expect(st.memberById('anna')!.solved, 1);
    await st.toggle(item('Katze füttern'));
    await t.pump();
    expect(st.memberById('anna')!.solved, 0);
    expect(st.me!.solved, 0);
  });

  testWidgets('Bronze nach 5 ToDos: Glückwunsch und Medaille hinter dem Namen', (t) async {
    phone(t);
    final (st, _, _) = await makeState(joined: true);
    for (var n = 1; n <= 5; n++) {
      await st.add(ListKind.todo, 'Aufgabe $n');
    }
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    for (final i in st.items.where((i) => i.text != 'Aufgabe 5').toList()) {
      expect(await st.toggle(i), isNull);
    }
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('medaille_bronze')), findsNothing);
    final last = st.items.firstWhere((i) => i.text == 'Aufgabe 5');
    await t.tap(find.byKey(Key('haken_${last.id}')));
    await t.pumpAndSettle();
    expect(find.textContaining('Glückwunsch! Neue Medaille: Bronze'), findsOneWidget);
    expect(st.me!.solved, 5);
    // im Kopf („Hallo Jan“) und hinter „gelöst von Jan“
    expect(find.byKey(const ValueKey('medaille_bronze')), findsWidgets);
    await afterAutoDelete(t, st);
  });

  testWidgets('Nur der Gründer kann Medaillen löschen', (t) async {
    phone(t);
    final (st, backend, _) = await makeState(joined: true);
    final c = st.code!;
    await backend.saveMember(c, const Member(uid: 'anna', name: 'Anna', color: 0xFF4DA3FF));
    backend.put(c, fremd('x', ListKind.todo, 'Holz nachlegen'));
    for (var n = 0; n < 12; n++) {
      await backend.setDone(
        c,
        'x',
        true,
        const Member(uid: 'anna', name: 'Anna', color: 0xFF4DA3FF),
        countFor: 'anna',
      );
    }
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(st.isCreator, isTrue);
    final annaCount = st.memberById('anna')!.solved;
    expect(annaCount, 12);
    await t.tap(find.byKey(const Key('einstellungen')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('medaille_silber')), findsOneWidget);
    expect(find.text('$annaCount ToDos erledigt · noch ${20 - annaCount} bis Gold'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('medaillen_loeschen_anna')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('bestaetigen')));
    await t.pumpAndSettle();
    expect(st.memberById('anna')!.solved, 0);
    expect(find.byKey(const ValueKey('medaillen_loeschen_anna')), findsNothing);

    // Wer nicht gegründet hat, sieht keinen Löschknopf
    final (st2, backend2, _) = await makeState();
    await backend2.createFamily('ABCDEFGHJK', 'anna');
    await backend2.saveMember('ABCDEFGHJK', const Member(uid: 'anna', name: 'Anna', color: 0xFF4DA3FF, solved: 7));
    await st2.joinFamily('ABCDEFGHJK', 'Tom', personColors[4]);
    await t.pump();
    expect(st2.isCreator, isFalse);
    expect(st2.memberById('anna')!.solved, 7);
    await st2.resetMedals('anna');
    expect(st2.memberById('anna')!.solved, 7);
    await afterAutoDelete(t, st);
  });

  test('Fokus-Timer: Start, Pause, Weiter, Ende, Zurücksetzen', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final device = NoDeviceServices();
    var now = DateTime(2026, 12, 13, 15);
    final f = FocusTimer(prefs: prefs, device: device, clock: () => now);
    expect(f.phase, FocusPhase.idle);
    expect(formatCountdown(f.remaining), '30:00');
    await f.setMinutes(45);
    expect(formatCountdown(f.remaining), '45:00');
    await f.start();
    expect(f.phase, FocusPhase.running);
    expect(device.focusAlarm, DateTime(2026, 12, 13, 15, 45));
    await f.setMinutes(60);
    expect(f.minutes, 45, reason: 'Während der Timer läuft, bleibt die Zeit');
    now = now.add(const Duration(minutes: 10, seconds: 30));
    expect(formatCountdown(f.remaining), '34:30');
    await f.pause();
    expect(f.phase, FocusPhase.paused);
    expect(device.focusAlarm, isNull);
    now = now.add(const Duration(minutes: 5));
    expect(formatCountdown(f.remaining), '34:30');
    await f.start();
    expect(device.focusAlarm, now.add(const Duration(minutes: 34, seconds: 30)));
    // App war zu: neuer Timer-Zustand nach Ablauf
    now = now.add(const Duration(minutes: 40));
    final f2 = FocusTimer(prefs: prefs, device: device, clock: () => now);
    f2.resume();
    expect(f2.phase, FocusPhase.finished);
    expect(f2.remaining, Duration.zero);
    await f2.reset();
    expect(f2.phase, FocusPhase.idle);
    expect(device.focusAlarm, isNull);
    expect(formatCountdown(f2.remaining), '45:00');
    f.dispose();
    f2.dispose();
  });

  testWidgets('Fokus-Timer-Knopf in der Übersicht: 60 Minuten wählen und starten', (t) async {
    phone(t);
    final (st, _, device) = await makeState(joined: true);
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.text('Fokus-Timer'), findsOneWidget);
    await t.tap(find.byKey(const Key('fokus_timer')));
    await t.pumpAndSettle();
    expect(find.text('30:00 min'), findsOneWidget);
    expect(find.text('45:00 min'), findsOneWidget);
    await t.tap(find.text('60:00 min'));
    await t.pump();
    expect(find.text('60:00'), findsOneWidget);
    await t.tap(find.byKey(const Key('fokus_start')));
    await t.pump();
    expect(device.focusAlarm, isNotNull);
    expect(find.byKey(const Key('fokus_pause')), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.textContaining('Fokus-Timer · noch'), findsOneWidget);
    await st.focus.reset();
    await t.pump();
    expect(find.text('Fokus-Timer'), findsOneWidget);
    expect(device.focusAlarm, isNull);
  });

  testWidgets('Barcode scannen: Name erkannt, Anzahl wählen, Familie merkt sich das Produkt', (t) async {
    phone(t);
    final (st0, backend, device) = await makeState();
    // Zustand mit Produktdatenbank-Ersatz
    final lookups = <String>[];
    final st = AppState(
      backend: backend,
      device: device,
      prefs: st0.prefs,
      lookup: ProductLookup(
        client: MockClient((r) async {
          lookups.add(r.url.path);
          return r.url.path.contains('4008400402222')
              ? http.Response(
                  jsonEncode({
                    'status': 1,
                    'product': {'product_name': 'H-Milch', 'brands': 'Weihenstephan'},
                  }),
                  200,
                  headers: {'content-type': 'application/json; charset=utf-8'},
                )
              : http.Response('{"status":0}', 404);
        }),
      ),
    );
    await st.start();
    await st.createFamily('Jan', personColors[2]);
    st.justCreated = null;
    var next = '4008400402222';
    st.barcodeScanner = (_) async => next;
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    st.selectTab(ListKind.shop);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('neu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('scannen')));
    await t.pumpAndSettle();
    expect(find.text('Produkt erkannt'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Weihenstephan H-Milch'), findsOneWidget);
    await t.tap(find.byKey(const Key('menge_plus')));
    await t.tap(find.byKey(const Key('menge_plus')));
    await t.pump();
    expect(find.text('3'), findsOneWidget);
    await t.tap(find.byKey(const Key('scan_eintragen')));
    await t.pumpAndSettle();
    expect(st.items.single.text, '3× Weihenstephan H-Milch');
    expect(find.text('✓ 3× Weihenstephan H-Milch eingetragen'), findsOneWidget);
    expect(await backend.productName(st.code!, '4008400402222'), 'Weihenstephan H-Milch');

    // Unbekanntes Produkt: Namen eintippen, beim zweiten Scan kennt die App es ohne Internet
    next = '4000000000017';
    await t.tap(find.byKey(const Key('scannen')));
    await t.pumpAndSettle();
    expect(find.text('Unbekanntes Produkt'), findsOneWidget);
    await t.enterText(find.byKey(const Key('scan_name')), 'Katzenstreu');
    await t.tap(find.byKey(const Key('scan_eintragen')));
    await t.pumpAndSettle();
    expect(st.items.map((i) => i.text), contains('Katzenstreu'));
    final before = lookups.length;
    await t.tap(find.byKey(const Key('scannen')));
    await t.pumpAndSettle();
    expect(find.text('Produkt erkannt'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Katzenstreu'), findsOneWidget);
    expect(lookups.length, before, reason: 'aus dem Familien-Gedächtnis, ohne Internet');
    await t.tap(find.text('Abbrechen'));
    await t.pumpAndSettle();
    expect(st.items.length, 2);
  });

  testWidgets('Erstinstallation: Verlauf der letzten 3 Versionen, danach nicht mehr', (t) async {
    phone(t);
    final (st, _, _) = await makeState(joined: true);
    await st.prefs.remove(Keys.whatsNewSeen);
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.text('Neu in den letzten Versionen'), findsOneWidget);
    for (final e in changelog.take(3)) {
      expect(find.text('Version ${e.version}'), findsOneWidget);
    }
    await t.tap(find.byKey(const Key('neu_ok')));
    await t.pumpAndSettle();
    expect(st.prefs.getString(Keys.whatsNewSeen), appVersion);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('neu_in_version')), findsNothing);
  });

  testWidgets('Nach einem Update: „Neu in Version …“', (t) async {
    phone(t);
    final (st, _, _) = await makeState(joined: true);
    await st.prefs.setString(Keys.whatsNewSeen, changelog[1].version);
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.text('Neu in Version $appVersion'), findsOneWidget);
    expect(find.text(changelog.first.items.first), findsOneWidget);
    await t.tap(find.byKey(const Key('neu_ok')));
    await t.pumpAndSettle();
  });

  testWidgets('ToDo für morgen: eigener Abschnitt, am nächsten Tag unter „Heute“', (t) async {
    phone(t);
    final (st, _, _) = await makeState(joined: true);
    var now = DateTime(2026, 12, 15, 18);
    st.clock = () => now;
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('abschnitt_morgen')), findsNothing);
    await t.tap(find.byKey(const Key('neu')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('eingabe')), 'Mülltonne rausstellen');
    await tapIn(t, 'neu_morgen');
    await t.pump();
    await tapIn(t, 'hinzufuegen');
    await t.pumpAndSettle();
    expect(st.items.single.periodKey, '2026-12-16');
    expect(find.byKey(const Key('abschnitt_morgen')), findsOneWidget);
    expect(find.text('Mi. 16.12.'), findsOneWidget);
    expect(find.text('Mülltonne rausstellen'), findsOneWidget);
    expect(find.byKey(const Key('anzahl_heute')).evaluate().single.widget, isA<Text>().having((w) => w.data, 'n', '0'));
    expect(dueState(st.items.single, now), DueState.ok);
    // Am nächsten Tag steht es unter „Heute“
    now = DateTime(2026, 12, 16, 7);
    st.setOnlyMine(false);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('abschnitt_morgen')), findsNothing);
    expect(t.widget<Text>(find.byKey(const Key('anzahl_heute'))).data, '1');
  });

  testWidgets('Hinweise: eigener Reiter, oben in der Übersicht, nur Ersteller löscht', (t) async {
    phone(t);
    final (st, backend, device) = await makeState(joined: true);
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.text('Hinweise'), findsOneWidget); // nur der Reiter
    st.selectTab(ListKind.note);
    await t.pumpAndSettle();
    expect(find.text('Keine Hinweise.'), findsOneWidget);
    await t.tap(find.byKey(const Key('neu')));
    await t.pumpAndSettle();
    expect(find.text('Neuer Hinweis'), findsOneWidget);
    expect(find.byKey(const Key('neu_heute')), findsNothing);
    await t.enterText(find.byKey(const Key('eingabe')), 'Heute kein Warmwasser');
    await tapIn(t, 'hinzufuegen');
    await t.pumpAndSettle();
    final mine = st.items.single;
    expect(mine.list, ListKind.note);
    expect(find.text('Heute kein Warmwasser'), findsOneWidget);
    expect(find.byKey(Key('hinweis_loeschen_${mine.id}')), findsOneWidget);

    // Hinweis von Anna: kommt als Mitteilung, ich kann ihn nicht löschen
    backend.put(st.code!, fremd('n1', ListKind.note, 'Paketbote kommt um 14 Uhr'));
    await t.pumpAndSettle();
    expect(find.text('Paketbote kommt um 14 Uhr'), findsOneWidget);
    expect(find.byKey(const Key('hinweis_loeschen_n1')), findsNothing);
    await st.delete(st.items.firstWhere((i) => i.id == 'n1'));
    await t.pumpAndSettle();
    expect(st.items.length, 2, reason: 'nur Anna darf ihren Hinweis löschen');
    expect(notificationTitle(ListKind.note, 'Anna'), 'Hinweis von Anna');
    expect(itemsToNotify(st.items, 'ich', {}, null).map((i) => i.id), ['n1']);

    // In der Übersicht oben
    st.selectTab(ListKind.todo);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('abschnitt_hinweise')), findsOneWidget);
    expect(find.text('Paketbote kommt um 14 Uhr'), findsOneWidget);

    // Eigenen Hinweis löschen
    st.selectTab(ListKind.note);
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('hinweis_loeschen_${mine.id}')));
    await t.pumpAndSettle();
    expect(st.items.map((i) => i.id), ['n1']);
    expect(device.shown, isEmpty, reason: 'App im Vordergrund: keine Mitteilung');
  });

  testWidgets('ToDo für einen frei gewählten Wochentag: Abschnitt mit Wochentag, am Tag selbst unter „Heute“', (
    t,
  ) async {
    phone(t);
    final (st, _, _) = await makeState(joined: true);
    var now = DateTime(2026, 12, 17, 18); // Donnerstag
    st.clock = () => now;
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('neu')));
    await t.pumpAndSettle();
    expect(find.text('Sa. 19.12.'), findsOneWidget);
    expect(find.text('Mi. 23.12.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('eingabe')), 'Weihnachtsbaum holen');
    await tapIn(t, 'neu_tag_2');
    await t.pump();
    await tapIn(t, 'hinzufuegen');
    await t.pumpAndSettle();
    expect(st.items.single.periodKey, '2026-12-19');
    expect(st.items.single.scope, TodoScope.day);
    expect(find.byKey(const Key('abschnitt_tag_2026-12-19')), findsOneWidget);
    expect(find.text('Samstag'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('anzahl_heute'))).data, '0');
    expect(widgetJson(st.items, ListKind.todo, now: now), contains('Weihnachtsbaum holen (Sa. 19.12.)'));
    // Freitag: noch nicht heute, jetzt „Morgen“
    now = DateTime(2026, 12, 18, 8);
    st.setOnlyMine(false);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('abschnitt_morgen')), findsOneWidget);
    // Samstag: unter „Heute“
    now = DateTime(2026, 12, 19, 8);
    st.setOnlyMine(false);
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('anzahl_heute'))).data, '1');
    expect(find.byKey(const Key('abschnitt_tag_2026-12-19')), findsNothing);
  });

  testWidgets('Banner „Update verfügbar“ beim Öffnen, „Später“ blendet aus', (t) async {
    phone(t);
    final (st, _, _) = await makeState(joined: true);
    var calls = 0;
    st.build = 12;
    st.updater = Updater(
      client: MockClient((r) async {
        calls++;
        return http.Response(
          jsonEncode([
            {
              'tag_name': 'v9.9.0-build-99',
              'name': 'EchoWP ToDo v9.9.0 (Build 99)',
              'html_url': 'https://github.com/EchoWP-Design/echowp-todo/releases/tag/v9.9.0-build-99',
              'assets': [
                {'name': 'EchoWP-ToDo.apk', 'browser_download_url': 'https://example.invalid/EchoWP-ToDo.apk'},
              ],
            },
          ]),
          200,
        );
      }),
    );
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('update_banner')), findsOneWidget);
    expect(find.text('Update verfügbar: v9.9.0 (Build 99)'), findsOneWidget);
    expect(calls, 1);
    await t.tap(find.text('Später'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('update_banner')), findsNothing);
    // Neustart der App ohne Netz: gemerkte Version erscheint wieder, keine neue Abfrage (< 30 Min.)
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('update_banner')), findsOneWidget);
    expect(calls, 1);
  });

  testWidgets('Geburtstage: eintragen, 7 Tage vorher in Hinweisen und Übersicht', (t) async {
    phone(t);
    final (st, backend, _) = await makeState(joined: true);
    st.clock = () => DateTime(2026, 12, 17, 18);
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('abschnitt_hinweise')), findsNothing);

    st.selectTab(ListKind.note);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('geburtstage_verwalten')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('geburtstage_liste')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('geb_liste_text')), 'Anna 24.12.1980, Ben 24.12.2010, Carla 02.01.1990');
    await t.tap(find.byKey(const Key('geb_liste_speichern')));
    await t.pumpAndSettle();
    expect(st.birthdays.length, 3);
    expect(find.text('3 Geburtstage eingetragen'), findsOneWidget);

    // Einzeln, doppelt wird übersprungen
    await t.tap(find.byKey(const Key('geburtstag_neu')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('geb_name')), 'Anna');
    await t.enterText(find.byKey(const Key('geb_datum')), '24.12.1980');
    await t.tap(find.byKey(const Key('geb_speichern')));
    await t.pumpAndSettle();
    expect(st.birthdays.length, 3);

    Navigator.of(t.element(find.byType(BirthdaysScreen))).pop();
    await t.pumpAndSettle();
    expect(find.text('Do. 24.12. – Anna – 46 Jahre'), findsOneWidget);
    expect(find.text('Do. 24.12. – Ben – 16 Jahre'), findsOneWidget);
    expect(find.textContaining('Carla'), findsNothing);

    st.selectTab(ListKind.todo);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('abschnitt_hinweise')), findsOneWidget);
    expect(find.text('Do. 24.12. – Anna – 46 Jahre'), findsOneWidget);

    // Löschen
    final ben = st.birthdays.firstWhere((b) => b.name == 'Ben');
    await st.deleteBirthday(ben);
    await t.pumpAndSettle();
    expect(find.textContaining('Ben'), findsNothing);
    expect(st.items, isEmpty, reason: 'Geburtstage sind keine Einträge');
    expect(backend.subscribed, isNotEmpty);
  });
}
