import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../models.dart';
import '../services.dart';
import '../theme.dart';
import '../updater.dart';
import 'common.dart';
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
      _autoUpdateCheck();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _launchSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    context.read<AppState>().setForeground(s == AppLifecycleState.resumed);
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
  Future<void> _autoUpdateCheck() async {
    if (appBuild == 0) return; // lokale Entwicklungs-/Testversion
    final st = context.read<AppState>();
    final last = DateTime.tryParse(st.prefs.getString(Keys.lastUpdateCheck) ?? '');
    if (last != null && DateTime.now().difference(last).inHours < 20) return;
    try {
      final r = await Updater().latest();
      await st.prefs.setString(Keys.lastUpdateCheck, DateTime.now().toIso8601String());
      if (r != null && Updater.isNewer(r) && mounted) setState(() => _update = r);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final idx = st.current.index;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          EchoHeader(
            subtitle: st.me == null ? null : 'Hallo ${st.me!.name}',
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
              backgroundColor: echoYellow,
              content: Text('Neue Version ${_update!.label} verfügbar',
                  style: const TextStyle(color: echoBlack, fontWeight: FontWeight.w700)),
              actions: [
                TextButton(
                    onPressed: () => setState(() => _update = null),
                    child: const Text('Später', style: TextStyle(color: echoBlack))),
                TextButton(
                  onPressed: () => openUpdate(context, _update!),
                  child: const Text('Laden', style: TextStyle(color: echoBlack, fontWeight: FontWeight.w900)),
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
            child: IndexedStack(index: idx, children: const [
              ListPage(list: ListKind.todo),
              ListPage(list: ListKind.shop),
            ]),
          ),
        ]),
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('neu'),
        tooltip: st.current == ListKind.todo ? 'Neues ToDo' : 'Neuer Einkauf',
        backgroundColor: echoYellow,
        foregroundColor: echoBlack,
        onPressed: () => showAddSheet(context, st.current),
        child: const Icon(Icons.add, size: 30),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: idx,
        onDestinationSelected: (i) => st.selectTab(ListKind.values[i]),
        destinations: [
          _dest(st, ListKind.todo, Icons.check_box_outlined, Icons.check_box),
          _dest(st, ListKind.shop, Icons.shopping_cart_outlined, Icons.shopping_cart),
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
    return NavigationDestination(icon: wrap(icon), selectedIcon: wrap(sel), label: l == ListKind.todo ? 'ToDo' : 'Einkaufsliste');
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
      initialScope: st.todoScope,
      week: weekNumber(st.clock()),
      onAdd: (t, who, scope) => st.add(list, t, assignee: who, scope: scope),
    ),
  );
}

class AddSheet extends StatefulWidget {
  final ListKind list;
  final List<Member> members;
  final String? myUid;
  final TodoScope initialScope;
  final int week;
  final Future<void> Function(String text, Member? assignee, TodoScope scope) onAdd;
  const AddSheet(
      {super.key,
      required this.list,
      required this.onAdd,
      this.members = const [],
      this.myUid,
      this.initialScope = TodoScope.day,
      this.week = 0});

  @override
  State<AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends State<AddSheet> {
  final ctl = TextEditingController();
  Member? assignee;
  late TodoScope scope = widget.initialScope;

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  Future<void> _submit({bool close = true}) async {
    final t = ctl.text.trim();
    if (t.isEmpty) return;
    ctl.clear();
    await widget.onAdd(t, assignee, scope);
    if (close && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final todo = widget.list == ListKind.todo;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(todo ? 'Neues ToDo' : 'Auf die Einkaufsliste',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        const SizedBox(height: 12),
        TextField(
          key: const Key('eingabe'),
          controller: ctl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 120,
          decoration: InputDecoration(labelText: todo ? 'Was ist zu tun?' : 'Was fehlt? (z. B. 2× Milch)'),
          textInputAction: todo ? TextInputAction.done : TextInputAction.next,
          onSubmitted: (_) => _submit(close: todo),
        ),
        if (todo) ...[
          const Text('Bis wann?', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            ChoiceChip(
              key: const Key('neu_heute'),
              avatar: const Icon(Icons.today, size: 16),
              label: const Text('Heute'),
              selected: scope == TodoScope.day,
              onSelected: (_) => setState(() => scope = TodoScope.day),
            ),
            ChoiceChip(
              key: const Key('neu_woche'),
              avatar: const Icon(Icons.date_range, size: 16),
              label: Text('Diese Woche (KW ${widget.week})'),
              selected: scope == TodoScope.week,
              onSelected: (_) => setState(() => scope = TodoScope.week),
            ),
          ]),
          const SizedBox(height: 10),
        ],
        if (todo && widget.members.length > 1) ...[
          const Text('Für wen?', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          AssigneeChips(
            members: widget.members,
            myUid: widget.myUid,
            selected: assignee?.uid,
            onChanged: (m) => setState(() => assignee = m),
          ),
        ],
        const SizedBox(height: 8),
        Row(children: [
          if (!todo)
            const Expanded(child: Text('Enter = nächster Artikel', style: TextStyle(color: echoMuted, fontSize: 12)))
          else
            const Spacer(),
          FilledButton(key: const Key('hinzufuegen'), onPressed: _submit, child: const Text('Hinzufügen')),
        ]),
      ]),
    );
  }
}

