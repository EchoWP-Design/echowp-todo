"""Liest google-services.json (aus dem GitHub-Secret GOOGLE_SERVICES_JSON) und schreibt die
Werte als firebase_defines.json für `flutter build --dart-define-from-file`.

Aufruf: python3 tool/firebase_defines.py <google-services.json> <ausgabe.json>
Ohne Eingabedatei entsteht eine leere Datei (Testversion zeigt dann einen Hinweis).
"""
import json
import pathlib
import sys

PACKAGE = "de.echowp.echowp_todo"


def defines(gs: dict) -> dict:
    info = gs.get("project_info", {})
    clients = gs.get("client", [])
    client = next((c for c in clients
                   if c.get("client_info", {}).get("android_client_info", {}).get("package_name") == PACKAGE), None)
    if client is None:
        names = [c.get("client_info", {}).get("android_client_info", {}).get("package_name") for c in clients]
        raise SystemExit(f"::error::google-services.json enthält keine App '{PACKAGE}' (gefunden: {names}). "
                         "In Firebase eine Android-App mit genau diesem Paketnamen anlegen.")
    keys = client.get("api_key") or [{}]
    return {
        "FB_API_KEY": keys[0].get("current_key", ""),
        "FB_APP_ID": client["client_info"].get("mobilesdk_app_id", ""),
        "FB_SENDER": info.get("project_number", ""),
        "FB_PROJECT": info.get("project_id", ""),
        "FB_BUCKET": info.get("storage_bucket", ""),
    }


def main():
    src = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else None
    out = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else pathlib.Path("firebase_defines.json")
    if src is None or not src.exists() or not src.read_text(encoding="utf-8").strip():
        print("::warning::GOOGLE_SERVICES_JSON fehlt – App wird ohne Firebase gebaut (Testversion).")
        out.write_text("{}", encoding="utf-8")
        return
    d = defines(json.loads(src.read_text(encoding="utf-8")))
    missing = [k for k, v in d.items() if not v and k != "FB_BUCKET"]
    if missing:
        raise SystemExit(f"::error::google-services.json unvollständig: {missing}")
    out.write_text(json.dumps(d), encoding="utf-8")
    print(f"Firebase-Projekt: {d['FB_PROJECT']}")


if __name__ == "__main__":
    main()
