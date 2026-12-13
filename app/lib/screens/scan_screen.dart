import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../app_state.dart';
import '../products.dart';
import '../theme.dart';

/// Öffnet die Kamera und liefert den ersten erkannten Produkt-Barcode (oder `null` bei Abbruch).
typedef BarcodeScanner = Future<String?> Function(BuildContext context);

Future<String?> openBarcodeScanner(BuildContext context) =>
    Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScanScreen()));

/// Scannen → Name prüfen/ändern → Anzahl wählen → auf die Einkaufsliste.
/// Liefert den eingetragenen Text oder `null`.
Future<String?> scanAndAdd(BuildContext context, AppState st, {BarcodeScanner scanner = openBarcodeScanner}) async {
  final code = await scanner(context);
  if (code == null || !context.mounted) return null;
  final r = await showDialog<(String, int)>(
    context: context,
    builder: (_) => ScanResultDialog(barcode: code, lookup: st.productFor(code)),
  );
  if (r == null) return null;
  await st.addScanned(code, r.$1, r.$2);
  return withQuantity(r.$2, r.$1);
}

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final ctl = MobileScannerController(
    formats: const [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE],
  );
  bool _done = false;

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture c) {
    if (_done) return;
    for (final b in c.barcodes) {
      final v = b.rawValue;
      if (v != null && isProductBarcode(v)) {
        _done = true;
        Navigator.pop(context, v);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Barcode scannen'),
        actions: [
          IconButton(tooltip: 'Licht', icon: const Icon(Icons.flashlight_on_outlined), onPressed: ctl.toggleTorch),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: ctl,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'Kein Zugriff auf die Kamera. Bitte in den Android-Einstellungen bei EchoWP ToDo die Kamera erlauben.'
                      : 'Kamera konnte nicht gestartet werden.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
          // Zielrahmen
          Center(
            child: Container(
              width: 280,
              height: 150,
              decoration: BoxDecoration(
                border: Border.all(color: echoYellow, width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          const Positioned(
            left: 24,
            right: 24,
            bottom: 40,
            child: Text(
              'Strichcode in den gelben Rahmen halten',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 6)]),
            ),
          ),
        ],
      ),
    );
  }
}

/// Erkanntes Produkt: Name (änderbar) und Anzahl. Ergebnis: (Name, Anzahl).
class ScanResultDialog extends StatefulWidget {
  final String barcode;
  final Future<String?> lookup;
  const ScanResultDialog({super.key, required this.barcode, required this.lookup});

  @override
  State<ScanResultDialog> createState() => _ScanResultDialogState();
}

class _ScanResultDialogState extends State<ScanResultDialog> {
  final name = TextEditingController();
  int qty = 1;
  bool loading = true;
  bool found = false;

  @override
  void initState() {
    super.initState();
    widget.lookup.then(
      (n) {
        if (!mounted) return;
        setState(() {
          loading = false;
          found = n != null;
          name.text = n ?? '';
        });
      },
      onError: (Object _) {
        if (mounted) setState(() => loading = false);
      },
    );
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _ok() {
    if (name.text.trim().isEmpty) return;
    Navigator.pop(context, (name.text.trim(), qty));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: echoSurface,
      title: Text(loading ? 'Suche Produkt …' : (found ? 'Produkt erkannt' : 'Unbekanntes Produkt')),
      content: loading
          ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!found)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Bitte Namen eintippen. Beim nächsten Scan kennt die App das Produkt.',
                      style: TextStyle(color: echoMuted, fontSize: 13),
                    ),
                  ),
                TextField(
                  key: const Key('scan_name'),
                  controller: name,
                  autofocus: !found,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Produkt'),
                ),
                const SizedBox(height: 4),
                const Text('Anzahl', style: TextStyle(fontWeight: FontWeight.w700)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton.filledTonal(
                      key: const Key('menge_minus'),
                      icon: const Icon(Icons.remove),
                      onPressed: qty > 1 ? () => setState(() => qty--) : null,
                    ),
                    SizedBox(
                      width: 64,
                      child: Text(
                        '$qty',
                        key: const Key('menge'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900),
                      ),
                    ),
                    IconButton.filledTonal(
                      key: const Key('menge_plus'),
                      icon: const Icon(Icons.add),
                      onPressed: qty < 99 ? () => setState(() => qty++) : null,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('Barcode ${widget.barcode}', style: const TextStyle(color: echoMuted, fontSize: 11)),
              ],
            ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(key: const Key('scan_eintragen'), onPressed: loading ? null : _ok, child: const Text('Eintragen')),
      ],
    );
  }
}
