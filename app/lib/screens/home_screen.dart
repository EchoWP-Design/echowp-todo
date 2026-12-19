import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../changelog.dart';
import '../focus_timer.dart';
import '../models.dart';
import '../services.dart';
import '../theme.dart';
import '../updater.dart';
import 'birthdays_screen.dart';
import 'common.dart';
import 'focus_screen.dart';
import 'scan_screen.dart';
import 'settings_screen.dart';
import 'setup_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  StreamSubscription<Uri>? _launchSub;
  ReleaseInfo? _update;

  /// „Später“ gedrückt: bis zum nächsten Start der App nicht mehr zeigen.
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final st = context.read<AppState>();
    _launchSub = st.device.launches().listen(_onLaunch, onError: (Object _) {});
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final c = st.justCreated;
      if (c != null && mounted) {
        st.justCreated = null;
        await showCodeDialog(context, c, first: true);
      }
      if (mounted) await _whatsNew(st);
      _autoUpdateCheck();
    });
  }

  /// Einmal nach jedem Update „Neu in dieser Version“, bei Erstinstallation die letzten 3 Versionen.
  Future<void> _whatsNew(AppState st) async {
    final p = st.prefs;
    final list = whatsNew(
      appVersion,
      p.getString(Keys.whatsNewSeen),
      isUpdate:
          p.getString(Keys.lastUpdateCheck) != null ||
          (DateTime.tryParse(
                p.getString(Keys.joinedAt) ?? '',
              )?.isBefore(DateTime.now().subtract(const Duration(minutes: 30))) ??
              false),
    );
    await p.setString(Keys.whatsNewSeen, appVersion);
    if (list.isEmpty || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => WhatsNewDialog(entries: list),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _launchSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    final st = context.read<AppState>();
    st.setForeground(s == AppLifecycleState.resumed);
    if (s == AppLifecycleState.resumed) {
      st.focus.resume();
      _autoUpdateCheck();
    }
  }

  void _onLaunch(Uri u) {
    final st = context.read<AppState>();
    final segs = [u.host, ...u.pathSegments].where((e) => e.isNotEmpty).toList();
    if (segs.isEmpty) return;
    final add = segs.first == 'add';
    final list = ListKind.fromId(add ? (segs.length > 1 ? segs[1] : null) : segs.first);
    st.selectTab(list);
    if (add) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showAddSheet(context, list);
      });
    }
  }

  /// Einmal am Tag still nach einer neuen Version schauen (wie bei den anderen EchoWP-Apps).
  /// Bei jedem Öffnen der App (höchstens alle 30 Minuten) nach einer neuen Version schauen.
  /// Gefundene Version bleibt gemerkt, damit der Hinweis auch ohne Netz wieder erscheint.
  Future<void> _autoUpdateCheck() async {
    final st = context.read<AppState>();
    if (st.build == 0) return; // lokale Entwicklungs-/Testversion
    final known = st.prefs.getString(Keys.updateFound);
    if (_update == null && known != null && !_dismissed) {
      final r = ReleaseInfo.tryDecode(known);
      if (r != null && Updater.isNewer(r, build: st.build)) setState(() => _update = r);
    }
    final last = DateTime.tryParse(st.prefs.getString(Keys.lastUpdateCheck) ?? '');
    if (last != null && DateTime.now().difference(last).inMinutes < 30) return;
    try {
      final r = await st.updater.latest();
      await st.prefs.setString(Keys.lastUpdateCheck, DateTime.now().toIso8601String());
      if (r != null && Updater.isNewer(r, build: st.build)) {
        await st.prefs.setString(Keys.updateFound, r.encode());
        if (mounted && !_dismissed) setState(() => _update = r);
      } else {
        await st.prefs.remove(Keys.updateFound);
        if (mounted) setState(() => _update = null);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final idx = st.current.index;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            EchoHeader(
              subtitle: st.me == null ? null : 'Hallo ${st.me!.name}',
              subtitleTrailing: st.me == null ? null : MedalIcon(solved: st.me!.solved),
              actions: [
                IconButton(
                  key: const Key('einstellungen'),
                  tooltip: 'Einstellungen',
                  icon: const Icon(Icons.settings_outlined, color: echoYellow),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
                ),
              ],
            ),
            if (_update != null)
              MaterialBanner(
                key: const Key('update_banner'),
                backgroundColor: echoYellow,
                leading: const Icon(Icons.system_update, color: echoBlack),
                content: Text(
                  'Update verfügbar: ${_update!.label}',
                  style: const TextStyle(color: echoBlack, fontWeight: FontWeight.w900),
                ),
                actions: [
                  TextButton(
                    onPressed: () => setState(() {
                      _update = null;
                      _dismissed = true;
                    }),
                    child: const Text('Später', style: TextStyle(color: echoBlack)),
                  ),
                  TextButton(
                    key: const Key('update_laden'),
                    onPressed: () => openUpdate(context, _update!),
                    child: const Text(
                      'Jetzt laden',
                      style: TextStyle(color: echoBlack, fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
            if (st.error != null)
              Container(
                width: double.infinity,
                color: const Color(0x33FF5A5F),
                padding: const EdgeInsets.all(8),
                child: Text(st.error!, style: const TextStyle(fontSize: 12)),
              ),
            Expanded(
              child: IndexedStack(
                index: idx,
                children: const [
                  OverviewPage(),
                  ListPage(list: ListKind.shop),
                  NotesPage(),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('neu'),
        tooltip: switch (st.current) {
          ListKind.todo => 'Neues ToDo',
          ListKind.shop => 'Neuer Einkauf',
          ListKind.note => 'Neuer Hinweis',
        },
        backgroundColor: echoYellow,
        foregroundColor: echoBlack,
        onPressed: () => showAddSheet(context, st.current),
        child: const Icon(Icons.add, size: 30),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: idx,
        onDestinationSelected: (i) => st.selectTab(ListKind.values[i]),
        destinations: [
          _dest(st, ListKind.todo, Icons.dashboard_outlined, Icons.dashboard),
          _dest(st, ListKind.shop, Icons.shopping_cart_outlined, Icons.shopping_cart),
          _dest(st, ListKind.note, Icons.campaign_outlined, Icons.campaign),
        ],
      ),
    );
  }

  NavigationDestination _dest(AppState st, ListKind l, IconData icon, IconData sel) {
    final n = st.badge(l);
    Widget wrap(IconData i) => Badge(
      key: ValueKey('plakette_${l.id}'),
      isLabelVisible: n > 0,
      backgroundColor: const Color(0xFFFF5A5F),
      label: Text('$n'),
      child: Icon(i),
    );
    return NavigationDestination(
      icon: wrap(icon),
      selectedIcon: wrap(sel),
      label: switch (l) {
        ListKind.todo => 'Übersicht',
        ListKind.shop => 'Einkaufsliste',
        ListKind.note => 'Hinweise',
      },
    );
  }
}

/// „Neu in dieser Version“ bzw. Verlauf der letzten Versionen.
class WhatsNewDialog extends StatelessWidget {
  final List<ChangelogEntry> entries;
  const WhatsNewDialog({super.key, required this.entries});

  @override
  Widget build(BuildContext context) {
    final single = entries.length == 1;
    return AlertDialog(
      key: const Key('neu_in_version'),
      backgroundColor: echoSurface,
      title: Row(
        children: [
          const Icon(Icons.auto_awesome, color: echoYellow),
          const SizedBox(width: 8),
          Expanded(child: Text(single ? 'Neu in Version ${entries.first.version}' : 'Neu in den letzten Versionen')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final e in entries) ...[
              if (!single)
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: Text(
                    'Version ${e.version}',
                    style: const TextStyle(color: echoYellow, fontWeight: FontWeight.w900),
                  ),
                ),
              for (final i in e.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '•  ',
                        style: TextStyle(color: echoYellow, fontWeight: FontWeight.w900),
                      ),
                      Expanded(child: Text(i)),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          key: const Key('neu_ok'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Alles klar'),
        ),
      ],
    );
  }
}

/// Lädt die neue APK über den Browser; Android fragt danach, ob installiert werden soll.
Future<void> openUpdate(BuildContext context, ReleaseInfo u) async {
  final ok = await launchUrl(Uri.parse(u.apkUrl ?? u.pageUrl), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Browser konnte nicht geöffnet werden.')));
  }
}

/// Eingabe für neuen Eintrag. Bei der Einkaufsliste bleibt das Feld offen für mehrere Dinge nacheinander.
Future<void> showAddSheet(BuildContext context, ListKind list) {
  final st = context.read<AppState>();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: echoSurface,
    builder: (ctx) => AddSheet(
      list: list,
      members: st.members,
      myUid: st.uid,
      week: weekNumber(st.clock()),
      today: st.clock(),
      onAdd: (t, who, scope, offset) =>
          st.add(list, t, assignees: who, scope: scope ?? TodoScope.day, dayOffset: offset),
      onScan: list == ListKind.shop
          ? (ctx) => scanAndAdd(ctx, st, scanner: st.barcodeScanner ?? openBarcodeScanner)
          : null,
    ),
  );
}

/// Langes Drücken: dasselbe Fenster wie beim Anlegen, mit allen Angaben des Eintrags.
Future<void> showEditSheet(BuildContext context, Item item) {
  final st = context.read<AppState>();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: echoSurface,
    builder: (ctx) => AddSheet(
      list: item.list,
      editing: item,
      members: st.members,
      myUid: st.uid,
      week: weekNumber(st.clock()),
      today: st.clock(),
      onAdd: (t, who, scope, offset) => st.save(item, t, who, scope: scope, dayOffset: offset),
      onDelete: canDelete(item, st.uid) ? () => st.delete(item) : null,
    ),
  );
}

class AddSheet extends StatefulWidget {
  final ListKind list;
  final List<Member> members;
  final String? myUid;
  final int week;

  /// [dayOffset]: 0 = heute, 1 = morgen, 2–6 = gewählter Wochentag.
  /// [scope] ist nur beim Bearbeiten `null`: dann bleibt der bisherige Zeitraum.
  final Future<void> Function(String text, List<Member> assignees, TodoScope? scope, int dayOffset) onAdd;

  /// Eintrag, der bearbeitet wird (`null` = neuer Eintrag).
  final Item? editing;

  /// Beim Bearbeiten: Eintrag löschen (`null` = nicht erlaubt).
  final Future<void> Function()? onDelete;

  /// Heutiges Datum (für die Wochentags-Auswahl).
  final DateTime? today;

  /// Einkaufsliste: Barcode scannen; liefert den eingetragenen Text.
  final Future<String?> Function(BuildContext context)? onScan;
  const AddSheet({
    super.key,
    required this.list,
    required this.onAdd,
    this.onScan,
    this.members = const [],
    this.myUid,
    this.week = 0,
    this.today,
    this.editing,
    this.onDelete,
  });

  @override
  State<AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends State<AddSheet> {
  late final TextEditingController ctl = TextEditingController(text: widget.editing?.text);
  late Set<String> who = {...?widget.editing?.assignees.map((m) => m.uid)};

  /// `null`: beim Bearbeiten eines schon vergangenen Zeitraums ist kein Knopf gewählt (bleibt so).
  TodoScope? scope = TodoScope.day;
  int offset = 0;
  String? hint;

  bool get editing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null && e.list == ListKind.todo) {
      final w = whenOf(e, widget.today ?? DateTime.now());
      scope = w?.$1;
      offset = w?.$2 ?? 0;
    }
  }

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  void _day(int n) => setState(() {
    scope = TodoScope.day;
    offset = n;
  });

  Future<void> _submit({bool close = true}) async {
    final t = ctl.text.trim();
    if (t.isEmpty) return;
    if (t == 'lernen') {
      setState(() => hint = 'Bitte vorne eintragen, was gelernt werden soll.');
      return;
    }
    final people = [
      ...widget.members.where((m) => who.contains(m.uid)),
      // Zugewiesene, die nicht mehr in der Familie sind, bleiben erhalten
      for (final a in widget.editing?.assignees ?? const <Member>[])
        if (who.contains(a.uid) && !widget.members.any((m) => m.uid == a.uid)) a,
    ];
    if (editing) {
      Navigator.pop(context);
      await widget.onAdd(t, people, scope, offset);
      return;
    }
    ctl.clear();
    await widget.onAdd(t, people, scope, offset);
    if (close && mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    Navigator.pop(context);
    await widget.onDelete?.call();
  }

  @override
  Widget build(BuildContext context) {
    final todo = widget.list == ListKind.todo;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(switch ((widget.list, editing)) {
                    (ListKind.todo, false) => 'Neues ToDo',
                    (ListKind.shop, false) => 'Auf die Einkaufsliste',
                    (ListKind.note, false) => 'Neuer Hinweis',
                    (ListKind.todo, true) => 'ToDo bearbeiten',
                    (ListKind.shop, true) => 'Einkauf ändern',
                    (ListKind.note, true) => 'Hinweis ändern',
                  }, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('eingabe'),
                    controller: ctl,
                    autofocus: true,
                    textCapitalization: TextCapitalization.sentences,
                    maxLength: 120,
                    decoration: InputDecoration(
                      labelText: switch (widget.list) {
                        ListKind.todo => 'Was ist zu tun?',
                        ListKind.shop => 'Was fehlt? (z. B. 2× Milch)',
                        ListKind.note => 'Was sollen alle wissen? (z. B. Heute kein Internet)',
                      },
                    ),
                    textInputAction: widget.list == ListKind.shop && !editing
                        ? TextInputAction.next
                        : TextInputAction.done,
                    onSubmitted: (_) => _submit(close: widget.list != ListKind.shop),
                  ),
                  if (widget.onScan != null && !editing) ...[
                    OutlinedButton.icon(
                      key: const Key('scannen'),
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Barcode scannen'),
                      onPressed: () async {
                        final added = await widget.onScan!(context);
                        if (added != null && mounted) setState(() => hint = '✓ $added eingetragen');
                      },
                    ),
                    if (hint != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          hint!,
                          key: const Key('scan_hinweis'),
                          style: const TextStyle(color: echoYellow, fontSize: 12),
                        ),
                      ),
                  ],
                  if (todo) ...[
                    const Text('Bausteine', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (n, tpl) in todoTemplates.indexed)
                          ActionChip(
                            key: Key('baustein_$n'),
                            label: Text(tpl, style: const TextStyle(fontSize: 13)),
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              final (text, cursor) = applyTemplate(tpl);
                              ctl.value = TextEditingValue(
                                text: text,
                                selection: TextSelection.collapsed(offset: cursor),
                              );
                              setState(
                                () => hint = tpl.contains(templateGap)
                                    ? 'Was soll gelernt werden? Vorne eintippen.'
                                    : null,
                              );
                            },
                          ),
                      ],
                    ),
                    if (hint != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(hint!, style: const TextStyle(color: echoYellow, fontSize: 12)),
                      ),
                    const SizedBox(height: 10),
                    const Text('Bis wann?', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          key: const Key('neu_heute'),
                          avatar: const Icon(Icons.today, size: 16),
                          label: const Text('Heute'),
                          selected: scope == TodoScope.day && offset == 0,
                          onSelected: (_) => _day(0),
                        ),
                        ChoiceChip(
                          key: const Key('neu_morgen'),
                          avatar: const Icon(Icons.event, size: 16),
                          label: const Text('Morgen'),
                          selected: scope == TodoScope.day && offset == 1,
                          onSelected: (_) => _day(1),
                        ),
                        ChoiceChip(
                          key: const Key('neu_woche'),
                          avatar: const Icon(Icons.date_range, size: 16),
                          label: Text('Diese Woche (KW ${widget.week})'),
                          selected: scope == TodoScope.week,
                          onSelected: (_) => setState(() {
                            scope = TodoScope.week;
                            offset = 0;
                          }),
                        ),
                      ],
                    ),
                    if (scope == null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Bisher: ${widget.editing!.scope == TodoScope.week ? 'KW ${weekNumber(weekStart(widget.editing!.periodKey))}' : shortDay(widget.editing!.periodKey)} – bleibt so, wenn du nichts anderes wählst.',
                        key: const Key('bisher'),
                        style: const TextStyle(color: echoMuted, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 6),
                    const Text('oder an einem Tag:', style: TextStyle(color: echoMuted, fontSize: 12)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var n = 2; n <= maxDayOffset; n++)
                          ChoiceChip(
                            key: Key('neu_tag_$n'),
                            visualDensity: VisualDensity.compact,
                            label: Text(shortDay(dayKey(dayIn(widget.today ?? DateTime.now(), n)))),
                            selected: scope == TodoScope.day && offset == n,
                            onSelected: (_) => _day(n),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (todo && widget.members.length > 1) ...[
                    const Text('Für wen? (mehrere möglich)', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    AssigneeChips(
                      members: widget.members,
                      myUid: widget.myUid,
                      selected: who,
                      onChanged: (v) => setState(() => who = v),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (editing && widget.onDelete != null)
                TextButton.icon(
                  key: const Key('loeschen'),
                  onPressed: _delete,
                  icon: const Icon(Icons.delete_outline, color: Color(0xFFFF5A5F)),
                  label: const Text('Löschen', style: TextStyle(color: Color(0xFFFF5A5F))),
                ),
              if (widget.list == ListKind.shop && !editing)
                const Expanded(
                  child: Text('Enter = nächster Artikel', style: TextStyle(color: echoMuted, fontSize: 12)),
                )
              else
                const Spacer(),
              if (editing)
                FilledButton(key: const Key('aendern_speichern'), onPressed: _submit, child: const Text('Speichern'))
              else
                FilledButton(key: const Key('hinzufuegen'), onPressed: _submit, child: const Text('Hinzufügen')),
            ],
          ),
        ],
      ),
    );
  }
}

/// Filter „Alle / Für mich“ (nur sichtbar, wenn mehrere in der Familie sind).
class _MineFilter extends StatelessWidget {
  const _MineFilter();

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Row(
        children: [
          ChoiceChip(
            key: const Key('filter_alle'),
            label: const Text('Alle'),
            selected: !st.onlyMine,
            onSelected: (_) => st.setOnlyMine(false),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            key: const Key('filter_mich'),
            label: const Text('Für mich'),
            selected: st.onlyMine,
            onSelected: (_) => st.setOnlyMine(true),
          ),
        ],
      ),
    );
  }
}