class ListPage extends StatelessWidget {
  final ListKind list;
  const ListPage({super.key, required this.list});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final items = st.visibleItems(list);
    final open = items.where((i) => !i.done).length;
    final done = items.length - open;
    final todo = list == ListKind.todo;
    final kw = weekNumber(st.clock());
    final header = <Widget>[
      if (todo)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: SegmentedButton<TodoScope>(
            key: const Key('bereich'),
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: echoYellow,
              selectedForegroundColor: echoBlack,
              foregroundColor: Colors.white,
            ),
            segments: [
              ButtonSegment(
                  value: TodoScope.day,
                  icon: const Icon(Icons.today, size: 18),
                  label: Text('Heute (${st.openCount(TodoScope.day)})', key: const Key('bereich_tag'))),
              ButtonSegment(
                  value: TodoScope.week,
                  icon: const Icon(Icons.date_range, size: 18),
                  label: Text('KW $kw (${st.openCount(TodoScope.week)})', key: const Key('bereich_woche'))),
            ],
            selected: {st.todoScope},
            onSelectionChanged: (v) => st.setTodoScope(v.first),
          ),
        ),
      if (todo && st.members.length > 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Row(children: [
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
          ]),
        ),
    ];
    if (items.isEmpty) {
      final String msg;
      if (!todo) {
        msg = 'Einkaufsliste ist leer.';
      } else if (st.onlyMine && todosFor(st.items, st.todoScope, st.clock()).isNotEmpty) {
        msg = 'Nichts für dich zu tun. Herrlich!';
      } else {
        msg = st.todoScope == TodoScope.day ? 'Nichts zu tun. Herrlich!' : 'Diese Woche nichts zu tun. Herrlich!';
      }
      return ListView(children: [
        ...header,
        Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(todo ? Icons.task_alt : Icons.shopping_basket_outlined, size: 64, color: echoMuted),
            const SizedBox(height: 12),
            Text(msg, textAlign: TextAlign.center, style: const TextStyle(color: echoMuted, fontSize: 16)),
            const SizedBox(height: 4),
            const Text('Mit + etwas hinzufügen.', style: TextStyle(color: echoMuted)),
          ]),
        ),
      ]);
    }
    return ListView(padding: const EdgeInsets.only(bottom: 96), children: [
      ...header,
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
        child: Row(children: [
          Expanded(
            child: Text('$open offen${done > 0 ? ' · $done erledigt' : ''}',
                style: const TextStyle(color: echoMuted, fontWeight: FontWeight.w700)),
          ),
          if (done > 0)
            TextButton.icon(
              key: Key('erledigte_${list.id}'),
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: const Text('Erledigte löschen'),
              onPressed: () async {
                final n = await st.deleteDone(list);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$n erledigte Einträge gelöscht')));
                }
              },
            ),
        ]),
      ),
      for (final i in items) ItemTile(item: i, key: ValueKey(i.id)),
    ]);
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
    final assignee = i.assignedTo == null ? null : st.memberById(i.assignedTo!);
    final assignedName = assignee?.name ?? i.assignedName;
    final assignedColor = assignee?.color ?? i.assignedColor ?? 0xFF9A9A9A;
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
      direction: DismissDirection.endToStart,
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
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 6, color: i.done ? color.withValues(alpha: 0.35) : color),
            Expanded(
              child: InkWell(
                onTap: () => st.toggle(i),
                onLongPress: () => _editDialog(context, st, i),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
                  child: Row(children: [
                    Checkbox(
                      key: Key('haken_${i.id}'),
                      value: i.done,
                      activeColor: solverColor == null ? echoYellow : Color(solverColor),
                      checkColor: echoBlack,
                      side: BorderSide(color: color, width: 2),
                      onChanged: (_) => st.toggle(i),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(
                            child: Text(i.text,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: i.done ? echoMuted : Colors.white,
                                  decoration: i.done ? TextDecoration.lineThrough : null,
                                )),
                          ),
                          if (due != DueState.ok) ...[
                            const SizedBox(width: 6),
                            Icon(Icons.warning_rounded,
                                key: Key('warnung_${i.id}'), color: const Color(0xFFFF3B30), size: 20),
                          ],
                          if (isNew) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(color: echoYellow, borderRadius: BorderRadius.circular(6)),
                              child: const Text('NEU',
                                  style: TextStyle(color: echoBlack, fontSize: 10, fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ]),
                        if (dueText != null) ...[
                          const SizedBox(height: 3),
                          Text(dueText,
                              style: const TextStyle(
                                  color: Color(0xFFFF3B30), fontSize: 12, fontWeight: FontWeight.w900)),
                        ],
                        if (assignedName != null) ...[
                          const SizedBox(height: 3),
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.person, size: 14, color: Color(assignedColor)),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(i.assignedTo == st.uid ? 'für dich' : 'für $assignedName',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: Color(assignedColor), fontSize: 13, fontWeight: FontWeight.w900)),
                            ),
                          ]),
                        ],
                        const SizedBox(height: 3),
                        Text.rich(
                          TextSpan(children: [
                            const TextSpan(text: 'erstellt von '),
                            TextSpan(text: creator, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
                            TextSpan(text: ' · ${shortTime(i.createdAt)}'),
                          ]),
                          style: const TextStyle(color: echoMuted, fontSize: 12),
                        ),
                        if (i.done && solver != null)
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: i.list == ListKind.todo ? 'gelöst von ' : 'gekauft von '),
                              TextSpan(
                                  text: solver,
                                  style: TextStyle(
                                      color: Color(solverColor ?? 0xFF9A9A9A), fontWeight: FontWeight.w700)),
                              TextSpan(text: ' · ${shortTime(i.doneAt)}'),
                            ]),
                            style: const TextStyle(color: echoMuted, fontSize: 12),
                          ),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _editDialog(BuildContext context, AppState st, Item i) async {
    final r = await showDialog<_EditResult>(context: context, builder: (ctx) => _EditDialog(item: i, st: st));
    if (r == null) return;
    if (r.delete) {
      await st.delete(i);
      return;
    }
    if (r.text.trim().isNotEmpty && r.text.trim() != i.text) await st.edit(i, r.text);
    if (i.list == ListKind.todo && r.assignee?.uid != i.assignedTo) await st.assign(i, r.assignee);
  }
}

