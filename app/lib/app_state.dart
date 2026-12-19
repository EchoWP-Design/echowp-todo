/// Zustand der App: Familie, Mitglieder, Einträge, Plaketten.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backend.dart';
import 'focus_timer.dart';
import 'models.dart';
import 'products.dart';
import 'updater.dart';
import 'services.dart';

class AppState extends ChangeNotifier {
  final Backend backend;
  final DeviceServices device;
  final SharedPreferences prefs;

  AppState({required this.backend, required this.device, required this.prefs, ProductLookup? lookup})
    : lookup = lookup ?? ProductLookup();

  /// Produktsuche im Internet (für Tests austauschbar).
  final ProductLookup lookup;

  /// Update-Suche (für Tests austauschbar) und eigene Build-Nummer (0 = Entwicklungsversion).
  Updater updater = Updater();
  int build = appBuild;

  /// Kamera-Scanner; in Tests ersetzt (null = echte Kamera).
  Future<String?> Function(BuildContext context)? barcodeScanner;

  /// Fokus-Timer (eigener Notifier, damit nicht die ganze App jede Sekunde neu zeichnet).
  late final FocusTimer focus = FocusTimer(prefs: prefs, device: device, clock: () => clock());

  String? uid;
  String? code;
  List<Member> members = const [];
  List<Item> items = const [];

  /// Feste Geburtstage der Familie; [birthdayError]: Laden ging nicht (z. B. Firestore-Regeln fehlen).
  List<Birthday> birthdays = const [];
  String? birthdayError;
  bool loading = true;

  /// Gerade gegründete Familie: Startseite zeigt einmal den Code zum Teilen.
  String? justCreated;
  String? error;

  /// Aktuell sichtbarer Reiter (für „gesehen“ und Plaketten).
  ListKind current = ListKind.todo;
  bool _foreground = true;

  /// Einträge, die beim Öffnen des Reiters neu waren (Markierung „NEU“ bis zum nächsten Öffnen).
  final Map<ListKind, DateTime?> _prevSeen = {};

  StreamSubscription<List<Member>>? _memberSub;
  StreamSubscription<List<Item>>? _itemSub;
  StreamSubscription<List<Birthday>>? _birthdaySub;

  /// Weckt die App, wenn das nächste erledigte ToDo verschwinden soll.
  Timer? _sweepTimer;
  final Set<String> _sweeping = {};

  bool get joined => code != null && me != null;

  Member? get me {
    final u = uid;
    if (u == null) return null;
    for (final m in members) {
      if (m.uid == u) return m;
    }
    // Noch nicht vom Server zurück: lokale Angaben verwenden.
    final n = prefs.getString(Keys.name);
    final c = prefs.getInt(Keys.color);
    return (code != null && n != null && c != null) ? Member(uid: u, name: n, color: c) : null;
  }

  Member? memberById(String id) {
    for (final m in members) {
      if (m.uid == id) return m;
    }
    return null;
  }

  /// Farbe einer Person: aktuelle Farbe aus der Mitgliederliste, sonst die beim Eintrag gespeicherte.
  int colorOf(String uid, int fallback) => memberById(uid)?.color ?? fallback;

  DateTime? lastSeen(ListKind l) => DateTime.tryParse(prefs.getString(Keys.seen(l)) ?? '');

  int badge(ListKind l) => (uid == null || (l == current && _foreground)) ? 0 : newCount(items, l, uid!, lastSeen(l));

  bool isNew(Item i) {
    final prev = _prevSeen[i.list];
    return !i.done && i.createdBy != uid && prev != null && i.createdOrNow.isAfter(prev);
  }

  bool notifyEnabled(ListKind l) => prefs.getBool(Keys.notify(l)) ?? true;

  Future<void> setNotify(ListKind l, bool on) async {
    await prefs.setBool(Keys.notify(l), on);
    notifyListeners();
  }

  List<Item> listItems(ListKind l) => sortedItems(items, l);