/// Erster Reiter: alle ToDos auf einen Blick – „Heute“ und „Diese Woche“ untereinander, ohne Umschalten.
/// Knopf „Fokus-Timer“ oben in der Übersicht; zeigt die Restzeit, solange der Timer läuft.
class _FocusButton extends StatelessWidget {
  const _FocusButton();

  @override
  Widget build(BuildContext context) {
    final f = context.watch<FocusTimer>();
    final label = switch (f.phase) {
      FocusPhase.running => 'Fokus-Timer · noch ${formatCountdown(f.remaining)}',
      FocusPhase.paused => 'Fokus-Timer · pausiert bei ${formatCountdown(f.remaining)}',
      FocusPhase.finished => 'Fokus-Timer · Zeit ist um!',
      FocusPhase.idle => 'Fokus-Timer',
    };
    final active = f.phase != FocusPhase.idle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: OutlinedButton.icon(
        key: const Key('fokus_timer'),
        style: OutlinedButton.styleFrom(
          foregroundColor: active ? echoBlack : echoYellow,
          backgroundColor: active ? echoYellow : null,
          side: const BorderSide(color: echoYellow, width: 1.5),
          minimumSize: const Size.fromHeight(44),
          textStyle: const TextStyle(fontWeight: FontWeight.w900),
        ),
        icon: Icon(f.phase == FocusPhase.finished ? Icons.alarm_on : Icons.timer_outlined),
        label: Text(label),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FocusScreen())),
      ),
    );
  }
}

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final now = st.clock();
    final day = st.visibleTodos(TodoScope.day);
    final week = st.visibleTodos(TodoScope.week);
    final upcoming = st.visibleUpcoming();
    final days = <String, List<Item>>{};
    for (final i in upcoming) {
      (days[i.periodKey] ??= []).add(i);
    }
    final hints = notes(st.items);
    final birthdays = st.birthdayHints;
    final doneCount = [...day, ...week, ...upcoming].where((i) => i.done).length;
    final kw = weekNumber(now);
    final sunday = weekDeadline(weekKey(now)).subtract(const Duration(days: 1));

    Widget section(String keyName, IconData icon, String title, String sub, List<Item> list, String empty) {
      final open = list.where((i) => !i.done).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            key: Key('abschnitt_$keyName'),
            padding: const EdgeInsets.fromLTRB(20, 14, 16, 6),
            child: Row(
              children: [
                Icon(icon, color: echoYellow, size: 20),
                const SizedBox(width: 8),
                Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    sub,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: echoMuted, fontWeight: FontWeight.w700),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: open > 0 ? echoYellow : echoSurface2,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$open',
                    key: Key('anzahl_$keyName'),
                    style: TextStyle(color: open > 0 ? echoBlack : echoMuted, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          ),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 16, 8),
              child: Text(empty, style: const TextStyle(color: echoMuted)),
            ),
          for (final i in list) ItemTile(item: i, key: ValueKey(i.id)),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        const _FocusButton(),
        if (hints.isNotEmpty || birthdays.isNotEmpty) ...[
          Padding(
            key: const Key('abschnitt_hinweise'),
            padding: const EdgeInsets.fromLTRB(20, 14, 16, 6),
            child: Row(
              children: [
                const Icon(Icons.campaign, color: echoYellow, size: 20),
                const SizedBox(width: 8),
                const Text('Hinweise', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              ],
            ),
          ),
          for (final b in birthdays) BirthdayTile(hint: b, key: ValueKey('ue_geb_${b.birthday.id}')),
          for (final i in hints) NoteTile(item: i, key: ValueKey('ue_${i.id}')),
        ],
        if (st.members.length > 1) const _MineFilter(),
        section(
          'heute',
          Icons.today,
          'Heute',
          shortDay(dayKey(now)),
          day,
          st.onlyMine ? 'Heute nichts für dich. Herrlich!' : 'Nichts zu tun. Herrlich!',
        ),
        for (final e in days.entries)
          section(
            e.key == dayKey(tomorrowOf(now)) ? 'morgen' : 'tag_${e.key}',
            Icons.event,
            dayTitle(e.key, now),
            shortDay(e.key),
            e.value,
            '',
          ),
        section(
          'woche',
          Icons.date_range,
          'Diese Woche',
          'KW $kw · bis ${shortDay(dayKey(sunday))}',
          week,
          st.onlyMine ? 'Diese Woche nichts für dich.' : 'Diese Woche nichts zu tun.',
        ),
        if (doneCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Center(
              child: TextButton.icon(
                key: const Key('erledigte_todo'),
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: Text('$doneCount erledigte löschen'),
                onPressed: () async {
                  final n = await st.deleteDone(ListKind.todo);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$n erledigte ToDos gelöscht')));
                  }
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// Reiter „Hinweise“: Infos für alle (z. B. „Heute kein Internet“), bleiben bis zum Löschen.
class NotesPage extends StatelessWidget {
  const NotesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final list = notes(st.items);
    final birthdays = st.birthdayHints;
    const manage = _BirthdaysButton();
    if (list.isEmpty && birthdays.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.campaign_outlined, size: 64, color: echoMuted),
              SizedBox(height: 12),
              Text('Keine Hinweise.', style: TextStyle(color: echoMuted, fontSize: 16)),
              SizedBox(height: 4),
              Text(
                'Mit + etwas für alle eintragen, z. B. „Heute kein Warmwasser“ oder „Paketbote kommt“.',
                textAlign: TextAlign.center,
                style: TextStyle(color: echoMuted),
              ),
              SizedBox(height: 16),
              manage,
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 96),
      children: [
        for (final b in birthdays) BirthdayTile(hint: b, key: ValueKey('geb_${b.birthday.id}')),
        for (final i in list) NoteTile(item: i, key: ValueKey(i.id)),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Text(
            'Hinweise bleiben, bis die Person, die sie geschrieben hat, sie löscht (nach links wischen oder lange drücken).',
            style: TextStyle(color: echoMuted, fontSize: 12),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Center(child: manage),
        ),
      ],
    );
  }
}

/// Knopf „Geburtstage“ im Reiter Hinweise: feste Geburtstage eintragen und löschen.
class _BirthdaysButton extends StatelessWidget {
  const _BirthdaysButton();

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const Key('geburtstage_verwalten'),
    icon: const Icon(Icons.cake_outlined),
    label: const Text('Geburtstage'),
    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BirthdaysScreen())),
  );
}

