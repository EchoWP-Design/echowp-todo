"""Passt die von `flutter create` erzeugten Android-Dateien an (läuft im GitHub-Build).

Plattformordner liegen nicht im Repo, sie entstehen im Build neu (wie bei EchoWP-Mail/Trainer).
Zusätzlich kommen hier die Startbildschirm-Widgets (Kotlin + XML aus tool/android/) dazu.
"""
import os
import pathlib
import re
import shutil

root = pathlib.Path(__file__).resolve().parent.parent
native = root / "tool" / "android"
KEYSTORE = root / "keystore" / "echowp-release.jks"
PW = os.environ.get("ANDROID_KEYSTORE_PASSWORD", "")
_alias_file = root / "keystore" / "alias.txt"
ALIAS = _alias_file.read_text().strip() if _alias_file.exists() else "echowp"
PKG_DIR = root / "android/app/src/main/kotlin/de/echowp/echowp_todo"
RES = root / "android/app/src/main/res"


def patch(path: pathlib.Path, fn):
    if not path.exists():
        raise SystemExit(f"fehlt: {path}")
    old = path.read_text(encoding="utf-8")
    new = fn(old)
    if new != old:
        path.write_text(new, encoding="utf-8")
        print(f"angepasst: {path.relative_to(root)}")


WIDGETS = [("TodoWidgetProvider", "EchoWP ToDo – Aufgaben", "todo_widget_info"),
           ("ShopWidgetProvider", "EchoWP ToDo – Einkauf", "shop_widget_info")]


def manifest(t: str) -> str:
    t = re.sub(r'android:label="[^"]*"', 'android:label="EchoWP ToDo"', t, count=1)
    if "android:allowBackup" not in t:
        t = t.replace("<application", '<application\n        android:allowBackup="false"\n        android:fullBackupContent="false"', 1)
    for perm in ("INTERNET", "POST_NOTIFICATIONS", "VIBRATE", "RECEIVE_BOOT_COMPLETED", "USE_EXACT_ALARM"):
        if f"android.permission.{perm}" not in t:
            t = t.replace("<application", f'<uses-permission android:name="android.permission.{perm}"/>\n    <application', 1)
    # Fokus-Timer: pünktliche Mitteilung (Android 12; ab 13 gilt USE_EXACT_ALARM)
    if "SCHEDULE_EXACT_ALARM" not in t:
        t = t.replace("<application", '<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" '
                      'android:maxSdkVersion="32"/>\n    <application', 1)
    # Geplante Mitteilungen von flutter_local_notifications (auch nach Neustart des Handys)
    if "ScheduledNotificationReceiver" not in t:
        t = t.replace("</application>", (
            '    <receiver android:exported="false" '
            'android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>\n'
            '        <receiver android:exported="false" '
            'android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">\n'
            "            <intent-filter>\n"
            '                <action android:name="android.intent.action.BOOT_COMPLETED"/>\n'
            '                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>\n'
            '                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>\n'
            '                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>\n'
            "            </intent-filter>\n"
            "        </receiver>\n"
            "    </application>"), 1)
    # Widget-Klick öffnet die App (home_widget)
    if "home_widget.action.LAUNCH" not in t:
        t = t.replace("</activity>", (
            "    <intent-filter>\n"
            '                <action android:name="es.antonborri.home_widget.action.LAUNCH"/>\n'
            "            </intent-filter>\n"
            "        </activity>"), 1)
    for cls, label, info in WIDGETS:
        if cls not in t:
            t = t.replace("</application>", (
                f'    <receiver android:name=".{cls}" android:exported="true" android:label="{label}">\n'
                "            <intent-filter>\n"
                '                <action android:name="android.appwidget.action.APPWIDGET_UPDATE"/>\n'
                "            </intent-filter>\n"
                f'            <meta-data android:name="android.appwidget.provider" android:resource="@xml/{info}"/>\n'
                "        </receiver>\n"
                "    </application>"), 1)
    return t


def gradle_kts(t: str) -> str:
    t = re.sub(r"minSdk\s*=\s*[^\n]+", "minSdk = 26", t)
    # flutter_local_notifications 23 und androidx.core 1.19 verlangen compileSdk 37 (nur anheben, nie senken)
    m = re.search(r"compileSdk\s*=\s*(\d+)", t)
    if not m or int(m.group(1)) < 37:
        t = re.sub(r"compileSdk\s*=\s*[^\n]+", "compileSdk = 37", t)
    # flutter_local_notifications braucht Java-8+-APIs auf älteren Geräten
    if "isCoreLibraryDesugaringEnabled" not in t:
        t = t.replace("compileOptions {", "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", 1)
    if "desugar_jdk_libs" not in t:
        t += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    if "checkReleaseBuilds" not in t:
        t = re.sub(r"(\nandroid\s*\{)", r"\1\n    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }", t, count=1)
    if KEYSTORE.exists() and PW:
        if 'create("release")' not in t:
            signing = (
                "    signingConfigs {\n"
                '        create("release") {\n'
                '            storeFile = file("../../keystore/echowp-release.jks")\n'
                f'            storePassword = "{PW}"\n'
                f'            keyAlias = "{ALIAS}"\n'
                f'            keyPassword = "{PW}"\n'
                "        }\n"
                "    }\n"
            )
            t = re.sub(r"(\n\s*buildTypes\s*\{)", "\n" + signing.rstrip("\n") + r"\1", t, count=1)
        t = t.replace('signingConfigs.getByName("debug")', 'signingConfigs.getByName("release")')
        print("Signatur: EchoWP-Release-Schlüssel")
    else:
        print("::warning::Kein Release-Schlüssel (Secrets ANDROID_KEYSTORE_B64/ANDROID_KEYSTORE_PASSWORD fehlen): "
              "Testversion mit Debug-Signatur, Updates nur nach Deinstallation möglich.")
    return t


def copy_native():
    if not PKG_DIR.exists():
        raise SystemExit(f"fehlt: {PKG_DIR} (flutter create mit --org de.echowp --project-name echowp_todo?)")
    for f in (native / "kotlin").glob("*.kt"):
        shutil.copy(f, PKG_DIR / f.name)
        print(f"kopiert: {f.name}")
    for f in (native / "res").rglob("*"):
        if f.is_file():
            dest = RES / f.relative_to(native / "res")
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(f, dest)
            print(f"kopiert: res/{f.relative_to(native / 'res')}")


patch(root / "android/app/src/main/AndroidManifest.xml", manifest)
patch(root / "android/app/build.gradle.kts", gradle_kts)
copy_native()
print("Plattform-Anpassungen abgeschlossen.")