  Future<void> start() async {
    try {
      await device.init();
      uid = await backend.signIn();
      await prefs.setString(Keys.uid, uid!);
      code = prefs.getString(Keys.code);
      if (code != null) await _listen();
      focus.resume();
    } catch (e) {
      error = 'Verbindung fehlgeschlagen: $e';
    }
    loading = false;
    notifyListeners();
  }

  Future<void> _listen() async {
    await _memberSub?.cancel();
    await _itemSub?.cancel();
    await _birthdaySub?.cancel();
    final c = code!;
    _memberSub = backend.members(c).listen((m) {
      members = m;
      notifyListeners();
    }, onError: (Object e) => _fail(e));
    _itemSub = backend.items(c).listen(_onItems, onError: (Object e) => _fail(e));
    // Eigener Kanal: ein Fehler hier (z. B. alte Firestore-Regeln) stört die Listen nicht.
    _birthdaySub = backend
        .birthdays(c)
        .listen(
          (b) {
            birthdays = b;
            birthdayError = null;
            notifyListeners();
          },
          onError: (Object e) {
            birthdayError = '$e';
            notifyListeners();
          },
        );
    _markSeen(current);
    unawaited(_loadCreator());
  }

  void _fail(Object e) {
    error = 'Sync-Fehler: $e';
    notifyListeners();
  }

  void _onItems(List<Item> list) {
    items = list;
    error = null;
    // Was die App gerade zeigt, gilt als gesehen und braucht keine Mitteilung mehr.
    final notified = (prefs.getStringList(Keys.notified) ?? const []).toSet();
    final fresh = itemsToNotify(list, uid ?? '', notified, DateTime.tryParse(prefs.getString(Keys.joinedAt) ?? ''));
    if (fresh.isNotEmpty) {
      if (!_foreground) {
        device.showNewItems(fresh.where((i) => notifyEnabled(i.list)).toList(), myUid: uid);
      }
      prefs.setStringList(Keys.notified, rememberNotified(notified, fresh.map((i) => i.id)).toList());
    }
    if (_foreground) _markSeen(current, keepPrev: true);
    _checkReminders();
    _sweepDone();
    device.updateWidgets(list);
    notifyListeners();
  }

  /// Erledigte ToDos (alle Haken dran) nach [autoDeleteAfter] löschen. Das darf jedes Handy
  /// (Firestore-Regel: erledigte ToDos darf jedes Mitglied löschen); doppelt löschen schadet nicht.
  void _sweepDone() {
    _sweepTimer?.cancel();
    final c = code;
    if (c == null) return;
    final now = clock();
    for (final i in autoDeletable(items, now)) {
      if (!_sweeping.add(i.id)) continue;
      backend
          .deleteItem(c, i.id)
          .catchError((Object e) => debugPrint('Aufräumen: $e'))
          .whenComplete(() => _sweeping.remove(i.id));
    }
    final next = nextAutoDelete(items.where((i) => !_sweeping.contains(i.id)));
    if (next != null) {
      final wait = next.difference(now);
      _sweepTimer = Timer(wait.isNegative ? const Duration(seconds: 1) : wait + const Duration(seconds: 1), _sweepDone);
    }
  }

  void _checkReminders() {
    final u = uid;
    if (u == null) return;
    final now = clock();
    final reminded = (prefs.getStringList(Keys.reminded) ?? const []).toSet();
    final due = remindersDue(items, u, reminded, now);
    if (due.isEmpty) return;
    device.showReminders(due);
    prefs.setStringList(Keys.reminded, rememberNotified(reminded, due.map((i) => reminderKey(i, now))).toList());
  }

  void _markSeen(ListKind l, {bool keepPrev = false}) {
    if (!keepPrev || !_prevSeen.containsKey(l)) _prevSeen[l] = lastSeen(l);
    prefs.setString(Keys.seen(l), DateTime.now().toIso8601String());
  }

  void selectTab(ListKind l) {
    if (l == current) return;
    current = l;
    _markSeen(l);
    notifyListeners();
  }

