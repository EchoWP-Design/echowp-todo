import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';

/// Ein anstehender Geburtstag in den Hinweisen: „Wann – Name – Alter“.
class BirthdayTile extends StatelessWidget {
  final BirthdayHint hint;
  const BirthdayTile({super.key, required this.hint});

  @override
  Widget build(BuildContext context) {
    final today = hint.daysLeft == 0;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 6, color: echoYellow),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Row(
                  children: [
                    Icon(today ? Icons.celebration : Icons.cake_outlined, color: echoYellow, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        birthdayLine(hint),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: today ? FontWeight.w900 : FontWeight.w700,
                          color: today ? echoYellow : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Feste Geburtstage der Familie eintragen und löschen.
class BirthdaysScreen extends StatelessWidget {
  const BirthdaysScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final now = st.clock();
    final list = [...st.birthdays]
      ..sort((a, b) {
        final c = (a.month * 100 + a.day).compareTo(b.month * 100 + b.day);
        return c != 0 ? c : a.name.compareTo(b.name);
      });
    return Scaffold(
      appBar: AppBar(
        title: const Text('Geburtstage'),
        actions: [
          IconButton(
            key: const Key('geburtstage_liste'),
            tooltip: 'Liste einfügen',
            icon: const Icon(Icons.playlist_add),
            onPressed: () => _paste(context, st),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('geburtstag_neu'),
        tooltip: 'Geburtstag eintragen',
        onPressed: () => _add(context, st),
        child: const Icon(Icons.add),
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 96),
        children: [
          if (st.birthdayError != null)
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: Text(
                'Geburtstage konnten nicht geladen werden. Bitte die neuen Firestore-Regeln in der Firebase-Konsole veröffentlichen.',
                style: TextStyle(color: Color(0xFFFF5A5F), fontWeight: FontWeight.w700),
              ),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text(
              'Geburtstage stehen ab 7 Tage vorher in den Hinweisen und verschwinden am Tag danach von selbst.',
              style: TextStyle(color: echoMuted),
            ),
          ),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Noch keine Geburtstage. Mit + einzeln eintragen oder oben rechts eine ganze Liste einfügen.',
                style: TextStyle(color: echoMuted),
              ),
            ),
          for (final b in list)
            Card(
              key: ValueKey('geb_${b.id}'),
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: ListTile(
                leading: const Icon(Icons.cake_outlined, color: echoYellow),
                title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${b.dateText} · wird ${ageText(birthdayIn(b, _nextYear(b, now)).year - b.year)}'),
                trailing: IconButton(
                  key: Key('geburtstag_loeschen_${b.id}'),
                  tooltip: 'Löschen',
                  icon: const Icon(Icons.delete_outline, color: echoMuted),
                  onPressed: () => _delete(context, st, b),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Jahr des nächsten Geburtstags (heute zählt noch).
  static int _nextYear(Birthday b, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return birthdayIn(b, now.year).isBefore(today) ? now.year + 1 : now.year;
  }

  Future<void> _delete(BuildContext context, AppState st, Birthday b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: echoSurface,
        title: Text('${b.name} löschen?'),
        content: Text('Der Geburtstag (${b.dateText}) wird für die ganze Familie entfernt.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok == true) await st.deleteBirthday(b);
  }

  Future<void> _add(BuildContext context, AppState st) async {
    final nameCtl = TextEditingController();
    final dateCtl = TextEditingController();
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: echoSurface,
        title: const Text('Geburtstag eintragen'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('geb_name'),
              controller: nameCtl,
              autofocus: true,
              maxLength: 30,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            TextField(
              key: const Key('geb_datum'),
              controller: dateCtl,
              keyboardType: TextInputType.datetime,
              decoration: const InputDecoration(labelText: 'Geburtstag', hintText: 'TT.MM.JJJJ, z. B. 09.03.1979'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('geb_speichern'),
            onPressed: () => Navigator.pop(ctx, (nameCtl.text, dateCtl.text)),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    if (result == null) return;
    final (ok, _) = parseBirthdays('${result.$1.trim()} ${result.$2.trim()}');
    if (ok.length != 1 || result.$1.trim().isEmpty) {
      if (context.mounted) _snack(context, 'Bitte Name und Datum als TT.MM.JJJJ eingeben.');
      return;
    }
    final n = await st.addBirthdays(ok);
    if (context.mounted && n == 0) _snack(context, 'Diesen Geburtstag gibt es schon.');
  }

  Future<void> _paste(BuildContext context, AppState st) async {
    final ctl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: echoSurface,
        title: const Text('Liste einfügen'),
        content: TextField(
          key: const Key('geb_liste_text'),
          controller: ctl,
          autofocus: true,
          minLines: 4,
          maxLines: 10,
          decoration: const InputDecoration(
            hintText: 'Je Person Name und Datum, z. B.\nJan 09.03.1979, Oma Monika 21.02.1954',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('geb_liste_speichern'),
            onPressed: () => Navigator.pop(ctx, ctl.text),
            child: const Text('Eintragen'),
          ),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    final (ok, bad) = parseBirthdays(text);
    final n = await st.addBirthdays(ok);
    if (!context.mounted) return;
    final msg = StringBuffer('$n ${n == 1 ? 'Geburtstag' : 'Geburtstage'} eingetragen');
    if (bad.isNotEmpty) msg.write('. Nicht erkannt: ${bad.join(', ')}');
    _snack(context, msg.toString());
  }

  static void _snack(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}
