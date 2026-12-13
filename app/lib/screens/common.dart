import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../models.dart';
import '../theme.dart';

/// Kopfzeile mit Wortmarke „Echo“ + gelbem Produktblock „ToDo“.
class EchoHeader extends StatelessWidget {
  final String? subtitle;
  final Widget? subtitleTrailing;
  final List<Widget> actions;
  const EchoHeader({super.key, this.subtitle, this.subtitleTrailing, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Echo',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 22, color: Colors.white),
                      ),
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                        decoration: BoxDecoration(color: echoYellow, borderRadius: BorderRadius.circular(7)),
                        child: const Text(
                          'ToDo',
                          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: echoBlack),
                        ),
                      ),
                    ],
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          subtitle!,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: echoMuted, fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (subtitleTrailing != null) ...[const SizedBox(width: 4), subtitleTrailing!],
                    ],
                  ),
                ],
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// Farbauswahl; bereits vergebene Farben zeigen die Initiale der Person und sind gesperrt.
class ColorPicker extends StatelessWidget {
  final int selected;
  final Map<int, String> taken; // Farbe → Name
  final ValueChanged<int> onChanged;
  const ColorPicker({super.key, required this.selected, required this.onChanged, this.taken = const {}});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final c in personColors)
          Semantics(
            button: true,
            selected: c == selected,
            label: taken.containsKey(c) ? 'Farbe vergeben an ${taken[c]}' : 'Farbe wählen',
            child: GestureDetector(
              key: ValueKey('farbe_$c'),
              onTap: taken.containsKey(c) ? null : () => onChanged(c),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: taken.containsKey(c) ? Color(c).withValues(alpha: 0.25) : Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(color: c == selected ? Colors.white : Colors.transparent, width: 3),
                ),
                alignment: Alignment.center,
                child: taken.containsKey(c)
                    ? Text(
                        taken[c]!.isEmpty ? '?' : taken[c]![0].toUpperCase(),
                        style: const TextStyle(fontWeight: FontWeight.w900, color: Colors.white70),
                      )
                    : (c == selected ? const Icon(Icons.check, color: echoBlack) : null),
              ),
            ),
          ),
      ],
    );
  }
}

/// Kleiner farbiger Punkt mit Name (und Medaille dahinter).
class PersonTag extends StatelessWidget {
  final String name;
  final int color;
  final int solved;
  const PersonTag({super.key, required this.name, required this.color, this.solved = 0});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: Color(color), shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          name,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Color(color), fontWeight: FontWeight.w700),
        ),
      ),
      if (medalFor(solved) != null) ...[const SizedBox(width: 4), MedalIcon(solved: solved)],
    ],
  );
}

/// Medaille hinter dem Namen: Farbe je Stufe (Bronze, Silber, Gold, Platin, Diamant).
/// Unter 5 erledigten ToDos wird nichts angezeigt.
class MedalIcon extends StatelessWidget {
  final int solved;
  final double size;
  const MedalIcon({super.key, required this.solved, this.size = 18});

  @override
  Widget build(BuildContext context) {
    final m = medalFor(solved);
    if (m == null) return const SizedBox.shrink();
    return Tooltip(
      message: '${m.label} · $solved erledigt',
      child: Icon(
        m == Medal.diamant ? Icons.diamond : Icons.military_tech,
        key: ValueKey('medaille_${m.name}'),
        color: Color(m.color),
        size: size,
        semanticLabel: 'Medaille ${m.label}',
      ),
    );
  }
}

/// Glückwunsch zur neuen Medaille.
void showMedalSnack(BuildContext context, Medal m) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Icon(m == Medal.diamant ? Icons.diamond : Icons.military_tech, color: Color(m.color), size: 28),
          const SizedBox(width: 10),
          Expanded(child: Text('Glückwunsch! Neue Medaille: ${m.label} (${m.needed} ToDos erledigt)')),
        ],
      ),
    ),
  );
}

/// Familiencode anzeigen, kopieren oder teilen (WhatsApp, SMS …).
Future<void> shareCode(String code) => SharePlus.instance.share(
  ShareParams(
    subject: 'EchoWP ToDo – unsere Familie',
    text:
        'Komm in unsere Familien-Liste in EchoWP ToDo!\n\n'
        '1. App laden: https://github.com/EchoWP-Design/echowp-todo/releases/latest/download/EchoWP-ToDo.apk\n'
        '2. Öffnen → „Familie beitreten“\n'
        '3. Familiencode: ${prettyCode(code)}',
  ),
);