  void setForeground(bool fg) {
    if (fg == _foreground) return;
    _foreground = fg;
    if (fg) _markSeen(current);
    notifyListeners();
  }

  // ---------- Familie ----------

  /// Neue Familie gründen; liefert den Familiencode.
  Future<String> createFamily(String name, int color) async {
    final u = uid ?? await backend.signIn();
    uid = u;
    String c;
    var tries = 0;
    do {
      c = newFamilyCode();
    } while (await backend.familyExists(c) && ++tries < 5);
    await backend.createFamily(c, u);
    justCreated = c;
    await _enter(c, name, color);
    return c;
  }

  /// Prüft einen Code und liefert die vorhandenen Mitglieder (für die Farbwahl), sonst `null`.
  Future<List<Member>?> checkCode(String input) async {
    final c = normalizeCode(input);
    if (!isValidCode(c)) return null;
    uid ??= await backend.signIn();
    if (!await backend.familyExists(c)) return null;
    return backend.membersOnce(c);
  }

  Future<void> joinFamily(String input, String name, int color) => _enter(normalizeCode(input), name, color);

  Future<void> _enter(String c, String name, int color) async {
    final u = uid ?? await backend.signIn();
    uid = u;
    final me = Member(uid: u, name: name.trim(), color: color);
    await backend.saveMember(c, me);
    code = c;
    await prefs.setString(Keys.code, c);
    await prefs.setString(Keys.name, me.name);
    await prefs.setInt(Keys.color, color);
    await prefs.setString(Keys.joinedAt, DateTime.now().toIso8601String());
    for (final l in ListKind.values) {
      await prefs.setString(Keys.seen(l), DateTime.now().toIso8601String());
    }
    members = [...members.where((m) => m.uid != u), me];
    notifyListeners();
    await _listen();
    try {
      await device.requestPermission();
      await backend.subscribePush(c);
      await device.startBackgroundSync();
    } catch (e) {
      debugPrint('Push-Anmeldung: $e');
    }
  }

  Future<void> updateMe(String name, int color) async {
    final c = code, u = uid;
    if (c == null || u == null) return;
    final me = Member(uid: u, name: name.trim(), color: color, solved: memberById(u)?.solved ?? 0);
    await prefs.setString(Keys.name, me.name);
    await prefs.setInt(Keys.color, color);
    members = [...members.where((m) => m.uid != u), me];
    notifyListeners();
    await backend.saveMember(c, me);
  }

  Future<void> leaveFamily() async {
    final c = code, u = uid;
    if (c == null) return;
    unawaited(_memberSub?.cancel());
    unawaited(_itemSub?.cancel());
    unawaited(_birthdaySub?.cancel());
    _memberSub = null;
    _itemSub = null;
    _birthdaySub = null;
    _sweepTimer?.cancel();
    try {
      await backend.unsubscribePush(c);
      if (u != null) await backend.removeMember(c, u);
    } catch (e) {
      debugPrint('Austritt: $e');
    }
    await device.stopBackgroundSync();
    for (final k in [Keys.code, Keys.joinedAt, Keys.notified]) {
      await prefs.remove(k);
    }
    code = null;
    creator = null;
    members = const [];
    items = const [];
    birthdays = const [];
    birthdayError = null;
    await device.updateWidgets(const [], joined: false);
    notifyListeners();
  }

  // ---------- Einträge ----------

  /// Uhr (für Tests austauschbar).
  DateTime Function() clock = DateTime.now;

  /// ToDo-Filter „Für mich“ (mir zugewiesen oder für alle).
  bool onlyMine = false;

  void setOnlyMine(bool v) {
    onlyMine = v;
    notifyListeners();
  }

  /// Einkaufsliste bzw. ein ToDo-Bereich der Übersicht (mit Filter „Für mich“).
  List<Item> visibleItems(ListKind l) => listItems(l);

  List<Item> visibleUpcoming() {
    final all = upcomingTodos(items, clock());
    return (onlyMine && uid != null) ? all.where((i) => isForMe(i, uid!)).toList() : all;
  }

