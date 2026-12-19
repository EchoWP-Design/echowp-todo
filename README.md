![EchoWP](branding/echowp-banner.png)

# EchoWP ToDo

Gemeinsame **ToDo-Liste** und **Einkaufsliste** für die ganze Familie – auf allen Android-Handys synchron.

**Aktuelle Version: 1.11.0**

**Download:** [EchoWP-ToDo.apk](https://github.com/EchoWP-Design/echowp-todo/releases/latest/download/EchoWP-ToDo.apk)

## Funktionen

| | |
|---|---|
| Drei Reiter | Übersicht (Hinweise, Heute, Morgen, Diese Woche untereinander), Einkaufsliste, Hinweise |
| Farben | Jede Person hat eine eigene Farbe (Balken links am Eintrag, Punkt im Widget) |
| Heute / Woche | ToDos für heute, morgen, einen frei gewählten Tag der nächsten Woche oder die aktuelle Kalenderwoche; ab Freitag rotes Warnzeichen, Samstag 10 Uhr Erinnerung an die zuständige Person |
| Zuständig | ToDos an eine oder mehrere Personen geben („für Anna Ben“), Filter „Für mich“ |
| Bausteine | Fertige ToDos per Antippen: Geschirrspüler ausräumen, Zimmer aufräumen, Katze füttern … und „… lernen“ mit eigenem Fach |
| Medaillen | Für abgehakte ToDos: 5 Bronze, 10 Silber, 20 Gold, 50 Platin, 100 Diamant (hinter dem Namen). Haken wieder raus = Punkt weg. Wer die Familie gegründet hat, kann Medaillen löschen |
| Fokus-Timer | Knopf in der Übersicht: 30, 45 oder 60 Minuten, Mitteilung am Ende auch bei geschlossener App |
| Barcode | Einkaufsliste: Produkt scannen, Name kommt aus Open Food Facts (oder einmal eintippen, die Familie merkt ihn sich), Anzahl wählen |
| Hinweise | Eigener Reiter für Infos an alle („Heute kein Internet“, „Paketbote kommt“), auch oben in der Übersicht; bleiben, bis die Person, die sie geschrieben hat, sie löscht |
| Wer war's? | „erstellt von …“ und beim Abhaken „gelöst von …“ / „gekauft von …“ |
| Push | Mitteilung bei neuem ToDo oder Einkaufswunsch (nicht bei eigenen Einträgen) |
| Plakette | Zahl am Reiter für neue Einträge, „NEU“-Markierung in der Liste |
| Widgets | „EchoWP ToDo – Aufgaben“ und „EchoWP ToDo – Einkauf“ für den Startbildschirm, mit +-Knopf |
| Updates | Gelber Banner „Update verfügbar“ beim Öffnen der App, außerdem Einstellungen → „Nach Update suchen“ |
| Einfach | Kein Konto, kein Passwort: Familie gründen, Code an die anderen schicken, fertig |

Bedienung: Antippen = abhaken, lange drücken = ändern/löschen, nach links wischen = löschen.

## Technik

- `app/` – Flutter-App (Android). Plattformordner entsteht im Build (`flutter create` + `tool/patch_platforms.py`).
- `app/tool/android/` – Startbildschirm-Widgets (Kotlin + XML).
- `functions/` – Firebase Cloud Function: schickt bei neuem Eintrag eine Push-Nachricht an die Familie.
- `firestore.rules` – Zugriffsregeln: nur Familienmitglieder lesen und schreiben.
- `.github/workflows/android.yml` – Tests, APK-Bau, Release.

GitHub-Secrets: `GOOGLE_SERVICES_JSON` (Inhalt der Firebase-Datei google-services.json), `ANDROID_KEYSTORE_B64`, `ANDROID_KEYSTORE_PASSWORD`.

## Versionsverlauf

- **1.11.0** – ToDos löscht nur, wer sie erstellt hat. Erledigte ToDos (alle Haken dran) verschwinden nach 30 Sekunden automatisch. Neue Firebase-Regel nötig (Löschen).
- **1.10.0** – ToDos für mehrere Personen sind erst erledigt, wenn alle ihren Teil abgehakt haben (✓ am Namen, „1 von 2 abgehakt“). Langes Drücken öffnet einen Eintrag zum Bearbeiten mit Text, „Bis wann?“, „Für wen?“ und Löschen. Keine neuen Firebase-Regeln nötig.
- **1.9.0** – Feste Geburtstage der Familie stehen ab 7 Tage vorher in den Hinweisen („Wann – Name – Alter“) und verschwinden am Tag danach. Eintragen im Reiter „Hinweise“ → „Geburtstage“. Neue Firebase-Regeln nötig.
- **1.8.0** – ToDos für einen frei wählbaren Wochentag (bis 6 Tage im Voraus), eigener Abschnitt je Tag in der Übersicht; Banner „Update verfügbar“ bei jedem Öffnen der App.
- **1.7.0** – ToDos für morgen; neuer Reiter „Hinweise“ (auch in der Übersicht), nur die Person, die sie geschrieben hat, kann sie löschen. Neue Firebase-Regeln nötig.
- **1.6.0** – Barcode-Scanner für die Einkaufsliste mit Anzahl; Familie merkt sich gescannte Produkte. Neue Firebase-Regeln nötig.
- **1.5.0** – Medaillen für erledigte ToDos (Bronze bis Diamant), Gründer kann sie löschen; Fokus-Timer (30/45/60 Min.). Neue Firebase-Regeln nötig.
- **1.4.0** – Bausteine beim Anlegen von ToDos (z. B. „Katze füttern“, „… lernen“ mit eigenem Fach).
- **1.3.0** – Erster Reiter „Übersicht“: Heute und Diese Woche untereinander ohne Umschalten; ToDos an mehrere Personen vergeben.
- **1.2.0** – ToDos für heute oder die aktuelle Kalenderwoche, rotes Warnzeichen ab Freitag, Erinnerung am Samstag ab 10 Uhr an die zuständige Person.
- **1.1.0** – ToDos an Familienmitglieder vergeben („für Anna“, Filter „Für mich“, Mitteilung „hat dir ein ToDo gegeben“), neues App-Symbol mit Listen-Zeichen.
- **1.0.0** – Erste Version: ToDo + Einkauf, Farben, Push, Plaketten, Widgets, Update-Funktion.

## Lizenz

MIT, siehe [LICENSE](LICENSE). Schrift Inter: SIL Open Font License.
