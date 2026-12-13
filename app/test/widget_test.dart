import 'package:echowp_todo/app_state.dart';
import 'package:echowp_todo/backend.dart';
import 'package:echowp_todo/main.dart';
import 'package:echowp_todo/models.dart';
import 'package:echowp_todo/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<(AppState, MemoryBackend, NoDeviceServices)> makeState({bool joined = false}) async {
  SharedPreferences.setMockInitialValues({});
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
    await t.tap(find.byKey(const Key('hinzufuegen')));
    await t.pumpAndSettle();
    expect(find.text('Müll rausbringen'), findsOneWidget);
    expect(find.textContaining('erstellt von', findRichText: true), findsOneWidget);
    expect(find.text('1 offen'), findsOneWidget);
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
    await t.scrollUntilVisible(find.text('Familie verlassen'), 200,
        scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
    await t.tap(find.text('Familie verlassen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Verlassen'));
    await t.pumpAndSettle();
    expect(find.text('Willkommen!'), findsOneWidget);
    expect(backend.subscribed, isEmpty);
    expect(await backend.membersOnce(code), isEmpty);
  });

  testWidgets('ToDo einem Familienmitglied geben, Filter „Für mich“', (t) async {
    phone(t);
    final (st, backend, _) = await makeState(joined: true);
    await backend.saveMember(st.code!, Member(uid: 'anna', name: 'Anna', color: personColors[5]));
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('neu')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('eingabe')), 'Zimmer aufräumen');
    await t.tap(find.byKey(const Key('fuer_anna')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('hinzufuegen')));
    await t.pumpAndSettle();
    expect(st.items.single.assignedTo, 'anna');
    expect(find.text('für Anna'), findsOneWidget);

    backend.put(st.code!, Item(
      id: 'x1', list: ListKind.todo, text: 'Müll raus', createdBy: 'anna', createdByName: 'Anna',
      createdColor: personColors[5], createdAt: DateTime.now(), assignedTo: 'ich', assignedName: 'Jan',
      scope: TodoScope.day, period: dayKey(DateTime.now())));
    await t.pumpAndSettle();
    expect(find.text('für dich'), findsOneWidget);

    await t.tap(find.byKey(const Key('filter_mich')));
    await t.pumpAndSettle();
    expect(find.text('Müll raus'), findsOneWidget);
    expect(find.text('Zimmer aufräumen'), findsNothing);

    // Zuweisung über „lange drücken“ ändern: für alle
    await t.longPress(find.text('Müll raus'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('fuer_alle')));
    await t.tap(find.byKey(const Key('aendern_speichern')));
    await t.pumpAndSettle();
    expect(st.items.firstWhere((i) => i.id == 'x1').assignedTo, isNull);
  });

  testWidgets('Tages- und Wochen-ToDos, Warnzeichen ab Freitag, Erinnerung am Samstag', (t) async {
    phone(t);
    final (st, backend, device) = await makeState(joined: true);
    var now = DateTime(2026, 12, 9, 9); // Mittwoch, KW 50
    st.clock = () => now;
    await t.pumpWidget(EchoTodoApp(state: st));
    await t.pumpAndSettle();
    expect(find.text('Heute (0)'), findsOneWidget);
    expect(find.text('KW 50 (0)'), findsOneWidget);

    // Wochen-ToDo anlegen
    await t.tap(find.byKey(const Key('neu')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('eingabe')), 'Auto waschen');
    await t.tap(find.byKey(const Key('neu_woche')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('hinzufuegen')));
    await t.pumpAndSettle();
    final id = st.items.single.id;
    expect(st.items.single.scope, TodoScope.week);
    expect(st.items.single.period, '2026-W50');
    expect(find.text('Auto waschen'), findsNothing, reason: 'Reiter Heute ist offen');
    await t.tap(find.text('KW 50 (1)'));
    await t.pumpAndSettle();
    expect(find.text('Auto waschen'), findsOneWidget);
    expect(find.byKey(Key('warnung_$id')), findsNothing);

    // Freitag: rotes Warnzeichen
    now = DateTime(2026, 12, 11, 8);
    st.setTodoScope(TodoScope.week);
    await t.pumpAndSettle();
    expect(find.byKey(Key('warnung_$id')), findsOneWidget);
    expect(find.text('Wochen-ToDo läuft übermorgen ab'), findsOneWidget);
    expect(device.reminders, isEmpty);

    // Samstag 10 Uhr: Erinnerung (einmal)
    now = DateTime(2026, 12, 12, 10, 5);
    backend.put(st.code!, fremd('anderes', ListKind.shop, 'Milch'));
    await t.pumpAndSettle();
    backend.put(st.code!, fremd('anderes2', ListKind.shop, 'Brot'));
    await t.pumpAndSettle();
    expect(device.reminders.map((i) => i.id), [id]);

    // Nächste Woche: überfällig, bleibt in der Wochenliste
    now = DateTime(2026, 12, 14, 9);
    st.setTodoScope(TodoScope.week);
    await t.pumpAndSettle();
    expect(find.text('KW 51 (1)'), findsOneWidget);
    expect(find.text('überfällig seit KW 50'), findsOneWidget);
  });
}
