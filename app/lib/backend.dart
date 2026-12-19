/// Speicher- und Sync-Schicht. Die App spricht nur mit [Backend]; im Betrieb ist das Firebase
/// (Firestore + anonyme Anmeldung + FCM-Themen), in Tests ein reiner Speicher-Ersatz.
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'models.dart';

abstract class Backend {
  /// Meldet das Gerät an (ohne Konto) und liefert die Geräte-ID.
  Future<String> signIn();
  Future<bool> familyExists(String code);
  Future<void> createFamily(String code, String uid);
  Stream<List<Member>> members(String code);
  Future<List<Member>> membersOnce(String code);
  Future<void> saveMember(String code, Member me);
  Future<void> removeMember(String code, String uid);
  Stream<List<Item>> items(String code);
  Future<List<Item>> itemsOnce(String code);
  Future<void> addItem(String code, Item draft);
  Future<void> editItem(String code, String id, String text);

  /// Zuweisung ändern; [checks]: Haken, die danach noch gelten.
  Future<void> assign(String code, String id, List<Member> to, {List<Member> checks = const []});

  /// Hakt ab oder nimmt den Haken raus. [countFor]: Person, deren Medaillen-Zähler sich
  /// dabei um +1 (abhaken) bzw. −1 (Haken raus) ändert; `null` = kein Zähler.
  Future<void> setDone(String code, String id, bool done, Member by, {String? countFor});

  /// ToDo für mehrere Personen: eigenen Haken setzen oder rausnehmen. Erledigt ist es erst,
  /// wenn alle Zugewiesenen abgehakt haben. [countFor] bekommt den Medaillen-Punkt (+1 / −1).
  Future<void> setCheck(String code, Item item, Member by, bool on, {String? countFor});

  /// Zeitraum eines ToDos ändern (Tag oder Woche).
  Future<void> reschedule(String code, String id, TodoScope scope, String period);

  /// Wer die Familie gegründet hat (darf Medaillen löschen).
  Future<String?> familyCreator(String code);

  /// Setzt den Medaillen-Zähler einer Person auf 0.
  Future<void> resetSolved(String code, String uid);
  Future<void> deleteItem(String code, String id);

  /// Familien-Gedächtnis für gescannte Produkte (Barcode → Name).
  Future<String?> productName(String code, String barcode);
  Future<void> saveProduct(String code, String barcode, String name);
  Future<void> subscribePush(String code);
  Future<void> unsubscribePush(String code);

  /// Feste Geburtstage der Familie.
  Stream<List<Birthday>> birthdays(String code);
  Future<void> addBirthday(String code, Birthday b);
  Future<void> deleteBirthday(String code, String id);
}

/// Firebase-Konfiguration kommt beim Bauen aus dem GitHub-Secret GOOGLE_SERVICES_JSON
/// (per --dart-define-from-file, siehe tool/firebase_defines.py).
class FirebaseConfig {
  static const apiKey = String.fromEnvironment('FB_API_KEY');
  static const appId = String.fromEnvironment('FB_APP_ID');
  static const senderId = String.fromEnvironment('FB_SENDER');
  static const projectId = String.fromEnvironment('FB_PROJECT');
  static const bucket = String.fromEnvironment('FB_BUCKET');

  static bool get isSet => apiKey.isNotEmpty && appId.isNotEmpty && projectId.isNotEmpty;

  static FirebaseOptions get options => const FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: senderId,
    projectId: projectId,
    storageBucket: bucket == '' ? null : bucket,
  );
}

/// Startet Firebase einmal pro Isolate (App, Hintergrund-Mitteilung, Hintergrund-Abgleich).
Future<bool> ensureFirebase() async {
  if (!FirebaseConfig.isSet) return false;
  if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: FirebaseConfig.options);
  return true;
}

/// FCM-Thema einer Familie.
String pushTopic(String code) => 'fam_$code';

class FirebaseBackend implements Backend {
  FirebaseFirestore get _db => FirebaseFirestore.instance;
  DocumentReference<Map<String, dynamic>> _fam(String code) => _db.collection('families').doc(code);

  @override
  Future<String> signIn() async {
    final auth = FirebaseAuth.instance;
    final u =
        auth.currentUser ??
        await auth.authStateChanges().first.timeout(const Duration(seconds: 3), onTimeout: () => null);
    if (u != null) return u.uid;
    final cred = await auth.signInAnonymously();
    return cred.user!.uid;
  }

