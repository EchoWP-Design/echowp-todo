import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import 'common.dart';

/// Erster Start: Familie gründen oder mit Code beitreten, Name und Farbe wählen.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

enum _Step { choose, code, profile }

class _SetupScreenState extends State<SetupScreen> {
  _Step step = _Step.choose;
  bool joining = false;
  bool busy = false;
  String? error;
  final codeCtl = TextEditingController();
  final nameCtl = TextEditingController();
  List<Member> existing = const [];
  int color = personColors.first;

  @override
  void dispose() {
    codeCtl.dispose();
    nameCtl.dispose();
    super.dispose();
  }

  Future<void> _checkCode() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final m = await context.read<AppState>().checkCode(codeCtl.text);
      if (!mounted) return;
      if (m == null) {
        setState(() => error = 'Diesen Familiencode gibt es nicht. Bitte prüfen (10 Zeichen, z. B. ABCDE-FGH23).');
      } else {
        setState(() {
          existing = m;
          color = suggestColor(m);
          step = _Step.profile;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Keine Verbindung: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _finish() async {
    final name = nameCtl.text.trim();
    if (name.isEmpty) {
      setState(() => error = 'Bitte einen Namen eingeben.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final st = context.read<AppState>();
    try {
      if (joining) {
        await st.joinFamily(codeCtl.text, name, color);
      } else {
        // Der Code wird danach auf der Startseite angezeigt (AppState.justCreated).
        await st.createFamily(name, color);
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Hat nicht geklappt: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(8),
          children: [
            const EchoHeader(subtitle: 'Gemeinsame Listen für die Familie'),
            const SizedBox(height: 16),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    switch (step) {
      case _Step.choose:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Willkommen!', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            const Text(
              'Eine Person gründet die Familie und schickt den Code an alle anderen. '
              'Kein Konto, kein Passwort.',
              style: TextStyle(color: echoMuted),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const Key('gruenden'),
              icon: const Icon(Icons.family_restroom),
              label: const Padding(padding: EdgeInsets.all(12), child: Text('Neue Familie gründen')),
              onPressed: () => setState(() {
                joining = false;
                step = _Step.profile;
              }),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('beitreten'),
              icon: const Icon(Icons.vpn_key_outlined),
              label: const Padding(padding: EdgeInsets.all(12), child: Text('Familie beitreten (Code)')),
              onPressed: () => setState(() {
                joining = true;
                step = _Step.code;
              }),
            ),
          ],
        );
      case _Step.code:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Familiencode eingeben', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            const Text(
              'Den Code bekommst du von der Person, die die Familie gegründet hat.',
              style: TextStyle(color: echoMuted),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('code'),
              controller: codeCtl,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              style: const TextStyle(fontSize: 22, letterSpacing: 2, fontWeight: FontWeight.w700),
              decoration: const InputDecoration(labelText: 'z. B. ABCDE-FGH23'),
              onSubmitted: (_) => _checkCode(),
            ),
            if (error != null) _error(),
            const SizedBox(height: 16),
            FilledButton(onPressed: busy ? null : _checkCode, child: _label('Weiter')),
            TextButton(onPressed: () => setState(() => step = _Step.choose), child: const Text('Zurück')),
          ],
        );
      case _Step.profile:
        final taken = {for (final m in existing) m.color: m.name};
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              joining ? 'Wer bist du?' : 'Wer gründet die Familie?',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            ),
            if (existing.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Schon dabei: ${existing.map((m) => m.name).join(', ')}', style: const TextStyle(color: echoMuted)),
            ],
            const SizedBox(height: 16),
            TextField(
              key: const Key('name'),
              controller: nameCtl,
              textCapitalization: TextCapitalization.words,
              maxLength: 20,
              decoration: const InputDecoration(labelText: 'Dein Name (z. B. Mama, Jan, Lena)'),
            ),
            const SizedBox(height: 8),
            const Text('Deine Farbe', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            ColorPicker(selected: color, taken: taken, onChanged: (c) => setState(() => color = c)),
            if (error != null) _error(),
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('fertig'),
              onPressed: busy ? null : _finish,
              child: _label(joining ? 'Beitreten' : 'Familie gründen'),
            ),
            TextButton(
              onPressed: () => setState(() => step = joining ? _Step.code : _Step.choose),
              child: const Text('Zurück'),
            ),
          ],
        );
    }
  }

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.all(12),
    child: busy
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: echoBlack))
        : Text(t),
  );

  Widget _error() => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(error!, style: const TextStyle(color: Color(0xFFFF5A5F))),
  );
}

/// Familiencode groß anzeigen, mit Teilen-Knopf.
Future<void> showCodeDialog(BuildContext context, String code, {bool first = false}) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    backgroundColor: echoSurface,
    title: Text(first ? 'Familie gegründet!' : 'Familiencode'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Schick diesen Code an alle, die mitmachen sollen:', style: TextStyle(color: echoMuted)),
        const SizedBox(height: 16),
        Center(
          child: SelectableText(
            prettyCode(code),
            key: const Key('code_anzeige'),
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 2, color: echoYellow),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fertig')),
      FilledButton.icon(icon: const Icon(Icons.share), label: const Text('Teilen'), onPressed: () => shareCode(code)),
    ],
  ),
);