/// Ein Hinweis: ohne Haken; ändern und löschen nur durch die Person, die ihn geschrieben hat.
class NoteTile extends StatelessWidget {
  final Item item;
  const NoteTile({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final st = context.read<AppState>();
    final i = item;
    final color = Color(st.colorOf(i.createdBy, i.createdColor));
    final mine = canEdit(i, st.uid);
    final creator = st.memberById(i.createdBy)?.name ?? i.createdByName;
    final card = Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onLongPress: mine ? () => _edit(context, st) : null,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 6, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(
                    children: [
                      const Icon(Icons.campaign, color: echoYellow, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(i.text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 3),
                            Text.rich(
                              TextSpan(
                                children: [
                                  const TextSpan(text: 'von '),
                                  TextSpan(
                                    text: mine ? 'dir' : creator,
                                    style: TextStyle(color: color, fontWeight: FontWeight.w700),
                                  ),
                                  TextSpan(text: ' · ${shortTime(i.createdAt)}'),
                                ],
                              ),
                              style: const TextStyle(color: echoMuted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      if (st.isNew(i))
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: echoYellow, borderRadius: BorderRadius.circular(6)),
                          child: const Text(
                            'NEU',
                            style: TextStyle(color: echoBlack, fontSize: 10, fontWeight: FontWeight.w900),
                          ),
                        ),
                      if (mine)
                        IconButton(
                          key: Key('hinweis_loeschen_${i.id}'),
                          tooltip: 'Hinweis löschen',
                          icon: const Icon(Icons.delete_outline, color: echoMuted),
                          onPressed: () => st.delete(i),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mine) return card;
    return Dismissible(
      key: ValueKey('wisch_${key ?? i.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(color: const Color(0xFFFF5A5F), borderRadius: BorderRadius.circular(16)),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => st.delete(i),
      child: card,
    );
  }

  Future<void> _edit(BuildContext context, AppState st) => showEditSheet(context, item);
}

/// Einkaufsliste.
class ListPage extends StatelessWidget {
  final ListKind list;
  const ListPage({super.key, required this.list});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final items = st.visibleItems(list);
    final open = items.where((i) => !i.done).length;
    final done = items.length - open;
    if (items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shopping_basket_outlined, size: 64, color: echoMuted),
              SizedBox(height: 12),
              Text('Einkaufsliste ist leer.', style: TextStyle(color: echoMuted, fontSize: 16)),
              SizedBox(height: 4),
              Text('Mit + etwas hinzufügen.', style: TextStyle(color: echoMuted)),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$open offen${done > 0 ? ' · $done erledigt' : ''}',
                  style: const TextStyle(color: echoMuted, fontWeight: FontWeight.w700),
                ),
              ),
              if (done > 0)
                TextButton.icon(
                  key: Key('erledigte_${list.id}'),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  label: const Text('Erledigte löschen'),
                  onPressed: () async {
                    final n = await st.deleteDone(list);
                    if (context.mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text('$n erledigte Einträge gelöscht')));
                    }
                  },
                ),
            ],
          ),
        ),
        for (final i in items) ItemTile(item: i, key: ValueKey(i.id)),
      ],
    );
  }
}