  List<Item> visibleTodos(TodoScope scope) {
    final all = todosFor(items, scope, clock());
    return (onlyMine && uid != null) ? all.where((i) => isForMe(i, uid!)).toList() : all;
  }

  /// Zuweisung ändern. Haken von Personen, die nicht mehr zuständig sind, fallen weg; haben danach
  /// alle Zuständigen abgehakt, ist das ToDo erledigt.
  Future<void> assign(Item i, List<Member> to) async {
    final c = code;
    if (c == null) return;
    final checks = checksAfterAssign(i, to);
    await backend.assign(c, i.id, to, checks: checks);
    if (!i.done && checks.isNotEmpty && allChecked(to, checks)) {
      // Punkte haben die Personen schon beim eigenen Haken bekommen.
      await backend.setDone(c, i.id, true, checks.last);
    }
  }

  /// Eintrag bearbeiten (langes Drücken): Text, Zuweisung und Zeitraum.
  /// [scope] `null` = Zeitraum bleibt, sonst Tag in [dayOffset] Tagen bzw. diese Woche.
  Future<void> save(Item i, String text, List<Member> assignees, {TodoScope? scope, int dayOffset = 0}) async {
    final c = code;
    if (c == null || !canEdit(i, uid)) return;
    final t = text.trim();
    if (t.isNotEmpty && t != i.text) await backend.editItem(c, i.id, t);
    if (i.list != ListKind.todo) return;
    final before = i.assignees.map((m) => m.uid).toSet();
    final after = assignees.map((m) => m.uid).toSet();
    if (before.length != after.length || !before.containsAll(after)) await assign(i, assignees);
    if (scope != null) {
      final now = clock();
      final period = scope == TodoScope.day ? dayKey(dayIn(now, dayOffset.clamp(0, maxDayOffset))) : weekKey(now);
      if (scope != i.scope || period != i.periodKey) await backend.reschedule(c, i.id, scope, period);
    }
  }

  Future<void> add(
    ListKind l,
    String text, {
    List<Member> assignees = const [],
    TodoScope scope = TodoScope.day,
    int dayOffset = 0,
  }) async {
    final sc = scope;
    final now = scope == TodoScope.day ? dayIn(clock(), dayOffset.clamp(0, maxDayOffset)) : clock();
    final t = text.trim();
    final m = me, c = code;
    if (t.isEmpty || m == null || c == null) return;
    await backend.addItem(
      c,
      Item(
        id: '',
        list: l,
        text: t,
        createdBy: m.uid,
        createdByName: m.name,
        createdColor: m.color,
        assignees: l == ListKind.todo ? assignees : const [],
        scope: sc,
        period: sc == TodoScope.day ? dayKey(now) : weekKey(now),
      ),
    );
  }

  /// Hakt ab bzw. nimmt den Haken raus. Bei ToDos zählt das Abhaken für die Medaillen der
  /// Person, die abhakt; wird der Haken wieder rausgenommen, verliert die Person, die
  /// abgehakt hatte, den Punkt wieder. Liefert eine neu erreichte eigene Medaille.
  Future<Medal?> toggle(Item i) async {
    final m = me, c = code;
    if (m == null || c == null) return null;
    if (usesChecks(i)) {
      // ToDo für mehrere: jede zugewiesene Person hakt ihren Teil selbst ab.
      if (!isAssignedTo(i, m.uid)) return null;
      final on = !hasChecked(i, m.uid);
      final countFor = memberById(m.uid) != null ? m.uid : null;
      final before = memberById(m.uid)?.solved ?? 0;
      await backend.setCheck(c, i, m, on, countFor: countFor);
      return (on && countFor != null) ? medalReached(before, before + 1) : null;
    }
    final done = !i.done;
    String? countFor;
    if (countsForMedals(i)) {
      final who = done ? m.uid : i.doneBy;
      // Nur für Personen, die noch in der Familie sind (sonst schlägt die Änderung fehl).
      if (who != null && memberById(who) != null) countFor = who;
    }
    final before = memberById(m.uid)?.solved ?? 0;
    await backend.setDone(c, i.id, done, m, countFor: countFor);
    return (done && countFor == m.uid) ? medalReached(before, before + 1) : null;
  }