  @override
  Future<bool> familyExists(String code) async => (await _fam(code).get()).exists;

  @override
  Future<void> createFamily(String code, String uid) =>
      _fam(code).set({'createdBy': uid, 'createdAt': FieldValue.serverTimestamp()});

  List<Member> _members(QuerySnapshot<Map<String, dynamic>> s) =>
      s.docs.map((d) => Member.fromMap(d.id, d.data())).toList();

  @override
  Stream<List<Member>> members(String code) => _fam(code).collection('members').snapshots().map(_members);

  @override
  Future<List<Member>> membersOnce(String code) async => _members(await _fam(code).collection('members').get());

  @override
  Future<void> saveMember(String code, Member me) => _fam(code).collection('members').doc(me.uid).set({
    ...me.toMap(),
    'seen': FieldValue.serverTimestamp(),
  }, SetOptions(merge: true));

  @override
  Future<void> removeMember(String code, String uid) => _fam(code).collection('members').doc(uid).delete();

  List<Item> _items(QuerySnapshot<Map<String, dynamic>> s) => s.docs.map((d) => Item.fromMap(d.id, d.data())).toList();

  @override
  Stream<List<Item>> items(String code) => _fam(code).collection('items').snapshots().map(_items);

  @override
  Future<List<Item>> itemsOnce(String code) async => _items(await _fam(code).collection('items').get());

  @override
  Future<void> addItem(String code, Item draft) =>
      _fam(code).collection('items').add({...draft.toNewMap(), 'createdAt': FieldValue.serverTimestamp()});

  @override
  Future<void> editItem(String code, String id, String text) =>
      _fam(code).collection('items').doc(id).update({'text': text});

  @override
  Future<void> assign(String code, String id, List<Member> to, {List<Member> checks = const []}) =>
      _fam(code).collection('items').doc(id).update({
        'assignees': assigneesToList(to),
        'checks': checksToMap(checks),
        'assignedTo': FieldValue.delete(),
        'assignedName': FieldValue.delete(),
        'assignedColor': FieldValue.delete(),
      });

  @override
  Future<void> reschedule(String code, String id, TodoScope scope, String period) =>
      _fam(code).collection('items').doc(id).update({'scope': scope.id, 'period': period});

  @override
  Future<void> setCheck(String code, Item item, Member by, bool on, {String? countFor}) async {
    final ref = _fam(code).collection('items').doc(item.id);
    Map<String, dynamic> change(Item i) {
      final (checks, done) = applyCheck(i, by, on);
      return {
        'checks': checksToMap(checks),
        if (done != i.done)
          ...(done
              ? {
                  'done': true,
                  'doneBy': by.uid,
                  'doneByName': by.name,
                  'doneColor': by.color,
                  'doneAt': FieldValue.serverTimestamp(),
                }
              : {'done': false, 'doneBy': null, 'doneByName': null, 'doneColor': null, 'doneAt': null}),
      };
    }

    try {
      // Als Transaktion: haken zwei Personen gleichzeitig ab, geht kein Haken verloren.
      await FirebaseFirestore.instance
          .runTransaction((tx) async {
            final data = (await tx.get(ref)).data();
            if (data != null) tx.update(ref, change(Item.fromMap(item.id, data)));
          })
          .timeout(const Duration(seconds: 8));
    } catch (e) {
      // Ohne Netz geht keine Transaktion: dann mit dem Stand auf dem Handy (wird später übertragen).
      debugPrint('Abhaken ohne Transaktion: $e');
      unawaited(ref.update(change(item)).catchError((Object e) => debugPrint('Abhaken: $e')));
    }
    await _countSolved(code, countFor, on);
  }

  Future<void> _countSolved(String code, String? countFor, bool up) async {
    if (countFor == null) return;
    // Getrennt vom Haken: Fehlt die neue Firebase-Regel noch, funktioniert das Abhaken trotzdem.
    try {
      await _fam(code).collection('members').doc(countFor).update({'solved': FieldValue.increment(up ? 1 : -1)});
    } catch (e) {
      debugPrint('Medaillen-Zähler: $e');
    }
  }

