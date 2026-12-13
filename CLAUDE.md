# EchoWP ToDo – Hinweise für Claude

- Sprache: Deutsch (UI, Texte, Commits). Jan ist kein Entwickler: Anleitungen Schritt für Schritt (Windows, Browser).
- Corporate Design: Skill `echowp-corporate-design` (Gelb #FFD400, Schwarz #0A0A0A, Elefant). Personenfarben sind Funktionsfarben und dürfen bunt sein.
- App in `app/` (Flutter, nur Android). Plattformordner `app/android/` nicht im Repo: CI erzeugt ihn per `flutter create`, `app/tool/patch_platforms.py` passt an und kopiert die Widgets aus `app/tool/android/`.
- Sync: Firebase (anonyme Anmeldung, Firestore `families/{Code}/members|items`). Push: Cloud Function `functions/index.js` → FCM-Thema `fam_<Code>` (stille Nachricht) → App zeigt Mitteilung. Reserve ohne Function: WorkManager-Abgleich alle 15 Min.
- Firebase-Konfiguration nur über GitHub-Secret `GOOGLE_SERVICES_JSON` (nie ins Repo). Signatur: `ANDROID_KEYSTORE_B64`/`ANDROID_KEYSTORE_PASSWORD`.
- Neue Version: `version:` in `app/pubspec.yaml`, `appVersion` in `app/lib/updater.dart`, oberster Eintrag in `app/lib/changelog.dart` („Neu in dieser Version“, Tests prüfen beides) und Zeile **Aktuelle Version** + Versionsverlauf in der README.
- Tests: `cd app && flutter test` (ohne Netz; `MemoryBackend` + `NoDeviceServices`).
- Zu Beginn `HANDOFF.md` lesen (falls vorhanden); am Ende einer langen Sitzung `/handoff`.