  // ---------- Medaillen ----------

  /// Gründer der Familie (darf Medaillen löschen).
  String? creator;

  bool get isCreator => uid != null && creator == uid;

  Future<void> _loadCreator() async {
    final c = code;
    if (c == null) return;
    try {
      creator = await backend.familyCreator(c);
      notifyListeners();
    } catch (e) {
      debugPrint('Gründer: $e');
    }
  }

  /// Medaillen einer Person löschen (nur Gründer).
  Future<void> resetMedals(String memberUid) async {
    final c = code;
    if (c == null || !isCreator) return;
    await backend.resetSolved(c, memberUid);
  }

  /// Medaillen aller Familienmitglieder löschen (nur Gründer).
  Future<void> resetAllMedals() async {
    for (final m in members.where((m) => m.solved != 0).toList()) {
      await resetMedals(m.uid);
    }
  }

  // ---------- Barcode ----------

  /// Name zum Barcode: was die Familie schon kennt, sonst aus der Produktdatenbank.
  Future<String?> productFor(String barcode) async {
    final c = code;
    if (c != null) {
      try {
        final known = await backend.productName(c, barcode);
        if (known != null && known.trim().isNotEmpty) return known;
      } catch (e) {
        debugPrint('Produkt-Gedächtnis: $e');
      }
    }
    return lookup.name(barcode);
  }

  /// Gescanntes Produkt mit Anzahl eintragen und den Namen für die Familie merken.
  Future<void> addScanned(String barcode, String name, int qty) async {
    final c = code, n = name.trim();
    if (c == null || n.isEmpty) return;
    await add(ListKind.shop, withQuantity(qty, n));
    try {
      if (await backend.productName(c, barcode) != n) await backend.saveProduct(c, barcode, n);
    } catch (e) {
      debugPrint('Produkt merken: $e');
    }
  }

  Future<void> edit(Item i, String text) async {
    final c = code;
    if (c == null || text.trim().isEmpty || !canEdit(i, uid)) return;
    await backend.editItem(c, i.id, text.trim());
  }

  Future<void> delete(Item i) async {
    final c = code;
    if (c == null || !canDelete(i, uid)) return;
    await backend.deleteItem(c, i.id);
  }

  /// Geburtstage, die gerade (bis 7 Tage voraus) in den Hinweisen stehen.
  List<BirthdayHint> get birthdayHints => upcomingBirthdays(birthdays, clock());

  /// Trägt Geburtstage ein; schon vorhandene (gleicher Name und Tag) werden übersprungen.
  /// Liefert die Zahl der neu eingetragenen.
  Future<int> addBirthdays(Iterable<Birthday> list) async {
    final c = code;
    if (c == null) return 0;
    final known = {for (final b in birthdays) '${b.name.toLowerCase()}|${b.dateText}'};
    var n = 0;
    for (final b in list) {
      if (!known.add('${b.name.toLowerCase()}|${b.dateText}')) continue;
      await backend.addBirthday(c, b);
      n++;
    }
    return n;
  }

  Future<void> deleteBirthday(Birthday b) async {
    final c = code;
    if (c == null) return;
    await backend.deleteBirthday(c, b.id);
  }

  Future<int> deleteDone(ListKind l) async {
    final c = code;
    if (c == null) return 0;
    final done = items.where((i) => i.list == l && i.done).toList();
    for (final i in done) {
      await backend.deleteItem(c, i.id);
    }
    return done.length;
  }

  @override
  void dispose() {
    _sweepTimer?.cancel();
    focus.dispose();
    _memberSub?.cancel();
    _itemSub?.cancel();
    _birthdaySub?.cancel();
    super.dispose();
  }
}
