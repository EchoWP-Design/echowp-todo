import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../updater.dart';
import 'common.dart';
import 'home_screen.dart';
import 'setup_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController nameCtl;
  late int color;
  String? updateText;
  ReleaseInfo? update;
  bool checking = false;

  @override
  void initState() {
    super.initState();
    final me = context.read<AppState>().me;
    nameCtl = TextEditingController(text: me?.name ?? '');
    color = me?.color ?? personColors.first;
  }

  @override
  void dispose() {
    nameCtl.dispose();
    super.dispose();
  }

  Future<void> _checkUpdate() async {
    setState(() {
      checking = true;
      updateText = null;
      update = null;
    });
    try {
      final r = await Updater().latest();
      if (!mounted) return;
      setState(() {
        if (r == null) {
          updateText = 'Noch keine Version auf GitHub gefunden.';
        } else if (Updater.isNewer(r)) {
          update = r;
          updateText = 'Neue Version ${r.label} verfügbar.';
        } else {
          updateText = 'Du hast die neueste Version.';
        }
      });
    } catch (e) {
      if (mounted) setState(() => updateText = '$e');
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final others = {
      for (final m in st.members)
        if (m.uid != st.uid) m.color: m.name,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section('Ich'),
          TextField(
            controller: nameCtl,
            maxLength: 20,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 8),
          ColorPicker(selected: color, taken: others, onChanged: (c) => setState(() => color = c)),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () async {
                if (nameCtl.text.trim().isEmpty) return;
                await st.updateMe(nameCtl.text, color);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gespeichert')));
                }
              },
              child: const Text('Speichern'),
            ),
          ),
          _section('Familie'),
          for (final m in [...st.members]..sort((a, b) => b.solved.compareTo(a.solved)))
            Padding(
              key: ValueKey('mitglied_${m.uid}'),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PersonTag(name: m.uid == st.uid ? '${m.name} (ich)' : m.name, color: m.color, solved: m.solved),
                        Padding(
                          padding: const EdgeInsets.only(left: 16, top: 2),
                          child: Text(
                            _medalText(m.solved),
                            key: ValueKey('zaehler_${m.uid}'),
                            style: const TextStyle(color: echoMuted, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (st.isCreator && m.solved > 0)
                    IconButton(
                      key: ValueKey('medaillen_loeschen_${m.uid}'),
                      tooltip: 'Medaillen von ${m.name} löschen',
                      icon: const Icon(Icons.delete_outline, color: echoMuted),
                      onPressed: () async {
                        if (await _confirm(
                          context,
                          'Medaillen von ${m.name} löschen?',
                          'Der Zähler (${m.solved} erledigte ToDos) wird auf 0 gesetzt.',
                        )) {
                          await st.resetMedals(m.uid);
                        }
                      },
                    ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          const Text(
            'Medaillen für abgehakte ToDos: 5 Bronze · 10 Silber · 20 Gold · 50 Platin · 100 Diamant',
            style: TextStyle(color: echoMuted, fontSize: 12),
          ),
          if (st.isCreator && st.members.any((m) => m.solved > 0))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('alle_medaillen_loeschen'),
                icon: const Icon(Icons.restart_alt, size: 18),
                label: const Text('Alle Medaillen löschen'),
                onPressed: () async {
                  if (await _confirm(
                    context,
                    'Alle Medaillen löschen?',
                    'Die Zähler aller Familienmitglieder werden auf 0 gesetzt.',
                  )) {
                    await st.resetAllMedals();
                  }
                },
              ),
            ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.vpn_key_outlined, color: echoYellow),
            title: const Text('Familiencode'),
            subtitle: Text(prettyCode(st.code ?? ''), style: const TextStyle(letterSpacing: 1.5)),
            trailing: IconButton(icon: const Icon(Icons.share), onPressed: () => shareCode(st.code ?? '')),
            onTap: () => showCodeDialog(context, st.code ?? ''),
          ),
          _section('Mitteilungen'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Neue ToDos'),
            value: st.notifyEnabled(ListKind.todo),
            onChanged: (v) => st.setNotify(ListKind.todo, v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Neues auf der Einkaufsliste'),
            value: st.notifyEnabled(ListKind.shop),
            onChanged: (v) => st.setNotify(ListKind.shop, v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Neue Hinweise'),
            value: st.notifyEnabled(ListKind.note),
            onChanged: (v) => st.setNotify(ListKind.note, v),
          ),
          _section('App'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.system_update, color: echoYellow),
            title: const Text('Nach Update suchen'),
            subtitle: Text(updateText ?? 'Version $appVersion${appBuild > 0 ? ' (Build $appBuild)' : ''}'),
            trailing: checking
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : (update != null
                      ? FilledButton(onPressed: () => openUpdate(context, update!), child: const Text('Laden'))
                      : null),
            onTap: checking ? null : _checkUpdate,
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFFF5A5F),
              side: const BorderSide(color: Color(0xFFFF5A5F)),
            ),
            icon: const Icon(Icons.logout),
            label: const Text('Familie verlassen'),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: echoSurface,
                  title: const Text('Familie verlassen?'),
                  content: const Text(
                    'Die Listen bleiben für die anderen erhalten. '
                    'Mit dem Familiencode kannst du jederzeit wieder beitreten.',
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Verlassen')),
                  ],
                ),
              );
              if (ok == true) {
                await st.leaveFamily();
                if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              }
            },
          ),
          const SizedBox(height: 24),
          const Center(
            child: Text('EchoWP ToDo · EchoWP Design', style: TextStyle(color: echoMuted, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  static String _medalText(int solved) {
    final next = nextMedal(solved);
    final base = solved == 1 ? '1 ToDo erledigt' : '$solved ToDos erledigt';
    return next == null ? '$base · höchste Stufe' : '$base · noch ${next.needed - solved} bis ${next.label}';
  }

  Future<bool> _confirm(BuildContext context, String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: echoSurface,
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('bestaetigen'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Löschen'),
            ),
          ],
        ),
      ) ==
      true;

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(
      t.toUpperCase(),
      style: const TextStyle(color: echoYellow, fontWeight: FontWeight.w900, letterSpacing: 1.2, fontSize: 13),
    ),
  );
}
