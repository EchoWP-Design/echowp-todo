import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../focus_timer.dart';
import '../theme.dart';

/// Fokus-Timer: Zeit wählen (30/45/60 Min.), großer Countdown, Start/Pause/Zurücksetzen.
class FocusScreen extends StatelessWidget {
  const FocusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final f = context.watch<FocusTimer>();
    final phase = f.phase;
    final canChoose = phase == FocusPhase.idle || phase == FocusPhase.finished;
    final status = switch (phase) {
      FocusPhase.idle => 'Bereit? Handy weg, los geht\'s.',
      FocusPhase.running => 'Konzentriert bleiben …',
      FocusPhase.paused => 'Pausiert',
      FocusPhase.finished => 'Zeit ist um! Gut gemacht.',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Fokus-Timer')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text(
              'Wie lange?',
              style: TextStyle(color: echoMuted, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              children: [
                for (final m in FocusTimer.choices)
                  ChoiceChip(
                    key: Key('fokus_$m'),
                    label: Text('$m:00 min'),
                    selected: f.minutes == m,
                    selectedColor: echoYellow,
                    labelStyle: TextStyle(
                      color: f.minutes == m ? echoBlack : Colors.white,
                      fontWeight: FontWeight.w900,
                    ),
                    onSelected: canChoose ? (_) => f.setMinutes(m) : null,
                  ),
              ],
            ),
            const SizedBox(height: 32),
            Center(
              child: SizedBox(
                width: 260,
                height: 260,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: f.progress,
                      strokeWidth: 14,
                      backgroundColor: echoSurface2,
                      color: echoYellow,
                      strokeCap: StrokeCap.round,
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            phase == FocusPhase.finished ? Icons.alarm_on : Icons.timer_outlined,
                            color: echoYellow,
                            size: 32,
                          ),
                          const SizedBox(height: 4),
                          FittedBox(
                            child: Text(
                              formatCountdown(f.remaining),
                              key: const Key('fokus_anzeige'),
                              style: const TextStyle(
                                fontSize: 64,
                                fontWeight: FontWeight.w900,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              status,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: echoMuted),
            ),
            const SizedBox(height: 28),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                if (phase == FocusPhase.running)
                  FilledButton.icon(
                    key: const Key('fokus_pause'),
                    icon: const Icon(Icons.pause),
                    label: const Text('Pause'),
                    onPressed: f.pause,
                  )
                else if (phase != FocusPhase.finished)
                  FilledButton.icon(
                    key: const Key('fokus_start'),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(phase == FocusPhase.paused ? 'Weiter' : 'Start'),
                    onPressed: f.start,
                  ),
                if (phase != FocusPhase.idle) ...[
                  OutlinedButton.icon(
                    key: const Key('fokus_reset'),
                    icon: const Icon(Icons.restart_alt),
                    label: Text(phase == FocusPhase.finished ? 'Neue Runde' : 'Zurücksetzen'),
                    onPressed: f.reset,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 28),
            const Text(
              'Der Timer läuft weiter, auch wenn du die App schließt. Am Ende kommt eine Mitteilung.',
              textAlign: TextAlign.center,
              style: TextStyle(color: echoMuted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
