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
    return isUpdate ? changelog.where((e) => e.version == current).toList() : changelog.take(3).toList();
  }
  // Alle Versionen seit der zuletzt gesehenen
  final out = <ChangelogEntry>[];
  for (final e in changelog) {
    if (e.version == lastSeen) break;
    out.add(e);
  }
  return out.length > 3 ? out.take(3).toList() : out;
}