  @override
  Future<void> setDone(String code, String id, bool done, Member by, {String? countFor}) async {
    await _fam(code)
        .collection('items')
        .doc(id)
        .update(
          done
              ? {
                  'done': true,
                  'doneBy': by.uid,
                  'doneByName': by.name,
                  'doneColor': by.color,
                  'doneAt': FieldValue.serverTimestamp(),
                }
              : {
                  'done': false,
                  'doneBy': null,
                  'doneByName': null,
                  'doneColor': null,
                  'doneAt': null,
                  'checks': <String, dynamic>{},
                },
        );
    await _countSolved(code, countFor, done);
  }

  @override
  Future<String?> familyCreator(String code) async => (await _fam(code).get()).data()?['createdBy'] as String?;

  @override
  Future<void> resetSolved(String code, String uid) => _fam(code).collection('members').doc(uid).update({'solved': 0});

  @override
  Future<void> deleteItem(String code, String id) => _fam(code).collection('items').doc(id).delete();

  @override
  Future<String?> productName(String code, String barcode) async =>
      (await _fam(code).collection('products').doc(barcode).get()).data()?['name'] as String?;

  @override
  Future<void> saveProduct(String code, String barcode, String name) =>
      _fam(code).collection('products').doc(barcode).set({'name': name, 'savedAt': FieldValue.serverTimestamp()});

  @override
  Future<void> subscribePush(String code) => FirebaseMessaging.instance.subscribeToTopic(pushTopic(code));

  @override
  Future<void> unsubscribePush(String code) => FirebaseMessaging.instance.unsubscribeFromTopic(pushTopic(code));

  @override
  Stream<List<Birthday>> birthdays(String code) => _fam(
    code,
  ).collection('birthdays').snapshots().map((s) => [for (final d in s.docs) ?Birthday.fromMap(d.id, d.data())]);

  @override
  Future<void> addBirthday(String code, Birthday b) => _fam(code).collection('birthdays').add(b.toMap());

  @override
  Future<void> deleteBirthday(String code, String id) => _fam(code).collection('birthdays').doc(id).delete();
}

/// Speicher-Ersatz ohne Netz: für Tests und die Vorschau ohne Firebase-Konfiguration.
class MemoryBackend implements Backend {
  final String uid;
  final _families = <String, String>{};
  final _members = <String, Map<String, Member>>{};
  final _items = <String, Map<String, Item>>{};
  final _memberCtl = StreamController<String>.broadcast();
  final _itemCtl = StreamController<String>.broadcast();
  final subscribed = <String>{};
  var _next = 0;

  MemoryBackend({this.uid = 'ich'});

  @override
  Future<String> signIn() async => uid;

  @override
  Future<bool> familyExists(String code) async => _families.containsKey(code);

  @override
  Future<void> createFamily(String code, String uid) async => _families[code] = uid;

  @override
  Future<String?> familyCreator(String code) async => _families[code];

  @override
  Future<void> resetSolved(String code, String uid) async => _count(code, uid, null);

  /// Ändert den Zähler um [delta] (`null` = auf 0 setzen); wie in Firestore nur bei vorhandenem Mitglied.
  void _count(String code, String uid, int? delta) {
    final m = _members[code]?[uid];
    if (m == null) return;
    _members[code]![uid] = m.copyWith(solved: delta == null ? 0 : m.solved + delta);
    _memberCtl.add(code);
  }

  List<Member> _m(String code) => (_members[code] ?? {}).values.toList();
  List<Item> _i(String code) => (_items[code] ?? {}).values.toList();