class _EditResult {
  final String text;
  final Member? assignee;
  final bool delete;
  const _EditResult(this.text, this.assignee, {this.delete = false});
}

class _EditDialog extends StatefulWidget {
  final Item item;
  final AppState st;
  const _EditDialog({required this.item, required this.st});

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final TextEditingController ctl = TextEditingController(text: widget.item.text);
  late Member? assignee = widget.item.assignedTo == null ? null : widget.st.memberById(widget.item.assignedTo!);

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final todo = widget.item.list == ListKind.todo;
    return AlertDialog(
      backgroundColor: echoSurface,
      title: const Text('Eintrag ändern'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(key: const Key('aendern_text'), controller: ctl, autofocus: true, maxLength: 120),
        if (todo && widget.st.members.length > 1) ...[
          const Text('Für wen?', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          AssigneeChips(
            members: widget.st.members,
            myUid: widget.st.uid,
            selected: assignee?.uid,
            onChanged: (m) => setState(() => assignee = m),
          ),
        ],
      ]),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _EditResult('', null, delete: true)),
          child: const Text('Löschen', style: TextStyle(color: Color(0xFFFF5A5F))),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('aendern_speichern'),
          onPressed: () => Navigator.pop(context, _EditResult(ctl.text, assignee)),
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}

/// Auswahl „Für alle“ oder eine Person der Familie.
class AssigneeChips extends StatelessWidget {
  final List<Member> members;
  final String? myUid;
  final String? selected;
  final ValueChanged<Member?> onChanged;
  const AssigneeChips(
      {super.key, required this.members, required this.selected, required this.onChanged, this.myUid});

  @override
  Widget build(BuildContext context) {
    final sorted = [...members]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return Wrap(spacing: 8, runSpacing: 6, children: [
      ChoiceChip(
        key: const Key('fuer_alle'),
        label: const Text('Alle'),
        selected: selected == null,
        onSelected: (_) => onChanged(null),
      ),
      for (final m in sorted)
        ChoiceChip(
          key: Key('fuer_${m.uid}'),
          avatar: CircleAvatar(backgroundColor: Color(m.color), radius: 7),
          label: Text(m.uid == myUid ? '${m.name} (ich)' : m.name),
          selected: selected == m.uid,
          selectedColor: Color(m.color).withValues(alpha: 0.35),
          onSelected: (_) => onChanged(m),
        ),
    ]);
  }
}
