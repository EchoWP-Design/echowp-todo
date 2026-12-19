/// „Neu in dieser Version“: wird nach jedem Update einmal angezeigt,
/// bei der Erstinstallation die letzten drei Versionen.
/// Neue Version: oben einen Eintrag ergänzen (Test prüft, dass er zu appVersion passt).
library;

class ChangelogEntry {
  final String version;
  final List<String> items;
  const ChangelogEntry(this.version, this.items);
}

const changelog = [
  ChangelogEntry('1.11.0', [
    'ToDos kann nur noch die Person löschen, die sie erstellt hat – so wird nichts aus Versehen gelöscht',
    'Erledigte ToDos (alle Haken dran) verschwinden nach 30 Sekunden von selbst, bis dahin geht „Rückgängig“',
  ]),
  ChangelogEntry('1.10.0', [
    'ToDos für mehrere Personen: jede Person hakt ihren Teil selbst ab, erledigt ist es erst, wenn alle abgehakt haben',
    'Auf der Karte steht, wer schon fertig ist (✓ am Namen) und z. B. „1 von 2 abgehakt“',
    'Lange auf einen Eintrag drücken: er öffnet sich zum Bearbeiten, mit Text, „Bis wann?“, „Für wen?“ und Löschen',
  ]),
  ChangelogEntry('1.9.0', [
    'Geburtstage in den Hinweisen: 7 Tage vorher erscheint „Wann – Name – Alter“, am Tag danach verschwindet er von selbst',
    'Geburtstage eintragen: Reiter „Hinweise“ → unten „Geburtstage“, einzeln oder als ganze Liste',
  ]),
  ChangelogEntry('1.8.0', [
    'ToDos für einen frei wählbaren Tag: „Bis wann?“ → „oder an einem Tag“, z. B. „Sa. 19.12.“',
    'In der Übersicht steht jeder spätere Tag mit eigenem Abschnitt (Morgen, Freitag …)',
    'Gelber Banner „Update verfügbar“: die App schaut bei jedem Öffnen nach einer neuen Version',
  ]),
  ChangelogEntry('1.7.0', [
    'ToDos schon für morgen anlegen: „Bis wann?“ → „Morgen“',
    'Neuer Reiter „Hinweise“ für Infos an alle, z. B. „Heute kein Internet“ oder „Paketbote kommt“',
    'Hinweise stehen auch oben in der Übersicht und bleiben, bis du sie löschst',
  ]),
  ChangelogEntry('1.6.0', [
    'Barcode-Scanner in der Einkaufsliste: Produkt scannen, Anzahl wählen, fertig',
    'Unbekannte Produkte einmal benennen, die Familie merkt sich den Namen',
    'Nach jedem Update zeigt die App, was neu ist',
  ]),
  ChangelogEntry('1.5.0', [
    'Medaillen für erledigte ToDos: 5 Bronze, 10 Silber, 20 Gold, 50 Platin, 100 Diamant',
    'Wer die Familie gegründet hat, kann Medaillen löschen',
    'Fokus-Timer in der Übersicht: 30, 45 oder 60 Minuten',
  ]),
  ChangelogEntry('1.4.0', ['Bausteine beim Anlegen von ToDos, z. B. „Katze füttern“ oder „… lernen“ mit eigenem Fach']),
  ChangelogEntry('1.3.0', [
    'Neuer erster Reiter „Übersicht“: Heute und Diese Woche untereinander',
    'ToDos an mehrere Personen vergeben',
  ]),
];

/// Was soll angezeigt werden? [lastSeen]: zuletzt gezeigte Version (`null` = noch nie).
/// [isUpdate]: App war schon vorher installiert (Versionen vor 1.6 hatten diesen Hinweis noch nicht).
List<ChangelogEntry> whatsNew(String current, String? lastSeen, {required bool isUpdate}) {
  if (lastSeen == current) return const [];
  if (lastSeen == null) {
    final from = changelog.indexWhere((e) => e.version == current);
    final mine = from < 0 ? changelog : changelog.sublist(from);
    return isUpdate ? mine.take(1).toList() : mine.take(3).toList();
  }
  // Alle Versionen seit der zuletzt gesehenen
  final out = <ChangelogEntry>[];
  for (final e in changelog.skipWhile((e) => e.version != current)) {
    if (e.version == lastSeen) break;
    out.add(e);
  }
  return out.length > 3 ? out.take(3).toList() : out;
}