  Stream<T> _watch<T>(StreamController<String> ctl, String code, T Function() read) {
    late StreamController<T> out;
    StreamSubscription<String>? sub;
    out = StreamController<T>(
      onListen: () {
        out.add(read());
        sub = ctl.stream.where((c) => c == code).listen((_) => out.add(read()));
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Stream<List<Member>> members(String code) => _watch(_memberCtl, code, () => _m(code));

  @override
  Future<List<Member>> membersOnce(String code) async => _m(code);

  @override
  Future<void> saveMember(String code, Member me) async {
    // Wie set(merge): Zähler bleibt erhalten.
    final old = _members[code]?[me.uid];
    (_members[code] ??= {})[me.uid] = me.copyWith(solved: old?.solved ?? me.solved);
    _memberCtl.add(code);
  }

  @override
  Future<void> removeMember(String code, String uid) async {
    _members[code]?.remove(uid);
    _memberCtl.add(code);
  }

  @override
  Stream<List<Item>> items(String code) => _watch(_itemCtl, code, () => _i(code));

  @override
  Future<List<Item>> itemsOnce(String code) async => _i(code);

  /// Für Tests: Eintrag mit fester Zeit, z. B. von einem anderen Familienmitglied.
  void put(String code, Item item) {
    (_items[code] ??= {})[item.id] = item;
    _itemCtl.add(code);
  }

  @override
  Future<void> addItem(String code, Item d) async => put(
    code,
    Item(
      id: 'i${_next++}',
      list: d.list,
      text: d.text,
      createdBy: d.createdBy,
      createdByName: d.createdByName,
      createdColor: d.createdColor,
      createdAt: DateTime.now(),
      assignees: d.assignees,
      scope: d.scope,
      period: d.period,
    ),
  );

  Item _copy(
    Item o, {
    String? text,
    bool? done,
    Member? by,
    List<Member>? to,
    List<Member>? checks,
    TodoScope? scope,
    String? period,
  }) => Item(
    id: o.id,
    list: o.list,
    text: text ?? o.text,
    createdBy: o.createdBy,
    createdByName: o.createdByName,
    createdColor: o.createdColor,
    createdAt: o.createdAt,
    done: done ?? o.done,
    doneBy: done == null ? o.doneBy : (done ? by?.uid : null),
    doneByName: done == null ? o.doneByName : (done ? by?.name : null),
    doneColor: done == null ? o.doneColor : (done ? by?.color : null),
    doneAt: done == null ? o.doneAt : (done ? DateTime.now() : null),
    assignees: to ?? o.assignees,
    checks: checks ?? (done == false ? const [] : o.checks),
    scope: scope ?? o.scope,
    period: period ?? o.period,
  );

  @override
  Future<void> assign(String code, String id, List<Member> to, {List<Member> checks = const []}) async {
    final o = _items[code]?[id];
    if (o != null) put(code, _copy(o, to: to, checks: checks));
  }

  @override
  Future<void> reschedule(String code, String id, TodoScope scope, String period) async {
    final o = _items[code]?[id];
    if (o != null) put(code, _copy(o, scope: scope, period: period));
  }

  @override
  Future<void> setCheck(String code, Item item, Member by, bool on, {String? countFor}) async {
    final o = _items[code]?[item.id];
    if (o == null) return;
    final (checks, done) = applyCheck(o, by, on);
    final n = done == o.done ? _copy(o, checks: checks) : _copy(o, done: done, by: by, checks: checks);
    put(code, n);
    if (countFor != null) _count(code, countFor, on ? 1 : -1);
  }

  @override
  Future<void> editItem(String code, String id, String text) async {
    final o = _items[code]?[id];
    if (o != null) put(code, _copy(o, text: text));
  }

  @override
  Future<void> setDone(String code, String id, bool done, Member by, {String? countFor}) async {
    final o = _items[code]?[id];
    if (o == null) return;
    put(code, _copy(o, done: done, by: by));
    if (countFor != null) _count(code, countFor, done ? 1 : -1);
  }

  @override
  Future<void> deleteItem(String code, String id) async {
    _items[code]?.remove(id);
    _itemCtl.add(code);
  }

  final products = <String, Map<String, String>>{};

  @override
  Future<String?> productName(String code, String barcode) async => products[code]?[barcode];

  @override
  Future<void> saveProduct(String code, String barcode, String name) async => (products[code] ??= {})[barcode] = name;

  @override
  Future<void> subscribePush(String code) async => subscribed.add(code);

  @override
  Future<void> unsubscribePush(String code) async => subscribed.remove(code);

  final _birthdays = <String, Map<String, Birthday>>{};
  final _birthdayCtl = StreamController<String>.broadcast();

  @override
  Stream<List<Birthday>> birthdays(String code) =>
      _watch(_birthdayCtl, code, () => (_birthdays[code] ?? {}).values.toList());

  @override
  Future<void> addBirthday(String code, Birthday b) async {
    final id = 'b${_next++}';
    (_birthdays[code] ??= {})[id] = Birthday(id: id, name: b.name, year: b.year, month: b.month, day: b.day);
    _birthdayCtl.add(code);
  }

  @override
  Future<void> deleteBirthday(String code, String id) async {
    _birthdays[code]?.remove(id);
    _birthdayCtl.add(code);
  }
}