class ItemTile extends StatelessWidget {
  final Item item;
  const ItemTile({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final st = context.read<AppState>();
    final i = item;
    final color = Color(st.colorOf(i.createdBy, i.createdColor));
    final creator = st.memberById(i.createdBy)?.name ?? i.createdByName;
    final solver = i.doneBy == null ? i.doneByName : (st.memberById(i.doneBy!)?.name ?? i.doneByName);
    final solverColor = i.doneBy == null ? i.doneColor : st.colorOf(i.doneBy!, i.doneColor ?? 0xFF9A9A9A);
    final isNew = st.isNew(i);
    final people = [for (final a in i.assignees) st.memberById(a.uid) ?? a];
    final perPerson = usesChecks(i);
    final myCheck = perPerson && st.uid != null && hasChecked(i, st.uid!);
    final checkers = [for (final c in i.checks) st.memberById(c.uid) ?? c];
    final due = dueState(i, st.clock());
    String? dueText;
    if (due == DueState.warn) {
      final days = weekDeadline(i.periodKey).difference(st.clock()).inHours ~/ 24;
      dueText = 'Wochen-ToDo läuft ${['heute', 'morgen', 'übermorgen'][days.clamp(0, 2)]} ab';
    } else if (due == DueState.overdue) {
      dueText = i.scope == TodoScope.week
          ? 'überfällig seit KW ${weekNumber(weekStart(i.periodKey))}'
          : 'überfällig seit ${shortDay(i.periodKey)}';
    }

    return Dismissible(
      key: ValueKey('wisch_${i.id}'),
      // Wischen zum Löschen nur für die Person, die das ToDo erstellt hat
      direction: canDelete(i, st.uid) ? DismissDirection.endToStart : DismissDirection.none,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(color: const Color(0xFFFF5A5F), borderRadius: BorderRadius.circular(16)),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => st.delete(i),
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 6, color: i.done ? color.withValues(alpha: 0.35) : color),
              Expanded(
                child: InkWell(
                  onTap: () => _toggle(context, st, i),
                  onLongPress: () => _editDialog(context, st, i),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
                    child: Row(
                      children: [
                        Checkbox(
                          key: Key('haken_${i.id}'),
                          value: i.done || myCheck,
                          activeColor: (!i.done && myCheck)
                              ? Color(st.colorOf(st.uid!, echoYellow.toARGB32()))
                              : (solverColor == null ? echoYellow : Color(solverColor)),
                          checkColor: echoBlack,
                          side: BorderSide(color: color, width: 2),
                          onChanged: (_) => _toggle(context, st, i),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      i.text,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: i.done ? echoMuted : Colors.white,
                                        decoration: i.done ? TextDecoration.lineThrough : null,
                                      ),
                                    ),
                                  ),
                                  if (due != DueState.ok) ...[
                                    const SizedBox(width: 6),
                                    Icon(
                                      Icons.warning_rounded,
                                      key: Key('warnung_${i.id}'),
                                      color: const Color(0xFFFF3B30),
                                      size: 20,
                                    ),
                                  ],
                                  if (isNew) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: echoYellow,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'NEU',
                                        style: TextStyle(color: echoBlack, fontSize: 10, fontWeight: FontWeight.w900),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              if (dueText != null) ...[
                                const SizedBox(height: 3),
                                Text(
                                  dueText,
                                  style: const TextStyle(
                                    color: Color(0xFFFF3B30),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                              if (people.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Wrap(
                                  spacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const Text('für', style: TextStyle(color: echoMuted, fontSize: 13)),
                                    for (final m in people)
                                      Container(
                                        key: perPerson && hasChecked(i, m.uid) ? Key('teil_${i.id}_${m.uid}') : null,
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: Color(
                                            m.color,
                                          ).withValues(alpha: perPerson && hasChecked(i, m.uid) ? 0.45 : 0.18),
                                          border: Border.all(color: Color(m.color)),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '${perPerson && hasChecked(i, m.uid) ? '✓ ' : ''}${m.uid == st.uid ? 'dich' : m.name}',
                                          style: TextStyle(
                                            color: Color(m.color),
                                            fontSize: 12,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                              if (perPerson && !i.done) ...[
                                const SizedBox(height: 3),
                                Text(
                                  '${i.checks.length} von ${i.assignees.length} abgehakt · fertig, wenn alle abgehakt haben',
                                  key: Key('stand_${i.id}'),
                                  style: const TextStyle(color: echoYellow, fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ],
                              const SizedBox(height: 3),
                              Text.rich(
                                TextSpan(
                                  children: [
                                    const TextSpan(text: 'erstellt von '),
                                    TextSpan(
                                      text: creator,
                                      style: TextStyle(color: color, fontWeight: FontWeight.w700),
                                    ),
                                    ..._medal(st.memberById(i.createdBy)),
                                    TextSpan(text: ' · ${shortTime(i.createdAt)}'),
                                  ],
                                ),
                                style: const TextStyle(color: echoMuted, fontSize: 12),
                              ),
                              if (i.done && perPerson && checkers.isNotEmpty)
                                Text.rich(
                                  TextSpan(
                                    children: [
                                      const TextSpan(text: 'gelöst von '),
                                      for (final (n, m) in checkers.indexed) ...[
                                        if (n > 0) TextSpan(text: n == checkers.length - 1 ? ' und ' : ', '),
                                        TextSpan(
                                          text: m.name,
                                          style: TextStyle(color: Color(m.color), fontWeight: FontWeight.w700),
                                        ),
                                      ],
                                      TextSpan(text: ' · ${shortTime(i.doneAt)}'),
                                    ],
                                  ),
                                  style: const TextStyle(color: echoMuted, fontSize: 12),
                                )
                              else if (i.done && solver != null)
                                Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(text: i.list == ListKind.todo ? 'gelöst von ' : 'gekauft von '),
                                      TextSpan(
                                        text: solver,
                                        style: TextStyle(
                                          color: Color(solverColor ?? 0xFF9A9A9A),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (i.doneBy != null) ..._medal(st.memberById(i.doneBy!)),
                                      TextSpan(text: ' · ${shortTime(i.doneAt)}'),
                                    ],
                                  ),
                                  style: const TextStyle(color: echoMuted, fontSize: 12),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Medaille hinter einem Namen im Fließtext.
  List<InlineSpan> _medal(Member? m) => (m == null || medalFor(m.solved) == null)
      ? const []
      : [
          const TextSpan(text: ' '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: MedalIcon(solved: m.solved, size: 14),
          ),
        ];

  Future<void> _toggle(BuildContext context, AppState st, Item i) async {
    if (usesChecks(i) && (st.uid == null || !isAssignedTo(i, st.uid!))) {
      final names = joinNames([for (final a in i.assignees) st.memberById(a.uid)?.name ?? a.name]);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Abhaken können nur $names – jede Person ihren Teil.')));
      return;
    }
    final finishing = st.uid != null && wouldComplete(i, st.uid!);
    final medal = await st.toggle(i);
    if (!context.mounted) return;
    if (medal != null) {
      showMedalSnack(context, medal);
    } else if (finishing) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Erledigt! „${i.text}“ verschwindet in ${autoDeleteAfter.inSeconds} Sekunden.'),
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Rückgängig',
              onPressed: () {
                for (final now in st.items) {
                  if (now.id == i.id && now.done) st.toggle(now);
                }
              },
            ),
          ),
        );
    }
  }

  Future<void> _editDialog(BuildContext context, AppState st, Item i) => showEditSheet(context, i);
}

/// Auswahl „Alle“ oder eine bzw. mehrere Personen der Familie.
class AssigneeChips extends StatelessWidget {
  final List<Member> members;
  final String? myUid;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  const AssigneeChips({super.key, required this.members, required this.selected, required this.onChanged, this.myUid});

  @override
  Widget build(BuildContext context) {
    final sorted = [...members]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        ChoiceChip(
          key: const Key('fuer_alle'),
          label: const Text('Alle'),
          selected: selected.isEmpty,
          onSelected: (_) => onChanged({}),
        ),
        for (final m in sorted)
          FilterChip(
            key: Key('fuer_${m.uid}'),
            avatar: CircleAvatar(backgroundColor: Color(m.color), radius: 7),
            label: Text(m.uid == myUid ? '${m.name} (ich)' : m.name),
            selected: selected.contains(m.uid),
            showCheckmark: false,
            selectedColor: Color(m.color).withValues(alpha: 0.35),
            onSelected: (on) => onChanged(on ? {...selected, m.uid} : ({...selected}..remove(m.uid))),
          ),
      ],
    );
  }
}
